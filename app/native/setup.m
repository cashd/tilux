// Guided setup: one page for access, and one to start Tilux and try a workspace switch. It opens by
// itself when Tilux cannot start without it.
//
// Like the settings window it draws what Blood sends and answers with one line of text. It cannot give
// itself access. It opens the right page of System Settings, and goes on once access is there.

#include "ui.h"
#import <Carbon/Carbon.h>
#include <mach-o/dyld.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

enum { PageAccess, PageStart };

static const CGFloat Width = 460, Height = 420, Margin = 44, Room = Width - 2 * Margin, CapSize = 30;

static NSWindow *window;
static TlFlat *stage;
static NSTextField *warning;
static NSTimer *access_timer;
static CGFloat at;

// ---- What Blood sent, and where the person is

static BOOL loaded, running, found, starting, asked;
static int skipped, page;
static NSString *broken = @"", *workspace = @"";
/// Workspace, modifiers and key cap of each switch to try, and how many are done.
static NSArray<NSArray<NSString *> *> *steps;
static NSUInteger done;

static void build(void);
static void show_page(int next);

static void tell(NSString *line) { tl_push_text(EvSetup, line); }

static BOOL calm(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

/// Since macOS 27.3 an app is added with a button. The list no longer takes an app that is dropped on it.
static BOOL adds_with_button(void) {
    if (@available(macOS 27.3, *)) return YES;
    return NO;
}

/// Whether ⌥ types ASCII characters such as @ or [ on this keyboard, with a key that Tilux would take.
static BOOL option_types(void) {
    TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
    if (!source) return NO;
    NSData *layout = (__bridge NSData *)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
    static const UInt16 taken[] = {4, 38, 40, 37, 18, 19, 20, 21, 23, 22, 26, 28, 25, 44, 43, 3, 27, 24};
    BOOL types = NO;
    for (size_t i = 0; layout && i < sizeof taken / sizeof *taken; i++) {
        UInt32 dead = 0;
        UniChar out[4];
        UniCharCount count = 0;
        OSStatus status =
            UCKeyTranslate(layout.bytes, taken[i], kUCKeyActionDown, optionKey >> 8, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 4, &count, out);
        if (status == noErr && count == 1 && out[0] > 0x20 && out[0] < 0x7f) types = YES;
    }
    CFRelease(source);
    return types;
}

// ---- Views

/// Large keycaps in a row. `–` is drawn as plain text between two caps.
@interface TlCaps : TlFlat
@property(strong) NSArray<NSString *> *caps;
@end
@implementation TlCaps
static NSDictionary *cap_style(void) { return style(15, NSFontWeightMedium, TextBase); }
static CGFloat cap_width(NSString *cap) {
    CGFloat w = ceil([cap sizeWithAttributes:cap_style()].width);
    return [cap isEqual:@"–"] ? w + 4 : MAX(CapSize, w + 16);
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat x = 0;
    for (NSString *cap in self.caps) {
        NSRect r = NSMakeRect(x, 0, cap_width(cap), CapSize);
        if (![cap isEqual:@"–"]) fill_round(r, 7, tone(0x00000014, 0xffffff24));
        NSSize s = [cap sizeWithAttributes:cap_style()];
        [cap drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:cap_style()];
        x += NSWidth(r) + 5;
    }
}
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityStaticTextRole;
}
- (id)accessibilityValue {
    return [self.caps componentsJoinedByString:@" "];
}
@end

static TlCaps *caps_view(NSArray<NSString *> *caps) {
    CGFloat w = 0;
    for (NSString *cap in caps) w += cap_width(cap) + 5;
    TlCaps *view = [[TlCaps alloc] initWithFrame:NSMakeRect(0, 0, MAX(w - 5, 1), CapSize)];
    view.caps = caps;
    return view;
}

/// The app's icon, which older versions of macOS accept in their list of allowed apps.
@interface TlAppIcon : NSImageView <NSDraggingSource>
@end
@implementation TlAppIcon
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (BOOL)mouseDownCanMoveWindow {
    return adds_with_button();
}
- (void)mouseDragged:(NSEvent *)event {
    if (adds_with_button()) return;
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:NSBundle.mainBundle.bundleURL];
    [item setDraggingFrame:self.bounds contents:self.image];
    [self beginDraggingSessionWithItems:@[item] event:event source:self];
}
- (void)mouseDown:(NSEvent *)event {
    if (adds_with_button()) [super mouseDown:event];
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session;
    (void)context;
    return NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
}
@end

/// A veil over the glass.
@interface TlVeil : TlFlat
@end
@implementation TlVeil
- (void)drawRect:(NSRect)dirty {
    [tone(0xffffffe0, 0x161616d9) setFill];
    NSRectFillUsingOperation(dirty, NSCompositingOperationSourceOver);
}
@end

/// Puts a view in the middle, below the last one.
static void add(NSView *view, CGFloat space) {
    at += space;
    view.frameOrigin = NSMakePoint(round((Width - NSWidth(view.frame)) / 2), at);
    [stage addSubview:view];
    at += NSHeight(view.frame);
}

static void words(NSString *string, CGFloat size, NSFontWeight weight, NSColor *color, CGFloat space) {
    NSTextField *field = text(string, size, weight, color);
    field.maximumNumberOfLines = 0;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.alignment = NSTextAlignmentCenter;
    field.frameSize = [field sizeThatFits:NSMakeSize(Room, 200)];
    add(field, space);
}

static void icon_and_title(NSString *title) {
    TlAppIcon *icon = [TlAppIcon new];
    icon.image = [NSApp.applicationIconImage copy];
    icon.image.size = NSMakeSize(88, 88);
    [icon setFrameSize:NSMakeSize(88, 88)];
    add(icon, 0);
    words(title, 22, NSFontWeightSemibold, TextBase, 14);
}

static NSButton *button(NSString *name, dispatch_block_t run) {
    NSButton *b = [NSButton buttonWithTitle:name target:nil action:nil];
    b.controlSize = NSControlSizeLarge;
    [b sizeToFit];
    return on(b, ^(id sender) {
        (void)sender;
        run();
    });
}

/// The one thing to do on a page, always at the same height.
static void main_button(NSString *name, BOOL enabled, dispatch_block_t run) {
    NSButton *b = button(name, run);
    b.keyEquivalent = @"\r";
    b.enabled = enabled;
    [b setFrameSize:NSMakeSize(MAX(180, NSWidth(b.frame) + 16), NSHeight(b.frame))];
    at = Height - 96;
    add(b, 0);
}

static void complain(NSString *why) {
    warning.stringValue = why;
    warning.toolTip = why;
    NSAccessibilityPostNotificationWithUserInfo(
        window, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey: why,
            NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh)});
}

// ---- Access

static void show_details(NSView *from) {
    NSString *string = [NSString
        stringWithFormat:@"macOS has one permission for moving other apps’ windows, and it allows far more than Tilux uses.\n\n"
                         @"Tilux reads the titles, positions and sizes of windows, and moves them. It does not read what is inside windows or what you "
                         @"type in other apps, and it has no code that goes online.\n\n%@You can take access back in System Settings at any time.",
        adds_with_button() ? @"If you click Choose Apps instead of Override System Protections, Tilux arranges only the apps you pick.\n\n" : @""];
    NSTextField *field = text(string, 12, NSFontWeightRegular, TextBase);
    field.maximumNumberOfLines = 0;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.frameSize = [field sizeThatFits:NSMakeSize(300, 400)];
    field.frameOrigin = NSMakePoint(16, 16);
    NSViewController *content = [NSViewController new];
    content.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(field.frame) + 32, NSHeight(field.frame) + 32)];
    [content.view addSubview:field];
    NSPopover *popover = [NSPopover new];
    popover.contentViewController = content;
    popover.behavior = NSPopoverBehaviorTransient;
    [popover showRelativeToRect:from.bounds ofView:from preferredEdge:NSMinYEdge];
}

static void open_pane(void) {
    asked = YES;
    // Asking first makes macOS list Tilux, so that nobody has to search for it.
    tl_access(1);
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
    build();
    // Make room for System Settings. This window stays in front, so its line can be read meanwhile.
    NSRect screen = (window.screen ?: NSScreen.mainScreen).visibleFrame, f = window.frame;
    f.origin = NSMakePoint(NSMaxX(screen) - NSWidth(f) - 16, NSMidY(screen) - NSHeight(f) / 2);
    [window setFrame:f display:YES animate:!calm()];
}

static void page_access(void) {
    icon_and_title(@"Let Tilux move your windows");
    if (!asked) {
        words(@"macOS will warn about everything this could allow. Tilux only reads window titles and positions, and moves windows.", 13, NSFontWeightRegular,
            TextMuted, 8);
    } else if (adds_with_button()) {
        words(@"Click + and pick Tilux.\nThen choose Override System Protections.", 15, NSFontWeightMedium, TextBase, 10);
    } else {
        words(@"Turn on Tilux in the list.\nNot there? Drag its icon from here.", 15, NSFontWeightMedium, TextBase, 10);
    }
    __block __weak NSButton *anchor;
    NSButton *more = button(@"What does this allow?", ^{ show_details(anchor); });
    anchor = more;
    more.bordered = NO;
    more.controlSize = NSControlSizeRegular;
    more.contentTintColor = Accent;
    more.font = [NSFont systemFontOfSize:12];
    [more sizeToFit];
    add(more, 10);
    main_button(asked ? @"Open System Settings Again" : @"Open System Settings", YES, ^{ open_pane(); });
}

/// Asks in a new process, because one that started without access can keep the old answer.
static uint8_t ask_afresh(void) {
    char path[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0) return 0;
    char *argv[] = {path, "--access", NULL};
    pid_t pid;
    int result = 0;
    if (posix_spawn(&pid, path, NULL, NULL, argv, environ) != 0) return 0;
    if (waitpid(pid, &result, 0) != pid || !WIFEXITED(result)) return 0;
    return (uint8_t)WEXITSTATUS(result);
}

/// Opens Tilux again, so that it gets the new answer itself. Only once: if that does not help, doing it
/// again would not either.
static void reopen(void) {
    static BOOL tried;
    if (tried || [NSProcessInfo.processInfo.arguments containsObject:@"reopened"] || ![NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;
    tried = YES;
    NSWorkspaceOpenConfiguration *open = [NSWorkspaceOpenConfiguration configuration];
    open.createsNewApplicationInstance = YES;
    open.arguments = @[@"--setup", @"reopened"];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:NSBundle.mainBundle.bundleURL configuration:open
                                    completionHandler:^(NSRunningApplication *app, NSError *error) {
                                        (void)app;
                                        if (!error) dispatch_async(dispatch_get_main_queue(), ^{ tell(@"closed"); });
                                    }];
}

static void check_access(void) {
    static BOOL busy;
    if (tl_access(0)) {
        show_page(PageStart);
        [NSApp activate];
        [window makeKeyAndOrderFront:nil];
        return;
    }
    if (busy) return;
    busy = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        uint8_t afresh = ask_afresh();
        dispatch_async(dispatch_get_main_queue(), ^{
            busy = NO;
            if (afresh && page == PageAccess && window.visible && !tl_access(0)) reopen();
        });
    });
}

static void watch_access(BOOL watch) {
    [access_timer invalidate];
    access_timer = watch ? [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        check_access();
    }] : nil;
}

// ---- Start, and a first switch

static NSString *new_modifier(void) { return option_types() ? @"ctrl-alt" : @"alt"; }

static void start(void) {
    starting = YES;
    build();
    tell(found ? @"start" : [@"start\t" stringByAppendingString:new_modifier()]);
    // The windows need a moment to report themselves. After that Blood knows where the person is.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (starting) tell(@"open");
    });
}

static void quit_aerospace(void) {
    starting = YES;
    build();
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"bobko.aerospace"]) [app terminate];
    __block int tries = 20;
    [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        BOOL gone = !tl_aerospace_running();
        if (!gone && --tries > 0) return;
        [timer invalidate];
        if (!window.visible) return;
        if (gone) {
            start();
            return;
        }
        starting = NO;
        build();
        complain(@"AeroSpace did not quit. Quit it from its menu.");
    }];
}

static void page_start(void) {
    if (!running) {
        icon_and_title(starting ? @"Starting" : @"Ready");
        BOOL rival = tl_aerospace_running();
        if (found) {
            NSString *line = @"Your shortcuts stay as they are.\nYour windows will move side by side.";
            if (skipped)
                line =
                    [line stringByAppendingFormat:@"\n%d %@ skipped. Settings > General lists them.", skipped, skipped == 1 ? @"setting is" : @"settings are"];
            words(line, 13, NSFontWeightRegular, TextMuted, 8);
        } else {
            words(broken.length ? @"Your old config file has a mistake, so Tilux starts with its own shortcuts. Your windows will move side by side."
                                : @"Your windows will move side by side.\nThese keys switch workspaces:",
                13, NSFontWeightRegular, TextMuted, 8);
            uint32_t mods = [new_modifier() isEqual:@"alt"] ? ModAlt : ModCtrl | ModAlt;
            add(caps_view([caps_of(mods, @"") arrayByAddingObjectsFromArray:@[@"1", @"–", @"9"]]), 14);
        }
        main_button(starting ? @"Starting" : rival ? @"Quit AeroSpace and Start" : @"Start Tilux", !starting, ^{ rival ? quit_aerospace() : start(); });
        return;
    }
    if (done < steps.count) {
        NSArray<NSString *> *s = steps[done];
        icon_and_title(done ? @"Now come back" : @"Try a switch");
        words([NSString stringWithFormat:done ? @"Your windows are on workspace %@. Press" : @"To go to workspace %@, press", s[1]], 13, NSFontWeightRegular,
            TextMuted, 8);
        add(caps_view(caps_of((uint32_t)s[2].intValue, s[3])), 14);
        main_button(@"Skip", YES, ^{
            done = steps.count;
            build();
        });
        return;
    }
    icon_and_title(@"You’re all set");
    words(@"Tilux is in your menu bar, with all workspaces and Settings.", 13, NSFontWeightRegular, TextMuted, 8);
    NSView *login = tl_login_switch(^(NSString *why) { complain(why); });
    login.accessibilityLabel = @"Open at login";
    NSTextField *name = text(@"Open at login", 13, NSFontWeightRegular, TextBase);
    [login layoutSubtreeIfNeeded];
    [(NSSwitch *)login sizeToFit];
    TlFlat *pair = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(name.frame) + 10 + NSWidth(login.frame), 24)];
    name.frameOrigin = NSMakePoint(0, round((24 - NSHeight(name.frame)) / 2));
    login.frameOrigin = NSMakePoint(NSWidth(name.frame) + 10, round((24 - NSHeight(login.frame)) / 2));
    [pair addSubview:name];
    [pair addSubview:login];
    add(pair, 18);
    main_button(@"Done", YES, ^{ [window performClose:nil]; });
}

// ---- The window

static void build(void) {
    for (NSView *view in stage.subviews.copy) [view removeFromSuperview];
    at = 48;
    if (page == PageAccess) page_access();
    else page_start();
    warning = text(@"", 12, NSFontWeightRegular, Danger);
    warning.alignment = NSTextAlignmentCenter;
    warning.frame = NSMakeRect(20, Height - 34, Width - 40, 16);
    [stage addSubview:warning];
}

static void show_page(int next) {
    page = next;
    watch_access(page == PageAccess);
    build();
    NSAccessibilityPostNotification(window, NSAccessibilityLayoutChangedNotification);
    if (calm()) return;
    stage.alphaValue = 0;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.2;
        stage.animator.alphaValue = 1;
    }];
}

@interface TlSetupWindow : NSWindow <NSWindowDelegate>
@end
@implementation TlSetupWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ([super performKeyEquivalent:event]) return YES;
    NSEventModifierFlags all = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift;
    if ((event.modifierFlags & all) != NSEventModifierFlagCommand || ![event.charactersIgnoringModifiers isEqual:@"w"]) return NO;
    [self performClose:nil];
    return YES;
}
- (void)windowWillClose:(NSNotification *)note {
    (void)note;
    watch_access(NO);
    tell(@"closed");
}
@end

static void make_window(void) {
    NSWindowStyleMask look = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView;
    TlSetupWindow *made = [[TlSetupWindow alloc] initWithContentRect:NSMakeRect(0, 0, Width, Height) styleMask:look backing:NSBackingStoreBuffered defer:YES];
    window = made;
    made.delegate = made;
    made.title = @"Tilux Setup";
    made.titleVisibility = NSWindowTitleHidden;
    made.titlebarAppearsTransparent = YES;
    made.movableByWindowBackground = YES;
    made.releasedWhenClosed = NO;
    made.opaque = NO;
    made.backgroundColor = NSColor.clearColor;
    [made standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
    [made standardWindowButton:NSWindowZoomButton].hidden = YES;
    // In front of System Settings, whose steps it explains, and of the windows that Tilux arranges.
    made.level = NSFloatingWindowLevel;
    made.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenNone;
    stage = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Width, Height)];
    // Mostly opaque, because clear glass turns dark over a dark window and black text on it is lost.
    TlVeil *root = [[TlVeil alloc] initWithFrame:stage.frame];
    [root addSubview:stage];
    NSView *glass = tl_on_glass(root, 0);
    NSView *content = [[NSView alloc] initWithFrame:root.frame];
    [content addSubview:glass];
    made.contentView = content;
    [made center];
}

void tl_setup_open(void) {
    if (!window) make_window();
    // The answer to this shows the window.
    tell(@"open");
}

/// Takes what `core/setup.blood` describes and shows it.
void tl_setup(const uint8_t *bytes, size_t len) {
    NSString *model = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (!model || !window) return;
    NSMutableArray *next = [NSMutableArray new];
    for (NSString *line in [model componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
        if ([f[0] isEqual:@"state"] && f.count == 5) {
            running = f[1].intValue;
            found = f[2].intValue;
            skipped = f[3].intValue;
            broken = f[4];
        } else if ([f[0] isEqual:@"try"] && f.count == 4) {
            [next addObject:f];
        }
    }
    steps = next;
    done = 0;
    starting = NO;
    if (loaded) {
        if (window.visible) build();
        return;
    }
    loaded = YES;
    show_page(tl_access(0) ? PageStart : PageAccess);
    [window makeKeyAndOrderFront:nil];
    [NSApp activate];
}

/// The workspace that the person is in now.
void tl_setup_at(const uint8_t *bytes, size_t len) {
    NSString *next = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] ?: @"";
    if ([next isEqual:workspace]) return;
    workspace = next;
    if (!window.visible || page != PageStart || done >= steps.count || ![steps[done][1] isEqual:next]) return;
    done++;
    build();
}

/// Tells the person why Tilux did not start.
void tl_setup_note(const uint8_t *bytes, size_t len) {
    if (!window.visible) return;
    starting = NO;
    build();
    complain([[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] ?: @"");
}
