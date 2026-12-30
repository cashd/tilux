// The macOS side of Tilux. It turns Accessibility, workspace and hotkey callbacks into one queue
// of flat events, and applies window frames. All decisions are made in Blood.
//
// Threads: everything here runs on the main thread, except Accessibility calls. Those block until
// the target app answers, so each app has its own serial queue and a slow app delays only itself.

#include "tilux.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <crt_externs.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <malloc/malloc.h>
#include <signal.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>

extern char **environ;
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);
extern AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *id);

enum { FlagDialog = 1, FlagInitial = 2 };
enum { PlaceMoved = 1, PlaceResized = 2, PlaceHidden = 4 };

typedef struct {
    uint32_t kind, id, flags;
    int32_t pid;
    double x, y, w, h, px, py;
    uint32_t app_id_len, app_name_len, title_len, pad;
} TlEvent;

typedef struct {
    uint32_t id, flags;
    double x, y, w, h;
} TlPlace;

typedef struct {
    uint32_t id, main;
    double frame[4], visible[4];
    uint32_t name_len, pad;
} TlMonitor;

// ---- Memory

/// Starts Tilux once more with an allocator that packs small blocks closely, which saves about a quarter of all
/// its memory. macOS only reads that setting when a program starts. An app opened in the usual way already has
/// it from Info.plist, so this is for one started from a shell or by another program.
__attribute__((constructor)) static void pack_memory(void) {
    static const char Setting[] = "MallocSpaceEfficient";
    if (getenv(Setting)) {
        // Not for the commands that Tilux runs.
        unsetenv(Setting);
        return;
    }
    char path[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0 || setenv(Setting, "1", 1) != 0) return;
    execv(path, *_NSGetArgv());
    unsetenv(Setting);
}

/// What AppKit hands out while Blood handles an event. Without a pool, that would stay until Tilux quits.
static void *pool;

void tl_let_go(NSWindow *window) {
    __block NSWindow *last = window;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        last = nil;
        // What a window leaves behind stays with Tilux until macOS is told that it is free.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ malloc_zone_pressure_relief(NULL, 0); });
    });
}

// ---- Private WindowServer calls. Each one is looked up at run time and has a public fallback.

static struct {
    int cid;
    int32_t (*bounds)(int, uint32_t, CGRect *);
    OSStatus (*psn_for_pid)(pid_t, ProcessSerialNumber *);
    CGError (*set_front)(ProcessSerialNumber *, uint32_t, uint32_t);
    CGError (*post_record)(ProcessSerialNumber *, uint8_t *);
} sky;

static void load_private_calls(void) {
    void *lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (!lib) return;
    int (*connection)(void) = dlsym(lib, "SLSMainConnectionID");
    if (!connection) return;
    sky.cid = connection();
    sky.bounds = dlsym(lib, "SLSGetWindowBounds");
    sky.set_front = dlsym(lib, "_SLPSSetFrontProcessWithOptions");
    sky.post_record = dlsym(lib, "SLPSPostEventRecordTo");
    sky.psn_for_pid = dlsym(RTLD_DEFAULT, "GetProcessForPID");
}

static BOOL window_bounds(uint32_t window_id, CGRect *out) {
    if (sky.bounds) return sky.bounds(sky.cid, window_id, out) == 0;
    NSArray *list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, window_id));
    NSDictionary *bounds = [list.firstObject objectForKey:(id)kCGWindowBounds];
    return bounds && CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)bounds, out);
}

// ---- Tables

@interface TlApp : NSObject
@property(strong) NSRunningApplication *app;
@property(strong) dispatch_queue_t queue;
@property(assign) AXUIElementRef element;
@property(assign) AXObserverRef observer;
@end
@implementation TlApp
- (instancetype)initWithApp:(NSRunningApplication *)app {
    if (!(self = [super init])) return nil;
    _app = app;
    _queue = dispatch_queue_create("tilux.app", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    _element = AXUIElementCreateApplication(app.processIdentifier);
    AXUIElementSetMessagingTimeout(_element, 1.0);
    return self;
}
- (void)dealloc {
    if (_observer) CFRelease(_observer);
    if (_element) CFRelease(_element);
}
@end

@interface TlWindow : NSObject
@property(strong) TlApp *owner;
@property(assign) AXUIElementRef element;
@property(assign) uint32_t id;
/// Whether Blood was told about it. A minimised or native full screen window is kept but not reported.
@property(assign) BOOL reported;
@end
@implementation TlWindow
- (void)dealloc {
    if (_element) CFRelease(_element);
}
@end

@interface TlItem : NSObject {
  @public
    TlEvent event;
}
@property(copy) NSString *appId, *appName, *title;
@end
@implementation TlItem
@end

static NSMutableDictionary<NSNumber *, TlApp *> *apps;
static NSMutableDictionary<NSNumber *, TlWindow *> *windows;
static NSMutableArray<TlItem *> *pending;
static NSMutableSet<NSNumber *> *dragged, *moved;
static NSStatusItem *status;
static const CGFloat TitlePadding = 8;
static BOOL starting = YES, flush_queued = NO, rehearsing = NO;

static void push(TlItem *item) {
    [pending addObject:item];
    // `tl_next` sleeps in the AppKit event loop, which only wakes up for an event.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil
                                         subtype:0
                                           data1:0
                                           data2:0]
             atStart:NO];
}

static void push_simple(uint32_t kind, uint32_t id) {
    TlItem *item = [TlItem new];
    item->event.kind = kind;
    item->event.id = id;
    push(item);
}

void tl_push_text(uint32_t kind, NSString *text) {
    TlItem *item = [TlItem new];
    item->event.kind = kind;
    item.title = text;
    push(item);
}

static void push_frame(uint32_t kind, uint32_t id) {
    CGRect r;
    if (!windows[@(id)].reported || !window_bounds(id, &r)) return;
    CGEventRef now = CGEventCreate(NULL);
    CGPoint mouse = CGEventGetLocation(now);
    CFRelease(now);
    TlItem *item = [TlItem new];
    item->event = (TlEvent){.kind = kind, .id = id, .x = r.origin.x, .y = r.origin.y, .w = r.size.width, .h = r.size.height, .px = mouse.x, .py = mouse.y};
    push(item);
}

// ---- Accessibility helpers. These run on the queue of the app they talk to.

static id ax_copy(AXUIElementRef element, CFStringRef name) {
    CFTypeRef value = NULL;
    return AXUIElementCopyAttributeValue(element, name, &value) == kAXErrorSuccess ? CFBridgingRelease(value) : nil;
}

static BOOL ax_bool(AXUIElementRef element, CFStringRef name) {
    id value = ax_copy(element, name);
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

static uint32_t ax_window_id(AXUIElementRef element) {
    CGWindowID id = 0;
    return _AXUIElementGetWindow(element, &id) == kAXErrorSuccess ? id : 0;
}

static BOOL ax_frame(AXUIElementRef element, CGRect *out) {
    id origin = ax_copy(element, kAXPositionAttribute), size = ax_copy(element, kAXSizeAttribute);
    return origin && size && AXValueGetValue((__bridge AXValueRef)origin, kAXValueTypeCGPoint, &out->origin) &&
           AXValueGetValue((__bridge AXValueRef)size, kAXValueTypeCGSize, &out->size);
}

static void ax_set_origin(AXUIElementRef element, CGPoint p) {
    AXValueRef value = AXValueCreate(kAXValueTypeCGPoint, &p);
    AXUIElementSetAttributeValue(element, kAXPositionAttribute, value);
    CFRelease(value);
}

static void ax_set_size(AXUIElementRef element, CGSize s) {
    AXValueRef value = AXValueCreate(kAXValueTypeCGSize, &s);
    AXUIElementSetAttributeValue(element, kAXSizeAttribute, value);
    CFRelease(value);
}

/// Describes a window, or returns nil for one that should be left alone.
static TlItem *describe(AXUIElementRef element, TlApp *owner) {
    if (![ax_copy(element, kAXRoleAttribute) isEqual:(__bridge id)kAXWindowRole]) return nil;
    NSString *subrole = ax_copy(element, kAXSubroleAttribute);
    BOOL standard = [subrole isEqual:(__bridge id)kAXStandardWindowSubrole];
    BOOL dialog = [subrole isEqual:(__bridge id)kAXDialogSubrole] || [subrole isEqual:(__bridge id)kAXFloatingWindowSubrole];
    if (!standard && !dialog) return nil;
    if (ax_bool(element, kAXMinimizedAttribute) || ax_bool(element, CFSTR("AXFullScreen"))) return nil;
    CGRect r;
    if (!ax_frame(element, &r)) return nil;
    if (standard && ax_copy(element, kAXCloseButtonAttribute)) {
        // Settings and alert panels have a title bar but cannot go full screen. Terminals without a
        // title bar have no buttons at all, and those should tile.
        id button = ax_copy(element, kAXFullScreenButtonAttribute);
        dialog = !button || !ax_bool((__bridge AXUIElementRef)button, kAXEnabledAttribute);
    }
    TlItem *item = [TlItem new];
    item->event = (TlEvent){.kind = EvAdded,
        .id = ax_window_id(element),
        .pid = owner.app.processIdentifier,
        .flags = dialog ? FlagDialog : 0,
        .x = r.origin.x,
        .y = r.origin.y,
        .w = r.size.width,
        .h = r.size.height};
    item.appId = owner.app.bundleIdentifier ?: @"";
    item.appName = owner.app.localizedName ?: @"";
    id title = ax_copy(element, kAXTitleAttribute);
    item.title = [title isKindOfClass:NSString.class] ? title : @"";
    return item->event.id ? item : nil;
}

// ---- Tracking apps and windows

static void on_ax(AXObserverRef observer, AXUIElementRef element, CFStringRef name, void *context);

/// Looks again at a window that was reported as a dialog, because an app that is still launching can show
/// its window before the full screen button works. Waits twice as long each time, about 4 seconds in all.
static void look_again(TlWindow *w, int64_t wait_ms) {
    if (wait_ms > 2000) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait_ms * NSEC_PER_MSEC), w.owner.queue, ^{
        TlItem *item = describe(w.element, w.owner);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!w.reported || windows[@(w.id)] != w) return;
            if (item && !(item->event.flags & FlagDialog)) push_simple(EvNotDialog, w.id);
            else look_again(w, wait_ms * 2);
        });
    });
}

/// Reads one window on its app's queue and reports it. `then` runs on the main thread afterwards.
static void inspect(TlApp *owner, AXUIElementRef element, BOOL initial, dispatch_block_t then) {
    CFRetain(element);
    dispatch_async(owner.queue, ^{
        uint32_t id = ax_window_id(element);
        TlItem *item = id ? describe(element, owner) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            TlWindow *w = windows[@(id)];
            if (id && !w && apps[@(owner.app.processIdentifier)] == owner) {
                w = [TlWindow new];
                w.owner = owner;
                w.id = id;
                w.element = (AXUIElementRef)CFRetain(element);
                windows[@(id)] = w;
                AXUIElementRef kept = w.element;
                AXObserverRef observer = owner.observer;
                dispatch_async(owner.queue, ^{
                    CFStringRef names[] = {kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                        kAXMovedNotification, kAXResizedNotification};
                    for (size_t i = 0; i < sizeof names / sizeof *names; i++) AXObserverAddNotification(observer, kept, names[i], (void *)(uintptr_t)w.id);
                });
            }
            if (w && item && !w.reported) {
                w.reported = YES;
                if (initial) item->event.flags |= FlagInitial;
                push(item);
                if (item->event.flags & FlagDialog) look_again(w, 125);
            }
            if (then) then();
            CFRelease(element);
        });
    });
}

static void withdraw(uint32_t id, BOOL gone) {
    TlWindow *w = windows[@(id)];
    if (!w) return;
    TlItem *item = [TlItem new];
    item->event.kind = EvRemoved;
    item->event.id = id;
    item->event.flags = gone;
    if (w.reported || gone) push(item);
    w.reported = NO;
    if (gone) [windows removeObjectForKey:@(id)];
}

static void scan(TlApp *owner, BOOL initial) {
    dispatch_async(owner.queue, ^{
        NSArray *list = ax_copy(owner.element, kAXWindowsAttribute);
        dispatch_async(dispatch_get_main_queue(), ^{
            for (id element in list) inspect(owner, (__bridge AXUIElementRef)element, initial, nil);
        });
    });
}

/// Asks the front app which window has the keyboard, and reports it.
static void report_focus(TlApp *owner) {
    dispatch_async(owner.queue, ^{
        id element = ax_copy(owner.element, kAXFocusedWindowAttribute);
        if (!element) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            inspect(owner, (__bridge AXUIElementRef)element, NO, ^{
                if (NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier != owner.app.processIdentifier) return;
                CGWindowID id = 0;
                _AXUIElementGetWindow((__bridge AXUIElementRef)element, &id);
                if (windows[@(id)].reported) push_simple(EvFocused, id);
            });
        });
    });
}

/// Starts watching an app. A new app may not answer yet, so this tries again for a few seconds.
static void watch(NSRunningApplication *app, int tries) {
    pid_t pid = app.processIdentifier;
    if (pid <= 0 || pid == getpid() || app.terminated || apps[@(pid)]) return;
    if (app.activationPolicy != NSApplicationActivationPolicyRegular) return;
    if (rehearsing && ![app.bundleIdentifier isEqual:@"dev.cashd.tilux.probe"]) return;
    TlApp *owner = [[TlApp alloc] initWithApp:app];
    AXObserverRef observer = NULL;
    if (AXObserverCreate(pid, on_ax, &observer) != kAXErrorSuccess) return;
    owner.observer = observer;
    apps[@(pid)] = owner;
    BOOL initial = starting;
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), kCFRunLoopCommonModes);
    dispatch_async(owner.queue, ^{
        AXError a = AXObserverAddNotification(observer, owner.element, kAXWindowCreatedNotification, (void *)(uintptr_t)pid);
        AXError b = AXObserverAddNotification(observer, owner.element, kAXFocusedWindowChangedNotification, (void *)(uintptr_t)pid);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (a == kAXErrorSuccess && b == kAXErrorSuccess) {
                scan(owner, initial);
                report_focus(owner);
                return;
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), kCFRunLoopCommonModes);
            if (apps[@(pid)] == owner) [apps removeObjectForKey:@(pid)];
            if (tries > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ watch(app, tries - 1); });
        });
    });
}

static void unwatch(pid_t pid) {
    TlApp *owner = apps[@(pid)];
    if (!owner) return;
    for (TlWindow *w in windows.allValues)
        if (w.owner == owner) withdraw(w.id, YES);
    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(owner.observer), kCFRunLoopCommonModes);
    [apps removeObjectForKey:@(pid)];
}

/// Reports windows that moved without the mouse, once per burst.
static void flush_moved(void) {
    flush_queued = NO;
    for (NSNumber *id in moved) push_frame(EvMoved, id.unsignedIntValue);
    [moved removeAllObjects];
}

static void on_ax(AXObserverRef observer, AXUIElementRef element, CFStringRef name, void *context) {
    (void)observer;
    uint32_t key = (uint32_t)(uintptr_t)context;
    if (CFEqual(name, kAXWindowCreatedNotification)) {
        TlApp *owner = apps[@((pid_t)key)];
        if (owner) inspect(owner, element, NO, nil);
        return;
    }
    if (CFEqual(name, kAXFocusedWindowChangedNotification)) {
        TlApp *owner = apps[@((pid_t)key)];
        if (owner) report_focus(owner);
        return;
    }
    TlWindow *w = windows[@(key)];
    if (!w) return;
    if (CFEqual(name, kAXUIElementDestroyedNotification)) {
        withdraw(key, YES);
    } else if (CFEqual(name, kAXWindowMiniaturizedNotification)) {
        withdraw(key, NO);
    } else if (CFEqual(name, kAXWindowDeminiaturizedNotification)) {
        inspect(w.owner, w.element, NO, nil);
    } else {
        if (CFEqual(name, kAXResizedNotification)) {
            // Entering or leaving native full screen shows up as a resize.
            dispatch_async(w.owner.queue, ^{
                BOOL full = ax_bool(w.element, CFSTR("AXFullScreen"));
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (full) withdraw(w.id, NO);
                    else if (!w.reported && windows[@(w.id)] == w) inspect(w.owner, w.element, NO, nil);
                });
            });
        }
        if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)) {
            [dragged addObject:@(key)];
            return;
        }
        [moved addObject:@(key)];
        if (flush_queued) return;
        flush_queued = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ flush_moved(); });
    }
}

// ---- Start and event loop

@interface TlStatusTarget : NSObject
@end
@implementation TlStatusTarget
- (void)toggle:(NSStatusBarButton *)sender {
    tl_panel_toggle(sender);
}
@end

static OSStatus on_hotkey(EventHandlerCallRef next, EventRef event, void *context) {
    (void)next;
    (void)context;
    EventHotKeyID key;
    GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof key, NULL, &key);
    TlItem *item = [TlItem new];
    item->event.kind = EvHotkey;
    item->event.id = key.id & 0xffff;
    item->event.flags = key.id >> 16;
    push(item);
    return noErr;
}

/// Since macOS 27.3 people can allow single apps, and the plain question then answers yes as well.
/// Older versions do not have these two names, so they are looked up at run time.
uint8_t tl_access(uint8_t ask) {
    NSDictionary *options = @{(__bridge id)kAXTrustedCheckOptionPrompt: @(ask != 0)};
    if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options)) return 0;
    CFStringRef *target = dlsym(RTLD_DEFAULT, "kAXTrustedCheckOptionTargetBundleIdentifier");
    CFStringRef *all = dlsym(RTLD_DEFAULT, "kAXTrustedCheckTargetAllApplications");
    if (!target || !all) return 2;
    NSDictionary *every = @{(__bridge id) * target: (__bridge id) * all};
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)every) ? 2 : 1;
}

static BOOL chain_is_mine(NSString *path) {
    char real[PATH_MAX];
    if (!realpath(path.fileSystemRepresentation, real)) return NO;
    for (NSString *at = @(real);; at = at.stringByDeletingLastPathComponent) {
        struct stat info;
        if (stat(at.fileSystemRepresentation, &info) != 0) return NO;
        if (info.st_uid != getuid() && info.st_uid != 0) return NO;
        if (info.st_mode & (S_IWGRP | S_IWOTH)) return NO;
        if (at.length <= 1) return YES;
    }
}

/// Whether only this user and root can change the file, what it links to, and the folders above both.
/// Access control lists are not read.
uint8_t tl_only_mine(const uint8_t *text, size_t len) {
    NSString *path = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    return path && chain_is_mine(path) && chain_is_mine(path.stringByDeletingLastPathComponent);
}

/// Writes an id that stays the same until the Mac restarts, and returns its length.
uint32_t tl_session(uint8_t *out, size_t cap) {
    char id[64] = {0};
    size_t len = sizeof id - 1;
    if (sysctlbyname("kern.bootsessionuuid", id, &len, NULL, 0) != 0) return 0;
    len = MIN(strlen(id), cap);
    memcpy(out, id, len);
    return (uint32_t)len;
}

uint8_t tl_aerospace_running(void) { return [NSRunningApplication runningApplicationsWithBundleIdentifier:@"bobko.aerospace"].count > 0; }

void tl_sleep_ms(uint32_t ms) { usleep(ms * 1000); }

uint64_t tl_now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / NSEC_PER_MSEC; }

static void prepare(void) {
    apps = [NSMutableDictionary new];
    windows = [NSMutableDictionary new];
    pending = [NSMutableArray new];
    dragged = [NSMutableSet new];
    moved = [NSMutableSet new];
    load_private_calls();
    tl_reports_leave_to_macos();

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [NSApp finishLaunching];
    pool = objc_autoreleasePoolPush();
}

/// Without `manage` this only prepares the event queue, and leaves windows, keys and the menu bar alone.
/// Setup calls it that way first, and once more to begin.
void tl_start(uint8_t manage) {
    if (!pending) prepare();
    if (!manage) return;

    static TlStatusTarget *target;
    target = [TlStatusTarget new];
    status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    status.button.target = target;
    status.button.action = @selector(toggle:);

    EventTypeSpec pressed = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallEventHandler(GetEventDispatcherTarget(), on_hotkey, 1, &pressed, NULL, NULL);

    static dispatch_source_t sources[2];
    int signals[2] = {SIGTERM, SIGINT};
    for (int i = 0; i < 2; i++) {
        signal(signals[i], SIG_IGN);
        sources[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, signals[i], 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(sources[i], ^{ push_simple(EvQuit, 0); });
        dispatch_resume(sources[i]);
    }

    static __unused id monitor;
    monitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseUp handler:^(NSEvent *event) {
        (void)event;
        for (NSNumber *id in dragged) push_frame(EvDropped, id.unsignedIntValue);
        [dragged removeAllObjects];
    }];

    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    void (^on)(NSNotificationName, void (^)(NSRunningApplication *)) = ^(NSNotificationName name, void (^run)(NSRunningApplication *)) {
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) { run(note.userInfo[NSWorkspaceApplicationKey]); }];
    };
    on(NSWorkspaceDidLaunchApplicationNotification, ^(NSRunningApplication *app) { watch(app, 20); });
    on(NSWorkspaceDidTerminateApplicationNotification, ^(NSRunningApplication *app) { unwatch(app.processIdentifier); });
    on(NSWorkspaceDidActivateApplicationNotification, ^(NSRunningApplication *app) {
        TlApp *owner = apps[@(app.processIdentifier)];
        if (owner) report_focus(owner);
        else watch(app, 20);
    });
    on(NSWorkspaceDidHideApplicationNotification, ^(NSRunningApplication *app) {
        for (TlWindow *w in windows.allValues)
            if (w.owner.app.processIdentifier == app.processIdentifier) withdraw(w.id, NO);
    });
    on(NSWorkspaceDidUnhideApplicationNotification, ^(NSRunningApplication *app) {
        TlApp *owner = apps[@(app.processIdentifier)];
        if (owner) scan(owner, NO);
    });
    on(NSWorkspaceActiveSpaceDidChangeNotification, ^(NSRunningApplication *app) {
        (void)app;
        for (TlApp *owner in apps.allValues)
            if (!owner.app.hidden) scan(owner, NO);
    });
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                    (void)note;
                                                    push_simple(EvMonitors, 0);
                                                }];

    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications)
        if (!app.hidden) watch(app, 20);
    starting = NO;
    if (!rehearsing) tl_reports_start();
}

/// Called before `tl_start`. Only windows of the probe app are managed, and the switches come by themselves.
void tl_rehearse(uint32_t switches) {
    rehearsing = YES;
    // The windows need a moment to be found. The first switch only makes sure where the others begin.
    for (uint32_t i = 0; i <= switches + 1; i++) {
        int64_t ms = i == 0 ? 3000 : 3600 + 400 * (int64_t)i + (i > switches ? 1000 : 0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (i > switches) tl_push_text(EvQuit, @"");
            else tl_push_text(EvPicked, i % 2 ? @"probe-2" : @"probe-1");
        });
    }
}

static uint32_t put_text(NSString *text, uint8_t *out, size_t cap, size_t *at) {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    // A cut in the middle of a character would not be valid UTF-8, so text that does not fit is left out.
    if (!data || *at + data.length > cap) return 0;
    memcpy(out + *at, data.bytes, data.length);
    *at += data.length;
    return (uint32_t)data.length;
}

/// Waits for the next event. The three texts are written to `text` one after another.
void tl_next(TlEvent *out, uint8_t *text, size_t cap) {
    objc_autoreleasePoolPop(pool);
    while (pending.count == 0) {
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
        }
    }
    pool = objc_autoreleasePoolPush();
    TlItem *item = pending.firstObject;
    [pending removeObjectAtIndex:0];
    *out = item->event;
    size_t at = 0;
    out->app_id_len = put_text(item.appId ?: @"", text, cap, &at);
    out->app_name_len = put_text(item.appName ?: @"", text, cap, &at);
    out->title_len = put_text(item.title ?: @"", text, cap, &at);
}

// ---- Displays

uint32_t tl_monitor_count(void) { return (uint32_t)NSScreen.screens.count; }

void tl_monitor(uint32_t index, TlMonitor *out, uint8_t *name, size_t cap) {
    *out = (TlMonitor){0};
    if (index >= NSScreen.screens.count) return;
    NSScreen *screen = NSScreen.screens[index];
    // AppKit counts up from the bottom of the main display, Accessibility counts down from its top.
    double top = NSMaxY(NSScreen.screens[0].frame);
    NSRect f = screen.frame, v = screen.visibleFrame;
    out->id = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
    out->main = index == 0;
    double frame[4] = {f.origin.x, top - NSMaxY(f), f.size.width, f.size.height};
    double visible[4] = {v.origin.x, top - NSMaxY(v), v.size.width, v.size.height};
    memcpy(out->frame, frame, sizeof frame);
    memcpy(out->visible, visible, sizeof visible);
    size_t at = 0;
    out->name_len = put_text(screen.localizedName, name, cap, &at);
}

// ---- Placing and focusing windows

static void set_front(TlWindow *w) {
    ProcessSerialNumber psn;
    pid_t pid = w.owner.app.processIdentifier;
    if (!sky.set_front || !sky.post_record || !sky.psn_for_pid || sky.psn_for_pid(pid, &psn) != noErr) {
        [w.owner.app activateWithOptions:0];
        return;
    }
    sky.set_front(&psn, w.id, 0x200 /* as if the user had clicked */);
    // The same pair of events that a click on the window sends, so the app makes it the key window.
    uint8_t bytes[0xf8] = {0};
    uint32_t id = w.id;
    bytes[0x04] = 0xf8;
    bytes[0x3a] = 0x10;
    memcpy(bytes + 0x3c, &id, sizeof id);
    memset(bytes + 0x20, 0xff, 0x10);
    bytes[0x08] = 0x01;
    sky.post_record(&psn, bytes);
    bytes[0x08] = 0x02;
    sky.post_record(&psn, bytes);
}

/// Takes the keyboard away from every window by bringing Finder forward without its windows.
static void focus_nothing(void) {
    NSRunningApplication *finder = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"].firstObject;
    ProcessSerialNumber psn;
    if (finder && sky.set_front && sky.psn_for_pid && sky.psn_for_pid(finder.processIdentifier, &psn) == noErr) sky.set_front(&psn, 0, 0x400 /* no windows */);
}

static void apply_place(TlWindow *w, TlPlace p) {
    CGPoint origin = {p.x, p.y};
    CGSize size = {p.w, p.h};
    if (p.flags & PlaceResized) {
        // An app limits a window's size to the display it is on, so resize again after the move.
        ax_set_size(w.element, size);
        ax_set_origin(w.element, origin);
        ax_set_size(w.element, size);
    } else {
        ax_set_origin(w.element, origin);
    }
}

/// Asks the apps to move either the windows that hide or the ones that show, all apps at once.
static void move_windows(const TlPlace *places, size_t count, BOOL hidden, dispatch_group_t group) {
    NSMutableDictionary<NSNumber *, NSMutableArray<NSNumber *> *> *by_app = [NSMutableDictionary new];
    for (size_t i = 0; i < count; i++) {
        TlWindow *w = windows[@(places[i].id)];
        if (!w || !!(places[i].flags & PlaceHidden) != hidden) continue;
        NSNumber *pid = @(w.owner.app.processIdentifier);
        if (!by_app[pid]) by_app[pid] = [NSMutableArray new];
        [by_app[pid] addObject:@(i)];
    }
    for (NSNumber *pid in by_app) {
        TlApp *owner = apps[pid];
        if (!owner) continue;
        NSMutableArray<TlWindow *> *list = [NSMutableArray new];
        NSMutableData *copy = [NSMutableData new];
        for (NSNumber *i in by_app[pid]) {
            [list addObject:windows[@(places[i.unsignedIntegerValue].id)]];
            [copy appendBytes:&places[i.unsignedIntegerValue] length:sizeof(TlPlace)];
        }
        dispatch_group_async(group, owner.queue, ^{
            // With this on, some apps animate every move.
            BOOL enhanced = ax_bool(owner.element, CFSTR("AXEnhancedUserInterface"));
            if (enhanced) AXUIElementSetAttributeValue(owner.element, CFSTR("AXEnhancedUserInterface"), kCFBooleanFalse);
            const TlPlace *p = copy.bytes;
            for (NSUInteger i = 0; i < list.count; i++) apply_place(list[i], p[i]);
            if (enhanced) AXUIElementSetAttributeValue(owner.element, CFSTR("AXEnhancedUserInterface"), kCFBooleanTrue);
        });
    }
}

/// An app answers before its move reaches the WindowServer, so this waits until the moves are there.
/// Some apps need about 30 ms. macOS moves a parked window up again, so only its x can be waited for.
static void wait_for_moves(const TlPlace *places, size_t count, BOOL hidden) {
    uint64_t limit = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + 40 * NSEC_PER_MSEC;
    for (size_t i = 0; i < count; i++) {
        if (!!(places[i].flags & PlaceHidden) != hidden) continue;
        CGRect r;
        while (window_bounds(places[i].id, &r) && (fabs(r.origin.x - places[i].x) > 2 || (!hidden && fabs(r.origin.y - places[i].y) > 2))) {
            if (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) > limit) return;
            usleep(300);
        }
    }
}

/// Applies all places and the focus change, and returns how many microseconds passed until the new
/// windows were there. They arrive on top of the old ones, which leave only afterwards, so the
/// desktop never shows in between. An app that needs longer than the limits catches up on its own.
/// Pausing the WindowServer (SLSDisableUpdate) is no help: on macOS 27.3 it only holds the windows of
/// the program that asks.
uint32_t tl_apply(const TlPlace *places, size_t count, uint8_t change_focus, uint32_t focus, uint32_t bordered) {
    uint64_t began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    size_t arriving = 0;
    for (size_t i = 0; i < count; i++) arriving += !(places[i].flags & PlaceHidden);
    BOOL first = arriving == 0;
    // Without a window to go to, the border must not stay behind around nothing.
    if (!bordered) tl_border_show();

    TlWindow *target = change_focus ? windows[@(focus)] : nil;
    if (target) set_front(target);
    else if (change_focus) focus_nothing();

    dispatch_group_t group = dispatch_group_create();
    move_windows(places, count, first, group);
    if (target) dispatch_group_async(group, target.owner.queue, ^{ AXUIElementPerformAction(target.element, kAXRaiseAction); });
    dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC));
    wait_for_moves(places, count, first);
    uint64_t took = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - began;

    // The border joins its window as soon as that has arrived, before the old windows leave.
    CGRect expected = CGRectNull;
    for (size_t i = 0; i < count; i++)
        if (places[i].id == bordered) expected = CGRectMake(places[i].x, places[i].y, places[i].w, places[i].h);
    if (bordered) tl_border_update(CGRectIsNull(expected) ? NULL : &expected);

    if (arriving > 0 && arriving < count) {
        dispatch_group_t leaving = dispatch_group_create();
        move_windows(places, count, YES, leaving);
        dispatch_group_wait(leaving, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC));
    }
    return (uint32_t)(took / 1000);
}

void tl_close(uint32_t window_id) {
    TlWindow *w = windows[@(window_id)];
    if (!w) return;
    dispatch_async(w.owner.queue, ^{
        id button = ax_copy(w.element, kAXCloseButtonAttribute);
        if (button) AXUIElementPerformAction((__bridge AXUIElementRef)button, kAXPressAction);
    });
}

void tl_mouse(double x, double y, double w, double h, uint8_t lazy) {
    CGEventRef now = CGEventCreate(NULL);
    CGPoint mouse = CGEventGetLocation(now);
    CFRelease(now);
    if (lazy && CGRectContainsPoint(CGRectMake(x, y, w, h), mouse)) return;
    CGWarpMouseCursorPosition(CGPointMake(x + w / 2, y + h / 2));
    CGAssociateMouseAndMouseCursorPosition(true);
}

// ---- Hotkeys, menu bar and commands

static EventHotKeyRef hotkeys[512];
static size_t hotkey_count;

void tl_unbind_all(void) {
    for (size_t i = 0; i < hotkey_count; i++) UnregisterEventHotKey(hotkeys[i]);
    hotkey_count = 0;
}

/// Returns 0 when another program already owns the key.
uint8_t tl_bind(uint32_t code, uint32_t mods) {
    if (hotkey_count == sizeof hotkeys / sizeof *hotkeys) return 0;
    UInt32 carbon = (mods & 1 ? cmdKey : 0) | (mods & 2 ? optionKey : 0) | (mods & 4 ? controlKey : 0) | (mods & 8 ? shiftKey : 0);
    EventHotKeyID key = {.signature = 'tilx', .id = mods << 16 | code};
    if (RegisterEventHotKey(code, carbon, key, GetEventDispatcherTarget(), 0, &hotkeys[hotkey_count]) != noErr) return 0;
    hotkey_count++;
    return 1;
}

/// The first line is the title. The item gets room for the widest line, so that it stays put when the title changes.
void tl_title(const uint8_t *text, size_t len) {
    static NSString *last = @"";
    NSString *labels = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding] ?: @"";
    if (!status || [labels isEqualToString:last]) return;
    last = labels;
    NSArray<NSString *> *lines = [labels componentsSeparatedByString:@"\n"];
    NSDictionary *look = @{NSFontAttributeName: status.button.font ?: [NSFont menuBarFontOfSize:0]};
    CGFloat widest = 0;
    for (NSString *line in lines) widest = MAX(widest, [line sizeWithAttributes:look].width);
    CGFloat length = ceil(widest) + 2 * TitlePadding;
    if (status.length != length) status.length = length;
    status.button.title = lines[0];
}

static NSRegularExpression *pattern_of(const uint8_t *text, size_t len) {
    NSString *pattern = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    return pattern ? [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL] : nil;
}

uint8_t tl_pattern_valid(const uint8_t *text, size_t len) { return pattern_of(text, len) != nil; }

/// Gives up after a moment: some patterns take forever on a text made for that, and a web page can choose its title.
uint8_t tl_pattern_found(const uint8_t *text, size_t len, const uint8_t *in, size_t in_len) {
    NSString *title = [[NSString alloc] initWithBytes:in length:in_len encoding:NSUTF8StringEncoding];
    if (!title) return 0;
    __block uint8_t found = 0;
    uint64_t start = tl_now_ms();
    [pattern_of(text, len) enumerateMatchesInString:title options:NSMatchingReportProgress range:NSMakeRange(0, title.length)
                                         usingBlock:^(NSTextCheckingResult *match, __unused NSMatchingFlags flags, BOOL *stop) {
                                             if (match) found = 1;
                                             if (match || tl_now_ms() - start > 50) *stop = YES;
                                         }];
    return found;
}

void tl_exec(const uint8_t *text, size_t len) {
    NSString *line = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    if (!line) return;
    char *argv[] = {"/bin/sh", "-c", (char *)line.UTF8String, NULL};
    pid_t pid;
    if (posix_spawn(&pid, argv[0], NULL, NULL, argv, environ) != 0) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ waitpid(pid, NULL, 0); });
}
