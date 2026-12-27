// The border around the focused window. It is one see-through panel of Tilux's own that lies directly
// above the window and ignores the mouse. Core Animation draws the ring, so there is no bitmap to
// repaint while a window changes size.
//
// Everything here runs on the main thread. The private WindowServer calls are looked up at run time.
// Without them the corners get a common radius, and the border catches up after a drag, not during it.

#include "tilux.h"
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>

/// Notifications of the WindowServer about one window. Each one starts with the window's id.
enum { WindowClosed = 804, WindowMoved = 806, WindowResized = 807, WindowReordered = 808, WindowShown = 815, WindowHidden = 816 };

static const CGFloat UsualRadius = 16;

static struct {
    int cid;
    CGError (*bounds)(int, uint32_t, CGRect *);
    CGError (*request)(int, const uint32_t *, int);
    CFTypeRef (*query)(int, CFArrayRef, int);
    CFTypeRef (*windows)(CFTypeRef);
    bool (*advance)(CFTypeRef);
    CFArrayRef (*radii)(CFTypeRef, CFIndex);
    CFArrayRef (*resolved_radii)(CFTypeRef, CFIndex);
} sky;

static struct {
    uint32_t id, color;
    double width;
} want;

static NSPanel *panel;
static CALayer *ring;
/// The frame of the window that the border was last drawn for, in WindowServer coordinates.
static CGRect around;
static BOOL check_queued;
static int calm;

/// The WindowServer sends no event for the last step of its own animations. So this looks again a
/// little later, until the window has stayed in place for four looks.
static void look_again(void) {
    if (check_queued) return;
    check_queued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        check_queued = NO;
        CGRect before = around;
        tl_border_update(NULL);
        calm = CGRectEqualToRect(before, around) ? calm + 1 : 0;
        if (want.id && calm < 4) look_again();
    });
}

static void check_later(void) {
    calm = 0;
    look_again();
}

/// A plain move only needs the panel to move along, which is quicker than a full update.
static BOOL move_along(void) {
    CGRect r;
    if (!panel.visible || !sky.bounds || sky.bounds(sky.cid, want.id, &r) != kCGErrorSuccess) return NO;
    if (!CGSizeEqualToSize(r.size, around.size)) return NO;
    CGFloat dx = r.origin.x - around.origin.x, dy = r.origin.y - around.origin.y;
    if (dx != round(dx) || dy != round(dy)) return NO;
    NSPoint p = panel.frame.origin;
    [panel setFrameOrigin:NSMakePoint(p.x + dx, p.y - dy)];
    around = r;
    return YES;
}

static void follow(uint32_t event, uint32_t id) {
    if (!id || id != want.id) return;
    if (event == WindowClosed || event == WindowHidden) {
        [panel orderOut:nil];
        return;
    }
    if (event != WindowMoved || !move_along()) tl_border_update(NULL);
    check_later();
}

static void on_window(uint32_t event, void *data, size_t len, void *context) {
    (void)context;
    uint32_t id;
    if (!data || len < sizeof id) return;
    memcpy(&id, data, sizeof id);
    // AppKit also reads WindowServer events on a thread of its own.
    if (NSThread.isMainThread) follow(event, id);
    else dispatch_async(dispatch_get_main_queue(), ^{ follow(event, id); });
}

static void load_private_calls(void) {
    void *lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    int (*connection)(void) = lib ? dlsym(lib, "SLSMainConnectionID") : NULL;
    if (!connection) return;
    sky.cid = connection();
    sky.bounds = dlsym(lib, "SLSGetWindowBounds");
    sky.query = dlsym(lib, "SLSWindowQueryWindows");
    sky.windows = dlsym(lib, "SLSWindowQueryResultCopyWindows");
    sky.advance = dlsym(lib, "SLSWindowIteratorAdvance");
    sky.radii = dlsym(lib, "SLSWindowIteratorGetCornerRadii");
    sky.resolved_radii = dlsym(lib, "SLSWindowIteratorGetResolvedCornerRadii");
    sky.request = dlsym(lib, "SLSRequestNotificationsForWindows");
    CGError (*listen)(void (*)(uint32_t, void *, size_t, void *), uint32_t, void *) = dlsym(lib, "SLSRegisterNotifyProc");
    if (listen) {
        uint32_t events[] = {WindowClosed, WindowMoved, WindowResized, WindowReordered, WindowShown, WindowHidden};
        for (size_t i = 0; i < sizeof events / sizeof *events; i++) listen(on_window, events[i], NULL);
    }
    // Keeps ⌘⇧4 and Space on the window itself, although the border lies above it.
    CGError (*set_property)(int, uint32_t, CFStringRef, CFTypeRef) = dlsym(lib, "SLSSetWindowProperty");
    if (set_property) set_property(sky.cid, (uint32_t)panel.windowNumber, CFSTR("IgnoreForScreencaptureWindowSelection"), kCFBooleanTrue);
}

/// The corner radius of a window. Windows with a toolbar are rounder than those without.
static CGFloat corner_radius(uint32_t id) {
    if (!sky.query || !sky.windows || !sky.advance || !sky.radii) return UsualRadius;
    CGFloat radius = -1;
    CFTypeRef result = sky.query(sky.cid, (__bridge CFArrayRef)@[@(id)], 1);
    CFTypeRef list = result ? sky.windows(result) : NULL;
    if (list && sky.advance(list)) {
        // Both hand over the array, whatever their names say.
        NSArray<NSNumber *> *radii = sky.resolved_radii ? CFBridgingRelease(sky.resolved_radii(list, 0)) : nil;
        if (!radii.count) radii = CFBridgingRelease(sky.radii(list, 0));
        for (NSNumber *r in radii) radius = MAX(radius, r.doubleValue);
    }
    if (list) CFRelease(list);
    if (result) CFRelease(result);
    return radius < 0 ? UsualRadius : radius;
}

static void make_panel(void) {
    panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                         backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.ignoresMouseEvents = YES;
    panel.hidesOnDeactivate = NO;
    panel.releasedWhenClosed = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    // Transient: Mission Control hides it, because the windows fly away from under it.
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
    panel.accessibilityElement = NO;
    ring = [CALayer layer];
    ring.cornerCurve = kCACornerCurveContinuous;
    NSView *view = [NSView new];
    view.layer = [CALayer layer];
    view.wantsLayer = YES;
    [view.layer addSublayer:ring];
    panel.contentView = view;
    load_private_calls();
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { (void)note; tl_border_update(NULL); }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSSystemColorsDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { (void)note; tl_border_update(NULL); }];
    // Mission Control shows windows in other places and hides the panel. No window reports when it
    // ends, but the panel comes back into view.
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidChangeOcclusionStateNotification object:panel
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        (void)note;
        if (!panel.visible) return;
        tl_border_update(NULL);
        check_later();
    }];
}

/// Chooses the window that gets the border, or none with 0. `color` is 0xRRGGBBAA, and 0 is the
/// accent colour. Nothing changes on screen before `tl_border_update`.
void tl_border(uint32_t id, double width, uint32_t color) {
    if (id && !panel) make_panel();
    if (id != want.id && sky.request) sky.request(sky.cid, &id, id ? 1 : 0);
    want.id = id;
    want.width = width;
    want.color = color;
}

/// For a change that moves no window.
void tl_border_show(void) { tl_border_update(NULL); }

/// Puts the border around its window. `expected` is where the window is about to be, when its app is
/// slow to move it.
void tl_border_update(const CGRect *expected) {
    if (!panel) return;
    NSDictionary *info = nil;
    if (want.id) info = [CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, want.id)) firstObject];
    CGRect r;
    // A window on another native Space, or behind a full screen one, is not on screen.
    if (![info[(id)kCGWindowIsOnscreen] boolValue] || !CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)info[(id)kCGWindowBounds], &r)) {
        [panel orderOut:nil];
        return;
    }
    if (expected) r = *expected;
    around = r;
    // AppKit counts up from the bottom of the main display.
    NSRect outer = NSInsetRect(NSMakeRect(r.origin.x, NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(r), r.size.width, r.size.height),
                               -want.width, -want.width);
    // A panel sits on whole points, and the ring takes up the rest.
    NSRect frame = NSIntegralRect(outer);
    CGFloat radius = corner_radius(want.id);
    NSColor *color = want.color ? [NSColor colorWithSRGBRed:(want.color >> 24) / 255.0 green:(want.color >> 16 & 255) / 255.0
                                                       blue:(want.color >> 8 & 255) / 255.0 alpha:(want.color & 255) / 255.0]
                                : NSColor.controlAccentColor;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    // One pixel lies on the window, to cover the seam between the two smooth edges.
    ring.borderWidth = want.width + 1 / (panel.backingScaleFactor ?: 2);
    ring.borderColor = color.CGColor;
    // The same centre as the window's own corner. A square window keeps a square border.
    ring.cornerRadius = radius > 0 ? radius + want.width : 0;
    if (!NSEqualRects(frame, panel.frame)) [panel setFrame:frame display:NO];
    ring.frame = NSOffsetRect(outer, -frame.origin.x, -frame.origin.y);
    [CATransaction commit];
    panel.level = [info[(id)kCGWindowLayer] integerValue];
    [panel orderWindow:NSWindowAbove relativeTo:want.id];
    [CATransaction flush];
}
