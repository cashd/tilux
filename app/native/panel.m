// The Liquid Glass panel under the menu bar item: one row per workspace in use, with the icons of
// its apps. A click on a row goes there.
//
// Needs the macOS 26 SDK to build. On macOS 15 the panel uses the older frosted material.

#include "tilux.h"

static const CGFloat Width = 260, RowHeight = 34, Inset = 8, Radius = 20;
/// Space from the edge of a row to what is in it, the same on both sides of every row.
static const CGFloat Padding = 12;
/// A text field keeps this much empty space on each side of its text.
static const CGFloat TextMargin = 2;
/// App icons keep about this much empty space around their artwork.
static const CGFloat IconMargin = 1;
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
/// is on screen on another display, and 0 is hidden.
static TlRow *workspace_row(NSString *line, NSRect frame) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
    if (parts.count != 3) return nil;
    int state = parts[1].intValue;
    TlRow *row = [[TlRow alloc] initWithFrame:frame];
    row.name = parts[0];
    row.kind = EvPicked;
    row.current = state == 2;
    row.accessibilityLabel = [NSString stringWithFormat:state == 2 ? @"Workspace %@, current" : @"Workspace %@", parts[0]];
    NSTextField *name = label(parts[0], 14, NSFontWeightSemibold, state ? NSColor.labelColor : NSColor.secondaryLabelColor);
    if (NSWidth(name.frame) > 90) [name setFrameSize:NSMakeSize(90, NSHeight(name.frame))];
    put(name, row, Padding - TextMargin);

    NSMutableArray<NSRunningApplication *> *apps = [NSMutableArray new];
    for (NSString *pid in [parts[2] componentsSeparatedByString:@" "]) {
        NSRunningApplication *app = pid.length ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue] : nil;
        if (app.icon) [apps addObject:app];
    }
    CGFloat x = NSWidth(frame) - Padding;
    if (apps.count > MostIcons) {
        NSString *rest = [NSString stringWithFormat:@"+%lu", (unsigned long)(apps.count - MostIcons)];
        NSTextField *more = label(rest, 11, NSFontWeightMedium, NSColor.secondaryLabelColor);
        x -= NSWidth(more.frame) - TextMargin;
        put(more, row, x);
        x -= 4 - TextMargin;
        [apps removeObjectsInRange:NSMakeRange(MostIcons, apps.count - MostIcons)];
    } else {
        x += IconMargin;
    }
    for (NSRunningApplication *app in apps.reverseObjectEnumerator) {
        NSImageView *icon = [NSImageView imageViewWithImage:app.icon];
        icon.frame = NSMakeRect(0, 0, 20, 20);
        icon.toolTip = app.localizedName;
        x -= 20;
        put(icon, row, x);
        x -= 3;
    }
    return row;
}

/// Lays the rows out from the bottom up and returns them in one view.
static NSView *build_rows(void) {
    NSArray<NSString *> *lines = rows_text.length ? [rows_text componentsSeparatedByString:@"\n"] : @[];
    CGFloat w = Width - 2 * Inset;
    NSView *body = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, Width, 100)];
    CGFloat y = Inset;
    TlRow *settings = action_row(@"Settings", @"gearshape", EvSettings), *quit = action_row(@"Quit", nil, EvQuit);
    settings.frameOrigin = NSMakePoint(Inset, y);
    quit.frameOrigin = NSMakePoint(Width - Inset - NSWidth(quit.frame), y);
    [body addSubview:settings];
    [body addSubview:quit];
    y += RowHeight + 6;
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(Inset + Padding, y, w - 2 * Padding, 1)];
    line.boxType = NSBoxSeparator;
    [body addSubview:line];
    y += 7;
    for (NSString *text in lines.reverseObjectEnumerator) {
        TlRow *row = workspace_row(text, NSMakeRect(Inset, y, w, RowHeight));
        if (!row) continue;
        [body addSubview:row];
        y += RowHeight + 2;
    }
    [body setFrameSize:NSMakeSize(Width, y - 2 + Inset)];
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
    CGFloat top = NSMaxY(panel.frame);
    [panel setFrame:NSMakeRect(NSMinX(panel.frame), top - NSHeight(view.frame), Width, NSHeight(view.frame)) display:NO];
    panel.contentView = view;
    [panel invalidateShadow];
}

void tl_panel_toggle(NSStatusBarButton *button) {
    if (panel.visible) {
        close_panel();
        return;
    }
    if (!panel) {
        panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, Width, 100)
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
    CGFloat x = MIN(MAX(NSMidX(item) - Width / 2, NSMinX(screen) + 8), NSMaxX(screen) - Width - 8);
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
