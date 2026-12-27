// Guided setup: shortcuts, access, and a first workspace switch. It opens by itself when Tilux cannot
// start without it, and from Settings later.
//
// Like the settings window it draws what Blood sends and answers with one line of text. It cannot give
// itself access. It explains what macOS is about to show, and notices when access is there.

#include "ui.h"
#include <mach-o/dyld.h>
#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

enum { PageWelcome, PageKeys, PageAccess, PageStart };

static const CGFloat Width = 640, Height = 620, Frame = 8, Footer = 60;
static const CGFloat StageWidth = Width - 2 * Frame, StageHeight = Height - Frame - Footer;
static const CGFloat Margin = 40, Room = StageWidth - 2 * Margin;

static NSWindow *window;
static TlFlat *stage, *footer;
static NSTextField *warning;
static NSTimer *access_timer;
static CGFloat at;

// ---- What Blood sent, and what the person chose

static BOOL loaded, running, own, found, starting, asked;
static int shortcuts, rules, skipped;
static NSString *broken = @"", *workspace = @"";
/// Workspace, modifiers and key cap of each switch to try, and how many are done.
static NSArray<NSArray<NSString *> *> *steps;
static NSUInteger done;
static BOOL fresh, arrows, control;
/// The last answer of macOS: nothing, some apps or every app.
static uint8_t access_level;
static int page;

static void build(void);
static void complain(NSString *why);
static void show_page(int next);

static void send(NSArray<NSString *> *fields) { tl_push_text(EvSetup, [fields componentsJoinedByString:@"\t"]); }

static BOOL has_aerospace(void) { return found && !own && !broken.length; }

static NSArray<NSNumber *> *pages(void) {
    // Someone with their own file has chosen already, and setup never replaces that file.
    return running || own ? @[@(PageWelcome), @(PageAccess), @(PageStart)] : @[@(PageWelcome), @(PageKeys), @(PageAccess), @(PageStart)];
}

static BOOL calm(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

/// macOS has renamed this permission twice.
static NSString *pane_name(void) {
    if (@available(macOS 27.3, *)) return @"System & App Protection Override";
    if (@available(macOS 27.0, *)) return @"Device Control and Data Access";
    return @"Accessibility";
}

static BOOL new_pane(void) {
    if (@available(macOS 27.3, *)) return YES;
    return NO;
}

// ---- Keycaps to look at

static const CGFloat CapSize = 26;

/// Keycaps in a row. `@"–"` is drawn as plain text between two caps.
@interface TlCaps : TlFlat
@property(strong) NSArray<NSString *> *caps;
@end
@implementation TlCaps
static NSDictionary *cap_style(void) { return style(13, NSFontWeightMedium, TextBase); }
static CGFloat cap_width(NSString *cap) {
    CGFloat w = ceil([cap sizeWithAttributes:cap_style()].width);
    return [cap isEqual:@"–"] ? w + 4 : MAX(CapSize, w + 14);
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat x = 0;
    for (NSString *cap in self.caps) {
        NSRect r = NSMakeRect(x, 0, cap_width(cap), CapSize);
        if (![cap isEqual:@"–"]) fill_round(r, 6, CapFill);
        NSSize s = [cap sizeWithAttributes:cap_style()];
        [cap drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:cap_style()];
        x += NSWidth(r) + 4;
    }
}
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityStaticTextRole; }
- (id)accessibilityValue { return [self.caps componentsJoinedByString:@" "]; }
@end

static TlCaps *caps_view(NSArray<NSString *> *caps) {
    CGFloat w = 0;
    for (NSString *cap in caps) w += cap_width(cap) + 4;
    TlCaps *view = [[TlCaps alloc] initWithFrame:NSMakeRect(0, 0, MAX(w - 4, 1), CapSize)];
    view.caps = caps;
    return view;
}

// ---- The picture on the first page

/// A small display where workspaces switch, in the shapes and colours of the app icon.
@interface TlScene : TlFlat
@property(assign) NSUInteger moment;
@property(strong) NSTimer *timer;
@end
@implementation TlScene
/// Workspace, focused tile, keys and what they do.
static NSArray<NSArray *> *moments(void) {
    return @[@[@1, @0, @[@"⌥", @"1"], @"Go to workspace 1"], @[@1, @1, @[@"⌥", @"L"], @"Focus the window on the right"],
             @[@1, @2, @[@"⌥", @"J"], @"Focus the window below"], @[@2, @0, @[@"⌥", @"2"], @"Go to workspace 2"],
             @[@2, @1, @[@"⌥", @"L"], @"Focus the window on the right"]];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self.timer invalidate];
    self.timer = nil;
    if (!self.window || calm()) return;
    __weak TlScene *me = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.6 repeats:YES block:^(NSTimer *timer) {
        if (!me) [timer invalidate];
        me.moment = (me.moment + 1) % moments().count;
        me.needsDisplay = YES;
    }];
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSArray *now = moments()[self.moment];
    NSRect screen = NSMakeRect(0, 0, NSWidth(self.bounds), NSHeight(self.bounds) - 46);
    fill_round(screen, 14, tone(0xe6eaeeff, 0x20262cff));
    ring_round(screen, 14, Hairline, 1);
    NSString *number = [now[0] stringValue];
    NSDictionary *look = style(11, NSFontWeightSemibold, TextBase);
    NSSize s = [number sizeWithAttributes:look];
    [number drawAtPoint:NSMakePoint(NSMaxX(screen) - 16 - s.width, 7) withAttributes:look];

    CGFloat gap = 10, top = 28;
    NSRect area = NSMakeRect(gap, top, NSWidth(screen) - 2 * gap, NSHeight(screen) - top - gap);
    CGFloat w = NSWidth(area) - gap, h = (NSHeight(area) - gap) / 2, x = NSMinX(area), y = NSMinY(area);
    NSRect tiles[3];
    NSUInteger count = [now[0] intValue] == 1 ? 3 : 2;
    if (count == 3) {
        CGFloat wide = round(w * 0.6);
        tiles[0] = NSMakeRect(x, y, wide, NSHeight(area));
        tiles[1] = NSMakeRect(x + wide + gap, y, w - wide, h);
        tiles[2] = NSMakeRect(x + wide + gap, y + h + gap, w - wide, h);
    } else {
        tiles[0] = NSMakeRect(x, y, round(w * 0.38), NSHeight(area));
        tiles[1] = NSMakeRect(x + round(w * 0.38) + gap, y, w - round(w * 0.38), NSHeight(area));
    }
    for (NSUInteger i = 0; i < count; i++) {
        if (i == [now[1] unsignedIntegerValue]) {
            NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:tiles[i] xRadius:10 yRadius:10];
            [[[NSGradient alloc] initWithStartingColor:rgba(0xffc96bff) endingColor:rgba(0xf58b3cff)] drawInBezierPath:path angle:90];
        } else {
            fill_round(tiles[i], 10, tone(0x7e8e9c66, 0x7e8e9c59));
        }
    }

    NSDictionary *words = style(13, NSFontWeightRegular, TextMuted);
    NSSize said = [now[3] sizeWithAttributes:words];
    CGFloat all = said.width + 12;
    for (NSString *cap in now[2]) all += cap_width(cap) + 4;
    CGFloat left = round((NSWidth(self.bounds) - all) / 2), line = NSMaxY(screen) + 18;
    for (NSString *cap in now[2]) {
        NSRect r = NSMakeRect(left, line, cap_width(cap), CapSize);
        fill_round(r, 6, CapFill);
        NSSize c = [cap sizeWithAttributes:cap_style()];
        [cap drawAtPoint:NSMakePoint(NSMidX(r) - c.width / 2, NSMidY(r) - c.height / 2) withAttributes:cap_style()];
        left += NSWidth(r) + 4;
    }
    [now[3] drawAtPoint:NSMakePoint(left + 8, line + (CapSize - said.height) / 2) withAttributes:words];
}
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityImageRole; }
- (NSString *)accessibilityLabel { return @"Windows side by side, on two workspaces"; }
@end

// ---- Tilux to drag into System Settings

/// Drags the app itself, so nobody has to find it in a file dialog. A click shows it in Finder.
@interface TlAppIcon : NSImageView <NSDraggingSource>
@end
@implementation TlAppIcon
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)mouseDown:(NSEvent *)event { (void)event; }
- (void)mouseDragged:(NSEvent *)event {
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:NSBundle.mainBundle.bundleURL];
    [item setDraggingFrame:self.bounds contents:self.image];
    [self beginDraggingSessionWithItems:@[item] event:event source:self];
}
- (void)mouseUp:(NSEvent *)event { (void)event; [self accessibilityPerformPress]; }
- (BOOL)accessibilityPerformPress {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[NSBundle.mainBundle.bundleURL]];
    return YES;
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session; (void)context;
    return NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
@end

// ---- Building blocks

static NSTextField *paragraph(NSString *string, CGFloat size, NSFontWeight weight, NSColor *color, CGFloat width) {
    NSTextField *field = text(string, size, weight, color);
    field.maximumNumberOfLines = 0;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.frameSize = [field sizeThatFits:NSMakeSize(width, 400)];
    return field;
}

static void middle(NSView *view, NSView *parent, CGFloat x) {
    view.frameOrigin = NSMakePoint(x, round((NSHeight(parent.bounds) - NSHeight(view.frame)) / 2));
    [parent addSubview:view];
}

static void add(NSView *view, CGFloat space) {
    at += space;
    view.frameOrigin = NSMakePoint(Margin, at);
    [stage addSubview:view];
    at += NSHeight(view.frame);
}

static void title(NSString *string, NSString *more) {
    add(text(string, 24, NSFontWeightSemibold, TextBase), 0);
    if (more.length) add(paragraph(more, 13, NSFontWeightRegular, TextMuted, Room), 8);
}

static void card(NSArray<NSView *> *rows, CGFloat space) {
    CGFloat y = 0;
    NSMutableArray *lines = [NSMutableArray new];
    TlSurface *surface = [TlSurface new];
    for (NSView *row in rows) {
        if (y > 0) [lines addObject:@(y)];
        row.frameOrigin = NSMakePoint(0, y);
        [surface addSubview:row];
        y += NSHeight(row.frame);
    }
    surface.fill = CardFill;
    surface.radius = 10;
    surface.lines = lines;
    surface.frame = NSMakeRect(0, 0, Room, y);
    add(surface, space);
}

/// A line of a card: a mark at the start, a title with more words below it, and a view at the end.
static NSView *row(NSView *mark, NSString *name, NSString *detail, NSView *end) {
    CGFloat x = Edge + (mark ? 34 : 0), width = Room - Edge - x - (end ? NSWidth(end.frame) + 16 : 0);
    NSTextField *first = paragraph(name, 13, NSFontWeightMedium, TextBase, width);
    NSTextField *second = detail.length ? paragraph(detail, 12, NSFontWeightRegular, TextMuted, width) : nil;
    CGFloat words = NSHeight(first.frame) + (second ? 2 + NSHeight(second.frame) : 0);
    TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Room, MAX(46, ceil(words) + 22))];
    CGFloat y = round((NSHeight(view.frame) - words) / 2);
    first.frameOrigin = NSMakePoint(x, y);
    [view addSubview:first];
    if (second) {
        second.frameOrigin = NSMakePoint(x, y + NSHeight(first.frame) + 2);
        [view addSubview:second];
    }
    if (mark) middle(mark, view, Edge + (22 - NSWidth(mark.frame)) / 2);
    if (end) {
        if ([end isKindOfClass:NSSwitch.class]) {
            // A small switch reports the regular size until its first layout.
            [end layoutSubtreeIfNeeded];
            [(NSSwitch *)end sizeToFit];
        }
        if ([end isKindOfClass:NSControl.class] && ![end isKindOfClass:NSButton.class]) end.accessibilityLabel = name;
        middle(end, view, Room - Edge - NSWidth(end.frame));
    }
    return view;
}

static NSImageView *symbol(NSString *name, NSColor *color, CGFloat size) {
    NSImageSymbolConfiguration *look = [[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:color]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:look];
    NSImageView *view = [NSImageView imageViewWithImage:image];
    [view setFrameSize:image.size];
    return view;
}

#define Good tone(0x1f8a4cff, 0x62d08fff)

static NSButton *button(NSString *name, dispatch_block_t run) {
    NSButton *b = [NSButton buttonWithTitle:name target:nil action:nil];
    [b sizeToFit];
    return on(b, ^(id sender) { (void)sender; run(); });
}

static NSSegmentedControl *choice(NSArray<NSString *> *names, NSInteger selected, void (^run)(NSInteger index)) {
    NSSegmentedControl *c = [NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:nil];
    c.selectedSegment = selected;
    [c sizeToFit];
    return on(c, ^(NSSegmentedControl *sender) { run(sender.selectedSegment); });
}

/// One of two cards to pick from.
@interface TlPick : TlHover
@property(assign) BOOL chosen, usable;
@property(copy) NSString *name, *detail;
@property(copy) dispatch_block_t run;
@end
@implementation TlPick
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    fill_round(self.bounds, 10, CardFill);
    if (self.hovered && self.usable && !self.chosen) fill_round(self.bounds, 10, Hover);
    ring_round(self.bounds, 10, self.chosen ? Accent : Hairline, self.chosen ? 2 : 1);
    NSMutableDictionary *more = [style(12, NSFontWeightRegular, self.usable ? TextMuted : TextFaint) mutableCopy];
    [self.name drawInRect:NSMakeRect(16, 16, NSWidth(self.bounds) - 32, 18) withAttributes:style(13, NSFontWeightSemibold, self.usable ? TextBase : TextFaint)];
    NSMutableParagraphStyle *lines = [NSMutableParagraphStyle new];
    lines.lineBreakMode = NSLineBreakByWordWrapping;
    more[NSParagraphStyleAttributeName] = lines;
    [self.detail drawWithRect:NSMakeRect(16, 36, NSWidth(self.bounds) - 32, NSHeight(self.bounds) - 46)
                      options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine attributes:more context:nil];
}
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)mouseDown:(NSEvent *)event { (void)event; [self accessibilityPerformPress]; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (NSString *)accessibilityLabel { return [NSString stringWithFormat:@"%@. %@", self.name, self.detail]; }
- (id)accessibilityValue { return @(self.chosen); }
- (BOOL)isAccessibilityEnabled { return self.usable; }
- (BOOL)accessibilityPerformPress {
    if (!self.usable) return NO;
    self.run();
    return YES;
}
@end

static NSString *count_of(int n, NSString *one, NSString *many) { return [NSString stringWithFormat:@"%d %@", n, n == 1 ? one : many]; }

// ---- Pages

static void page_welcome(void) {
    add([[TlScene alloc] initWithFrame:NSMakeRect(0, 0, Room, 330)], 0);
    title(@"Welcome to Tilux", nil);
    add(paragraph(running ? @"Your windows arrange themselves side by side, and every workspace is one shortcut away. These are the first steps again. They change nothing."
                          : @"Your windows arrange themselves side by side, and every workspace is one shortcut away. Nothing moves until you start Tilux at the end.", 13, NSFontWeightRegular, TextMuted, Room), 8);
}

static void page_keys(void) {
    BOOL file = has_aerospace();
    title(@"Choose your shortcuts", @"You can change every shortcut later in Settings.");
    if (file || broken.length) {
        TlFlat *pair = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Room, 78)];
        CGFloat w = (Room - 12) / 2;
        TlPick *keep = [[TlPick alloc] initWithFrame:NSMakeRect(0, 0, w, 78)], *begin = [[TlPick alloc] initWithFrame:NSMakeRect(w + 12, 0, w, 78)];
        keep.name = @"Keep your AeroSpace setup";
        keep.detail = file ? [NSString stringWithFormat:@"%@ and %@", count_of(shortcuts, @"shortcut", @"shortcuts"), count_of(rules, @"app rule", @"app rules")]
                           : [@"The file has a mistake. " stringByAppendingString:broken];
        keep.toolTip = keep.detail;
        keep.usable = file;
        keep.chosen = !fresh;
        keep.run = ^{ fresh = NO; build(); };
        begin.name = @"Start with new shortcuts";
        begin.detail = @"A small set, made for Tilux";
        begin.usable = YES;
        begin.chosen = fresh;
        begin.run = ^{ fresh = YES; build(); };
        [pair addSubview:keep];
        [pair addSubview:begin];
        add(pair, 20);
    }
    if (!fresh) {
        NSMutableArray *facts = [NSMutableArray arrayWithObject:row(symbol(@"doc.text", TextMuted, 15), @"Tilux reads ~/.aerospace.toml and never changes it",
            @"Your first change in Settings makes a copy for Tilux.", nil)];
        if (skipped) [facts addObject:row(symbol(@"exclamationmark.circle", TextMuted, 15),
            [count_of(skipped, @"setting is", @"settings are") stringByAppendingString:@" skipped"], @"Tilux has no match for them. Settings > General shows the list.", nil)];
        card(facts, 12);
        return;
    }
    uint32_t mods = control ? ModCtrl | ModAlt : ModAlt;
    card(@[row(nil, @"Hold", nil, choice(@[@"⌥ Option", @"⌃ ⌥ Control Option"], control, ^(NSInteger i) { control = i == 1; build(); })),
           row(nil, @"Directions", nil, choice(@[@"H J K L", @"← ↓ ↑ →"], arrows, ^(NSInteger i) { arrows = i == 1; build(); }))], file || broken.length ? 12 : 20);
    NSArray *sides = arrows ? @[@"←", @"↓", @"↑", @"→"] : @[@"H", @"J", @"K", @"L"], *numbers = @[@"1", @"–", @"9"];
    NSArray *(^keys)(uint32_t, NSArray *) = ^(uint32_t more, NSArray *last) { return [caps_of(mods | more, @"") arrayByAddingObjectsFromArray:last]; };
    card(@[row(nil, @"Focus a window", nil, caps_view(keys(0, sides))), row(nil, @"Move a window", nil, caps_view(keys(ModShift, sides))),
           row(nil, @"Go to a workspace", nil, caps_view(keys(0, numbers))),
           row(nil, @"Send a window to a workspace", nil, caps_view(keys(ModShift, numbers)))], 12);
    if (!control) add(paragraph(arrows ? @"With these, ⌥ ← and ⌥ → no longer jump over words while you type. ⌃ ⌥ avoids that."
                                       : @"On some keyboards ⌥ types characters such as @ and [. Choose ⌃ ⌥ if yours does.",
                                12, NSFontWeightRegular, TextMuted, Room), 10);
}

static NSView *number_mark(int n) { return symbol([NSString stringWithFormat:@"%d.circle.fill", n], TextMuted, 17); }

static void open_pane(void) {
    asked = YES;
    // Asking first makes macOS list Tilux, so that it does not have to be searched for.
    tl_access(1);
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
    // Make room for System Settings. This window stays in front, so its steps can be read meanwhile.
    NSRect screen = (window.screen ?: NSScreen.mainScreen).visibleFrame, f = window.frame;
    f.origin = NSMakePoint(NSMaxX(screen) - NSWidth(f) - 16, NSMidY(screen) - NSHeight(f) / 2);
    [window setFrame:f display:YES animate:!calm()];
}

static void page_access(void) {
    if (access_level) {
        title(@"Tilux can move your windows", nil);
        BOOL all = access_level == 2;
        card(@[row(symbol(@"checkmark.circle.fill", Good, 17), all ? @"Access is on for every app" : @"Access is on for the apps you picked",
                   all ? nil : @"Tilux leaves the windows of other apps alone.", nil),
               row(symbol(@"arrow.uturn.backward.circle", TextMuted, 17), @"You can take it back at any time",
                   [NSString stringWithFormat:@"System Settings > Privacy & Security > %@", pane_name()], nil)], 20);
        return;
    }
    title(@"Let Tilux move your windows", new_pane()
        ? @"macOS has one permission for this. It allows far more than Tilux uses, and its warnings list all of it. Tilux does this with it:"
        : @"macOS has one permission for this. It allows more than Tilux uses. Tilux does this with it:");
    NSArray *facts = @[@[@"checkmark", @"Reads the titles, positions and sizes of windows, and moves them"],
                       @[@"xmark", @"Doesn’t read what is inside windows, or what you type in other apps"],
                       @[@"xmark", @"Has no code that goes online"]];
    at += 6;
    for (NSArray<NSString *> *fact in facts) {
        TlFlat *line = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Room, 20)];
        BOOL yes = [fact[0] isEqual:@"checkmark"];
        NSImageView *mark = symbol(fact[0], yes ? Good : TextFaint, 11);
        middle(mark, line, (16 - NSWidth(mark.frame)) / 2);
        middle(text(fact[1], 13, NSFontWeightRegular, TextBase), line, 24);
        add(line, 4);
    }

    TlAppIcon *icon = [TlAppIcon new];
    icon.image = [NSWorkspace.sharedWorkspace iconForFile:NSBundle.mainBundle.bundlePath];
    [icon setFrameSize:NSMakeSize(40, 40)];
    icon.toolTip = @"Drag this into the window that asks for an app, or click to show it in Finder";
    icon.accessibilityLabel = @"Show Tilux in Finder";
    NSView *open = row(number_mark(1), [@"Open " stringByAppendingString:pane_name()], nil, button(@"Open Settings", ^{ open_pane(); }));
    if (new_pane()) {
        card(@[open,
               row(number_mark(2), @"Click + and pick Tilux under Recently Requested", @"Not there? Click Choose App and drag this icon into the window.", icon),
               row(number_mark(3), @"Click Override System Protections", @"Or click Choose Apps, and Tilux arranges only the apps you pick. Set each one to At Any Time.", nil),
               row(number_mark(4), @"Click OK next to all five warnings, then Allow", @"macOS asks for Touch ID or your password at the end.", nil)], 16);
    } else {
        card(@[open, row(number_mark(2), @"Turn on Tilux in the list", @"Not there? Drag this icon into the list.", icon)], 16);
    }
    TlFlat *wait = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Room, 20)];
    NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 16, 16)];
    spin.style = NSProgressIndicatorStyleSpinning;
    spin.controlSize = NSControlSizeSmall;
    [spin startAnimation:nil];
    middle(spin, wait, 2);
    middle(text(@"Waiting for access. This page notices by itself.", 12, NSFontWeightRegular, TextMuted), wait, 26);
    add(wait, 14);
}

static void quit_aerospace(void) {
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:@"bobko.aerospace"]) [app terminate];
    __block int tries = 20;
    [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        BOOL gone = !tl_aerospace_running();
        if (!gone && --tries > 0) return;
        [timer invalidate];
        if (page == PageStart) build();
        if (!gone) complain(@"AeroSpace did not quit. Quit it from its menu, then come back here.");
    }];
}

static void page_start(void) {
    if (!running) {
        title(starting ? @"Starting" : @"Ready to start", starting ? @"Your windows are moving into place."
            : @"Your open windows will move into place side by side. To stop, click Tilux in the menu bar and choose Quit. Hidden windows then come back.");
        if (tl_aerospace_running())
            card(@[row(symbol(@"exclamationmark.triangle.fill", Danger, 16), @"AeroSpace is still running",
                       @"Two window managers undo each other’s work. If AeroSpace opens at login, turn that off as well.", button(@"Quit AeroSpace", ^{ quit_aerospace(); }))], 20);
        return;
    }
    BOOL all = done >= steps.count;
    title(all ? @"You’re all set" : @"Try a switch", all ? @"Tilux is running." : @"Press these keys. This window stays here while your other windows change.");
    NSMutableArray *rows = [NSMutableArray new];
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSArray<NSString *> *s = steps[i];
        BOOL met = i < done;
        [rows addObject:row(symbol(met ? @"checkmark.circle.fill" : @"circle", met ? Good : TextFaint, 17),
            [NSString stringWithFormat:i ? @"Come back to workspace %@" : @"Go to workspace %@", s[1]], nil, caps_view(caps_of((uint32_t)s[2].intValue, s[3])))];
    }
    if (rows.count) card(rows, 20);
    card(@[row(symbol(@"menubar.rectangle", TextMuted, 15), @"Tilux is in your menu bar", @"It shows the workspace you are in. Click it for the others, Settings and Quit.", nil),
           row(symbol(@"power", TextMuted, 15), @"Open at login", nil, tl_login_switch(^(NSString *why) { complain(why); }))], rows.count ? 12 : 20);
}

// ---- Watching for access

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

/// Opens Tilux again where setup is now, so that it gets the new answer itself. Only once: if that
/// does not help, doing it again would not either.
static void reopen(void) {
    static BOOL tried;
    NSArray *arguments = NSProcessInfo.processInfo.arguments;
    if (tried || [arguments containsObject:@"access"] || ![NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;
    tried = YES;
    NSWorkspaceOpenConfiguration *open = [NSWorkspaceOpenConfiguration configuration];
    open.createsNewApplicationInstance = YES;
    open.arguments = @[@"--setup", @"access", fresh ? @"fresh" : @"keep", control ? @"control" : @"option", arrows ? @"arrows" : @"letters"];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:NSBundle.mainBundle.bundleURL configuration:open completionHandler:^(NSRunningApplication *app, NSError *error) {
        (void)app;
        if (!error) dispatch_async(dispatch_get_main_queue(), ^{ send(@[@"closed"]); });
    }];
}

static void got_access(uint8_t level) {
    if (level == access_level) return;
    access_level = level;
    if (page != PageAccess) return;
    build();
    if (level && asked) {
        [NSApp activate];
        [window makeKeyAndOrderFront:nil];
    }
}

static void check_access(void) {
    static BOOL busy;
    uint8_t level = tl_access(0);
    got_access(level);
    if (level || busy) return;
    busy = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        uint8_t afresh = ask_afresh();
        dispatch_async(dispatch_get_main_queue(), ^{
            busy = NO;
            if (afresh && !tl_access(0)) reopen();
        });
    });
}

static void watch_access(BOOL watch) {
    [access_timer invalidate];
    access_timer = watch ? [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) { (void)timer; check_access(); }] : nil;
}

// ---- Around the page

/// Where the person is in setup.
@interface TlDots : TlFlat
@property(assign) NSUInteger count, current;
@end
@implementation TlDots
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    for (NSUInteger i = 0; i < self.count; i++) fill_round(NSMakeRect(14 * i, 0, 6, 6), 3, i == self.current ? TextBase : tone(0x0000002e, 0xffffff38));
}
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityStaticTextRole; }
- (id)accessibilityValue { return [NSString stringWithFormat:@"Step %lu of %lu", (unsigned long)self.current + 1, (unsigned long)self.count]; }
@end

static void start(void) {
    starting = YES;
    build();
    // Not when there is nothing to choose: a file of their own is used as it is.
    send(fresh && !own ? @[@"start", @"fresh", control ? @"ctrl-alt" : @"alt", arrows ? @"arrows" : @"letters"] : @[@"start", @"keep"]);
    // The windows need a moment to report themselves. After that Blood knows where the person is.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (starting) send(@[@"open"]); });
}

static void build(void) {
    for (NSView *view in stage.subviews.copy) [view removeFromSuperview];
    for (NSView *view in footer.subviews.copy) [view removeFromSuperview];
    at = 40;
    void (*draw[])(void) = {page_welcome, page_keys, page_access, page_start};
    draw[page]();
    warning = text(@"", 12, NSFontWeightRegular, Danger);
    warning.frame = NSMakeRect(Margin, StageHeight - 28, Room, 16);
    [stage addSubview:warning];

    NSArray<NSNumber *> *all = pages();
    NSUInteger i = [all indexOfObject:@(page)];
    TlDots *dots = [[TlDots alloc] initWithFrame:NSMakeRect(0, 0, 14 * all.count - 8, 6)];
    dots.count = all.count;
    dots.current = i;
    middle(dots, footer, round((Width - NSWidth(dots.frame)) / 2));
    if (i > 0 && !starting) {
        NSButton *back = button(@"Back", ^{ show_page(all[i - 1].intValue); });
        back.controlSize = NSControlSizeLarge;
        [back sizeToFit];
        middle(back, footer, 24);
    }
    BOOL last = page == PageStart;
    NSButton *next = button(!last ? @"Continue" : running ? @"Done" : @"Start Tilux", ^{
        if (!last) show_page(all[i + 1].intValue);
        else if (running) [window performClose:nil];
        else start();
    });
    next.controlSize = NSControlSizeLarge;
    next.keyEquivalent = @"\r";
    next.enabled = !starting && (page != PageAccess || access_level) && (!last || running || (access_level && !tl_aerospace_running()));
    [next sizeToFit];
    [next setFrameSize:NSMakeSize(MAX(96, NSWidth(next.frame)), NSHeight(next.frame))];
    middle(next, footer, Width - 24 - NSWidth(next.frame));
}

static void show_page(int next) {
    page = next;
    watch_access(page == PageAccess);
    if (page == PageAccess || page == PageStart) access_level = tl_access(0);
    build();
    NSAccessibilityPostNotification(window, NSAccessibilityLayoutChangedNotification);
    if (calm()) return;
    stage.alphaValue = 0;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.2;
        stage.animator.alphaValue = 1;
    }];
}

// ---- The window

@interface TlSetupWindow : NSWindow <NSWindowDelegate>
@end
@implementation TlSetupWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ([super performKeyEquivalent:event]) return YES;
    NSEventModifierFlags held = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift);
    if (held != NSEventModifierFlagCommand || ![event.charactersIgnoringModifiers isEqual:@"w"]) return NO;
    [self performClose:nil];
    return YES;
}
- (void)windowWillClose:(NSNotification *)note {
    (void)note;
    watch_access(NO);
    // Stops the picture, which would otherwise go on behind the scenes.
    for (NSView *view in stage.subviews.copy) [view removeFromSuperview];
    send(@[@"closed"]);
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
    // In front of System Settings, whose steps it explains, and of the windows that Tilux arranges.
    made.level = NSFloatingWindowLevel;
    made.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenNone;

    TlFlat *root = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Width, Height)];
    TlSurface *surface = [[TlSurface alloc] initWithFrame:NSMakeRect(Frame, Frame, StageWidth, StageHeight)];
    surface.fill = PanelFill;
    surface.radius = 8;
    [root addSubview:surface];
    stage = [[TlFlat alloc] initWithFrame:surface.bounds];
    [surface addSubview:stage];
    footer = [[TlFlat alloc] initWithFrame:NSMakeRect(0, Height - Footer, Width, Footer)];
    [root addSubview:footer];
    NSView *glass = tl_on_glass(root, 0);
    if (@available(macOS 26.0, *)) {
        if ([glass isKindOfClass:NSGlassEffectView.class]) ((NSGlassEffectView *)glass).tintColor = tone(0xfafafa99, 0x08080899);
    }
    NSView *content = [[NSView alloc] initWithFrame:root.frame];
    [content addSubview:glass];
    made.contentView = content;
    [made center];
}

void tl_setup_open(void) {
    if (!window) make_window();
    if (!window.visible) loaded = NO;
    // The answer to this shows the window.
    send(@[@"open"]);
}

/// Takes what `core/setup.blood` describes and shows it.
void tl_setup(const uint8_t *bytes, size_t len) {
    NSString *model = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (!model || !window) return;
    NSMutableArray *next = [NSMutableArray new];
    for (NSString *line in [model componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
        if ([f[0] isEqual:@"state"] && f.count == 8) {
            running = f[1].intValue;
            own = f[2].intValue;
            found = f[3].intValue;
            shortcuts = f[4].intValue;
            rules = f[5].intValue;
            skipped = f[6].intValue;
            broken = f[7];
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
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    BOOL again = !running && [arguments containsObject:@"access"], wanted = running || [arguments containsObject:@"--setup"];
    access_level = tl_access(0);
    fresh = again ? [arguments containsObject:@"fresh"] : !has_aerospace();
    if (again) {
        control = [arguments containsObject:@"control"];
        arrows = [arguments containsObject:@"arrows"];
    }
    // Someone who has set up Tilux before only needs the step that is missing.
    int first = again ? PageAccess : wanted || !own ? PageWelcome : access_level ? PageStart : PageAccess;
    [window makeKeyAndOrderFront:nil];
    [NSApp activate];
    show_page(first);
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

static void complain(NSString *why) {
    warning.stringValue = why;
    warning.toolTip = why;
    NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey : why, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

/// Tells the person why Tilux did not start.
void tl_setup_note(const uint8_t *bytes, size_t len) {
    if (!window.visible) return;
    starting = NO;
    build();
    complain([[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] ?: @"");
}
