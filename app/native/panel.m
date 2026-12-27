// The Liquid Glass panel under the menu bar item: one row per workspace in use, with the icons of
// its apps. A click on a row goes there.
//
// Needs the macOS 26 SDK to build. On macOS 15 the panel uses the older frosted material.

#include "tilux.h"

/// The panel grows past `Narrowest` when a workspace needs the room.
static const CGFloat Narrowest = 180, RowHeight = 34, Inset = 8, Radius = 20;
/// Space from the edge of a row to what is in it, the same on both sides of every row.
static const CGFloat Padding = 12;
/// A text field keeps this much empty space on each side of its text.
static const CGFloat TextMargin = 2;
/// App icons keep about this much empty space around their artwork.
static const CGFloat IconMargin = 1;
static const CGFloat LongestName = 90, NameGap = 24, IconGap = 3;
static const NSUInteger MostIcons = 6;

static NSPanel *panel;
static NSString *rows_text = @"";
static id outside_monitor;

static void close_panel(void) {
    [panel orderOut:nil];
    if (outside_monitor) [NSEvent removeMonitor:outside_monitor];
    outside_monitor = nil;
}

/// A row that highlights under the pointer and sends one event when clicked.
@interface TlRow : NSView
@property(copy) NSString *name;
@property(assign) uint32_t kind;
@property(assign) BOOL current;
@property(assign, nonatomic) BOOL hovered;
@end

@implementation TlRow
- (void)setHovered:(BOOL)hovered {
    _hovered = hovered;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    if (!self.current && !self.hovered) return;
    NSColor *fill = self.current ? [NSColor.controlAccentColor colorWithAlphaComponent:0.35]
                                 : [NSColor.labelColor colorWithAlphaComponent:0.10];
    [fill setFill];
    CGFloat r = Radius - Inset;
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:r yRadius:r] fill];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event { (void)event; self.hovered = YES; }
- (void)mouseExited:(NSEvent *)event { (void)event; self.hovered = NO; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return YES; }
- (void)mouseUp:(NSEvent *)event {
    if (!NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) return;
    [self accessibilityPerformPress];
}
- (BOOL)accessibilityPerformPress {
    close_panel();
    if (self.kind == EvSettings) tl_settings_open();
    else tl_push_text(self.kind, self.name);
    return YES;
}
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
@end

static NSTextField *label(NSString *text, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:text];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [field sizeToFit];
    return field;
}

static void put(NSView *view, NSView *parent, CGFloat x) {
    view.frameOrigin = NSMakePoint(x, (NSHeight(parent.bounds) - NSHeight(view.frame)) / 2);
    [parent addSubview:view];
}

/// A button as wide as what is in it. `symbol` names one of Apple's SF Symbols, or is nil.
static TlRow *action_row(NSString *title, NSString *symbol, uint32_t kind) {
    TlRow *row = [[TlRow alloc] initWithFrame:NSMakeRect(0, 0, 0, RowHeight)];
    row.name = title;
    row.kind = kind;
    row.accessibilityLabel = title;
    CGFloat x = Padding;
    NSImage *image = symbol ? [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] : nil;
    if (image) {
        NSImageView *icon = [NSImageView imageViewWithImage:image];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
        icon.contentTintColor = NSColor.labelColor;
        [icon setFrameSize:icon.fittingSize];
        put(icon, row, x);
        x += NSWidth(icon.frame) + 6;
    }
    NSTextField *text = label(title, 13, NSFontWeightRegular, NSColor.labelColor);
    put(text, row, x - TextMargin);
    [row setFrameSize:NSMakeSize(NSMaxX(text.frame) - TextMargin + Padding, RowHeight)];
    return row;
}

/// One workspace, written by Blood as `name <tab> state <tab> pids`. State 2 is the focused one, 1
/// is on screen on another display, and 0 is hidden. The row is as narrow as it can be, and its icons
/// stay at the right edge when it is made wider.
static TlRow *workspace_row(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
    if (parts.count != 3) return nil;
    int state = parts[1].intValue;
    NSTextField *name = label(parts[0], 14, NSFontWeightSemibold, state ? NSColor.labelColor : NSColor.secondaryLabelColor);
    if (NSWidth(name.frame) > LongestName) [name setFrameSize:NSMakeSize(LongestName, NSHeight(name.frame))];

    NSMutableArray<NSView *> *icons = [NSMutableArray new];
    NSUInteger left_out = 0;
    for (NSString *pid in [parts[2] componentsSeparatedByString:@" "]) {
        NSRunningApplication *app = pid.length ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue] : nil;
        if (!app.icon) continue;
        if (icons.count == MostIcons) {
            left_out++;
            continue;
        }
        NSImageView *icon = [NSImageView imageViewWithImage:app.icon];
        icon.frame = NSMakeRect(0, 0, 20, 20);
        icon.toolTip = app.localizedName;
        [icons addObject:icon];
    }
    CGFloat edge = IconMargin;
    if (left_out) {
        [icons addObject:label([NSString stringWithFormat:@"+%lu", (unsigned long)left_out], 11, NSFontWeightMedium, NSColor.secondaryLabelColor)];
        edge = TextMargin;
    }

    CGFloat width = 2 * Padding + NSWidth(name.frame) - 2 * TextMargin + (icons.count ? NameGap - IconGap : 0);
    for (NSView *icon in icons) width += NSWidth(icon.frame) + IconGap;
    TlRow *row = [[TlRow alloc] initWithFrame:NSMakeRect(0, 0, width, RowHeight)];
    row.name = parts[0];
    row.kind = EvPicked;
    row.current = state == 2;
    row.accessibilityLabel = [NSString stringWithFormat:state == 2 ? @"Workspace %@, current" : @"Workspace %@", parts[0]];
    put(name, row, Padding - TextMargin);
    CGFloat x = width - Padding + edge;
    for (NSView *icon in icons.reverseObjectEnumerator) {
        x -= NSWidth(icon.frame);
        put(icon, row, x);
        icon.autoresizingMask = NSViewMinXMargin;
        x -= IconGap;
    }
    return row;
}

/// Lays the rows out from the bottom up and returns them in one view.
static NSView *build_rows(void) {
    TlRow *settings = action_row(@"Settings", @"gearshape", EvSettings), *quit = action_row(@"Quit", nil, EvQuit);
    CGFloat width = Narrowest;
    NSMutableArray<TlRow *> *rows = [NSMutableArray new];
    for (NSString *text in rows_text.length ? [rows_text componentsSeparatedByString:@"\n"] : @[]) {
        TlRow *row = workspace_row(text);
        if (!row) continue;
        [rows addObject:row];
        width = MAX(width, ceil(NSWidth(row.frame)) + 2 * Inset);
    }
    CGFloat w = width - 2 * Inset;
    NSView *body = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 100)];
    CGFloat y = Inset;
    settings.frameOrigin = NSMakePoint(Inset, y);
    quit.frameOrigin = NSMakePoint(width - Inset - NSWidth(quit.frame), y);
    [body addSubview:settings];
    [body addSubview:quit];
    y += RowHeight + 6;
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(Inset + Padding, y, w - 2 * Padding, 1)];
    line.boxType = NSBoxSeparator;
    [body addSubview:line];
    y += 7;
    for (TlRow *row in rows.reverseObjectEnumerator) {
        row.frame = NSMakeRect(Inset, y, w, RowHeight);
        [body addSubview:row];
        y += RowHeight + 2;
    }
    [body setFrameSize:NSMakeSize(width, y - 2 + Inset)];
    return body;
}

NSView *tl_on_glass(NSView *body, CGFloat radius) {
    if (@available(macOS 26.0, *)) {
        NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:body.frame];
        glass.cornerRadius = radius;
        glass.contentView = body;
        return glass;
    }
    NSVisualEffectView *frost = [[NSVisualEffectView alloc] initWithFrame:body.frame];
    frost.material = NSVisualEffectMaterialPopover;
    frost.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    frost.state = NSVisualEffectStateActive;
    frost.wantsLayer = YES;
    frost.layer.cornerRadius = radius;
    frost.layer.masksToBounds = YES;
    [frost addSubview:body];
    return frost;
}

static void refresh(void) {
    NSView *view = tl_on_glass(build_rows(), Radius);
    NSSize size = view.frame.size;
    CGFloat middle = NSMidX(panel.frame), top = NSMaxY(panel.frame);
    [panel setFrame:NSMakeRect(round(middle - size.width / 2), top - size.height, size.width, size.height) display:NO];
    panel.contentView = view;
    [panel invalidateShadow];
}

void tl_panel_toggle(NSStatusBarButton *button) {
    if (panel.visible) {
        close_panel();
        return;
    }
    if (!panel) {
        panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, Narrowest, 100)
                                           styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                             backing:NSBackingStoreBuffered defer:YES];
        panel.level = NSPopUpMenuWindowLevel;
        panel.opaque = NO;
        panel.backgroundColor = NSColor.clearColor;
        panel.hasShadow = YES;
        panel.releasedWhenClosed = NO;
        panel.animationBehavior = NSWindowAnimationBehaviorNone;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    }
    refresh();
    NSRect item = button.window.frame;
    NSRect screen = (button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    CGFloat x = MIN(MAX(NSMidX(item) - NSWidth(panel.frame) / 2, NSMinX(screen) + 8), NSMaxX(screen) - NSWidth(panel.frame) - 8);
    [panel setFrameOrigin:NSMakePoint(x, NSMinY(item) - NSHeight(panel.frame) - 6)];
    [panel orderFrontRegardless];
    // This sees clicks in other apps only. The panel's own rows and the menu bar item handle theirs.
    outside_monitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                                             handler:^(NSEvent *event) { (void)event; close_panel(); }];
}

/// Takes the current list of workspaces. An open panel follows along.
void tl_workspaces(const uint8_t *text, size_t len) {
    NSString *next = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding] ?: @"";
    if ([next isEqualToString:rows_text]) return;
    rows_text = next;
    if (panel.visible) refresh();
}
