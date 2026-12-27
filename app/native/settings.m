// The settings window. Its layout follows Hex (https://github.com/anomalyco/hex): a sidebar, one raised
// panel, and cards of rows with flat keycaps. The window itself is Liquid Glass.
//
// It draws what `core/settings.blood` describes and sends every change back as one line of text, so it
// never reads or writes the config file.

#include "tilux.h"
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

enum { ModCmd = 1, ModAlt = 2, ModCtrl = 4, ModShift = 8 };
enum { PageShortcuts, PageLayout, PageApps, PageGeneral, PageCount };
enum { KeyEscape = 53, KeyDelete = 51 };

static const CGFloat Width = 880, Sidebar = 216, Edge = 20, Header = 56, Frame = 8;
static const CGFloat PanelWidth = Width - Sidebar - Frame, CardWidth = PanelWidth - 2 * Edge;
static const CGFloat RowHeight = 44, TallRow = 60, CapHeight = 20;

// ---- The model, one object per line that Blood sent

@interface TlBinding : NSObject
@property(copy) NSString *mode, *group, *title, *column, *line, *key, *cap, *command;
@property(assign) uint32_t code, mods;
@property(assign) BOOL taken;
@end
@implementation TlBinding
- (BOOL)bound { return self.key.length > 0; }
@end

@interface TlModel : NSObject
@property(copy) NSString *path;
@property(assign) BOOL own, undo;
@property(strong) NSMutableArray<NSString *> *modes, *workspaces, *exec, *warnings;
@property(strong) NSMutableArray<TlBinding *> *bindings;
/// Name in the file, title, then the six sizes.
@property(strong) NSMutableArray<NSMutableArray<NSString *> *> *gaps;
@property(strong) NSMutableArray<NSArray<NSString *> *> *rules;
@property(strong) NSMutableDictionary<NSString *, NSString *> *values;
@end
@implementation TlModel
@end

static TlModel *parse_model(NSString *text) {
    TlModel *m = [TlModel new];
    m.modes = [NSMutableArray new];
    m.workspaces = [NSMutableArray new];
    m.exec = [NSMutableArray new];
    m.warnings = [NSMutableArray new];
    m.bindings = [NSMutableArray new];
    m.gaps = [NSMutableArray new];
    m.rules = [NSMutableArray new];
    m.values = [NSMutableDictionary new];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
        NSString *kind = f[0];
        if ([kind isEqual:@"file"] && f.count == 4) {
            m.path = f[1];
            m.own = f[2].intValue;
            m.undo = f[3].intValue;
        } else if ([kind isEqual:@"mode"] && f.count == 2) {
            [m.modes addObject:f[1]];
        } else if ([kind isEqual:@"key"] && f.count == 12) {
            TlBinding *b = [TlBinding new];
            b.mode = f[1]; b.group = f[2]; b.title = f[3]; b.column = f[4]; b.line = f[5]; b.key = f[6];
            b.code = (uint32_t)f[7].intValue; b.mods = (uint32_t)f[8].intValue;
            b.cap = f[9]; b.command = f[10]; b.taken = f[11].intValue;
            [m.bindings addObject:b];
        } else if ([kind isEqual:@"gap"] && f.count == 9) {
            [m.gaps addObject:[[f subarrayWithRange:NSMakeRange(1, 8)] mutableCopy]];
        } else if ([kind isEqual:@"rule"] && f.count == 8) {
            [m.rules addObject:f];
        } else if ([kind isEqual:@"workspaces"]) {
            [m.workspaces addObjectsFromArray:[f subarrayWithRange:NSMakeRange(1, f.count - 1)]];
        } else if ([kind isEqual:@"set"] && f.count == 3) {
            m.values[f[1]] = f[2];
        } else if ([kind isEqual:@"exec"] && f.count == 2) {
            [m.exec addObject:f[1]];
        } else if ([kind isEqual:@"warning"] && f.count == 2) {
            [m.warnings addObject:f[1]];
        }
    }
    return m;
}

// ---- State

@class TlKeys;
static NSWindow *window;
static TlModel *model;
static NSView *sidebar, *panel, *toast;
static NSScrollView *scroll;
static NSSearchField *search;
static int page = PageShortcuts;
static NSString *mode = @"main", *query = @"", *display;
static BOOL each_side, stale;
/// Shown under the header once the page has scrolled below it.
static NSBox *edge;
static TlKeys *recorder;

static void build(void);
static void go_to(int index);
static void build_page(BOOL keep_place);

static void send_change(NSArray<NSString *> *fields) { tl_push_text(EvSettings, [fields componentsJoinedByString:@"\t"]); }

// ---- Colours and text. The numbers are Hex's own theme, light then dark.

static NSColor *rgba(uint32_t v) {
    return [NSColor colorWithSRGBRed:(v >> 24) / 255.0 green:(v >> 16 & 255) / 255.0 blue:(v >> 8 & 255) / 255.0 alpha:(v & 255) / 255.0];
}

static NSColor *tone(uint32_t light, uint32_t dark) {
    return [NSColor colorWithName:nil dynamicProvider:^(NSAppearance *look) {
        BOOL is_dark = [look bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] == NSAppearanceNameDarkAqua;
        return rgba(is_dark ? dark : light);
    }];
}

#define TextBase tone(0x161616ff, 0xfafafaff)
#define TextMuted tone(0x5c5c5cff, 0xaeaeaeff)
#define TextFaint tone(0x808080ff, 0x808080ff)
#define PanelFill tone(0xffffffff, 0x161616ff)
#define CardFill tone(0xfafafaff, 0x242424ff)
#define CapFill tone(0xeeeeeeff, 0x3a3a3aff)
#define CapHover tone(0xdbdbdbff, 0x5c5c5cff)
#define Hairline tone(0x00000014, 0xffffff14)
#define Selected tone(0x00000014, 0xffffff1a)
#define Hover tone(0x0000000a, 0xffffff0f)
#define Accent tone(0x3b5cf6ff, 0xa2bcffff)
#define Danger tone(0xb82d35ff, 0xf17471ff)

static NSDictionary *style(CGFloat size, NSFontWeight weight, NSColor *color) {
    return @{NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName : color};
}

static NSTextField *text(NSString *string, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:string];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [field sizeToFit];
    return field;
}

static void fill_round(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

static void ring_round(NSRect r, CGFloat radius, NSColor *color, CGFloat width) {
    [color setStroke];
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, width / 2, width / 2) xRadius:radius yRadius:radius];
    path.lineWidth = width;
    [path stroke];
}

// ---- Small views

/// Counts down from its top, like the lists it holds.
@interface TlFlat : NSView
@end
@implementation TlFlat
- (BOOL)isFlipped { return YES; }
@end

/// Rounded surface with a hairline ring, and hairlines between its rows.
@interface TlSurface : TlFlat
@property(strong) NSColor *fill;
@property(assign) CGFloat radius;
@property(strong) NSArray<NSNumber *> *lines;
@end
@implementation TlSurface
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    fill_round(self.bounds, self.radius, self.fill);
    ring_round(self.bounds, self.radius, Hairline, 1);
    [Hairline setFill];
    for (NSNumber *y in self.lines) NSRectFillUsingOperation(NSMakeRect(Edge, y.doubleValue, NSWidth(self.bounds) - 2 * Edge, 1), NSCompositingOperationSourceOver);
}
@end

/// Runs a block when a control is used, and lives as long as the control.
@interface TlAction : NSObject
@property(copy) void (^run)(id sender);
@end
@implementation TlAction
- (void)fire:(id)sender { self.run(sender); }
@end

static id on(id control, void (^run)(id sender)) {
    TlAction *action = [TlAction new];
    action.run = run;
    [control setTarget:action];
    [control setAction:@selector(fire:)];
    objc_setAssociatedObject(control, "action", action, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return control;
}

/// A view that knows when the pointer is over it.
@interface TlHover : TlFlat
@property(assign, nonatomic) BOOL hovered;
@end
@implementation TlHover
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveInKeyWindow owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event { (void)event; self.hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { (void)event; self.hovered = NO; self.needsDisplay = YES; }
- (void)mouseMoved:(NSEvent *)event { (void)event; self.needsDisplay = YES; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
@end

/// One page in the sidebar.
@interface TlTab : TlHover
@property(assign) int index;
@property(copy) NSString *title, *symbol;
@end
@implementation TlTab
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    BOOL current = self.index == page;
    if (current || self.hovered) fill_round(self.bounds, 8, current ? Selected : Hover);
    NSColor *color = current ? TextBase : TextMuted;
    NSImageSymbolConfiguration *look = [[NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightRegular]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:color]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:self.symbol accessibilityDescription:nil] imageWithSymbolConfiguration:look];
    NSSize s = image.size;
    [image drawInRect:NSMakeRect(18 - s.width / 2, 16 - s.height / 2, s.width, s.height) fromRect:NSZeroRect
            operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [self.title drawAtPoint:NSMakePoint(34, 8) withAttributes:style(13, current ? NSFontWeightMedium : NSFontWeightRegular, color)];
}
- (void)mouseDown:(NSEvent *)event { (void)event; [self accessibilityPerformPress]; }
- (NSString *)accessibilityLabel { return self.title; }
- (id)accessibilityValue { return @(self.index == page); }
- (BOOL)accessibilityPerformPress {
    go_to(self.index);
    return YES;
}
@end

// ---- Message at the bottom of the window

static void hide_toast(void) {
    [toast removeFromSuperview];
    toast = nil;
}

/// Shows a message on glass. With a button it stays until it is answered or something else happens.
static void show_toast(NSString *message, NSString *button, dispatch_block_t run) {
    hide_toast();
    if (!window) return;
    NSTextField *label = text(message, 13, NSFontWeightMedium, TextBase);
    CGFloat most = CardWidth - (button ? 220 : 48);
    if (NSWidth(label.frame) > most) {
        label.maximumNumberOfLines = 3;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.frameSize = [label sizeThatFits:NSMakeSize(most, 80)];
    }
    CGFloat height = NSHeight(label.frame) + 24, x = 20;
    NSView *body = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, height)];
    label.frameOrigin = NSMakePoint(x, 12);
    [body addSubview:label];
    x += NSWidth(label.frame);
    for (NSString *name in button ? @[@"Cancel", button] : @[]) {
        NSButton *b = [NSButton buttonWithTitle:name target:nil action:nil];
        BOOL yes = name == button;
        on(b, ^(id sender) { (void)sender; hide_toast(); if (yes) run(); });
        if (yes) b.keyEquivalent = @"\r";
        [b sizeToFit];
        x += yes ? 6 : 16;
        b.frameOrigin = NSMakePoint(x, (height - NSHeight(b.frame)) / 2);
        x += NSWidth(b.frame);
        [body addSubview:b];
    }
    [body setFrameSize:NSMakeSize(x + (button ? 10 : 20), height)];
    toast = tl_on_glass(body, MIN(height / 2, 22));
    toast.frameOrigin = NSMakePoint(round(Sidebar + (PanelWidth - NSWidth(toast.frame)) / 2), 28);
    toast.autoresizingMask = NSViewMaxYMargin;
    [window.contentView addSubview:toast];
    NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey : message, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
    if (button) return;
    NSView *shown = toast;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (toast == shown) hide_toast(); });
}

// ---- Keycaps, which are also the shortcut recorder

static NSArray<NSString *> *caps_of(uint32_t mods, NSString *cap) {
    NSMutableArray *out = [NSMutableArray new];
    if (mods & ModCtrl) [out addObject:@"⌃"];
    if (mods & ModAlt) [out addObject:@"⌥"];
    if (mods & ModShift) [out addObject:@"⇧"];
    if (mods & ModCmd) [out addObject:@"⌘"];
    if (cap.length) [out addObject:cap];
    return out;
}

static uint32_t mods_of(NSEventModifierFlags flags) {
    return (flags & NSEventModifierFlagCommand ? ModCmd : 0) | (flags & NSEventModifierFlagOption ? ModAlt : 0) |
           (flags & NSEventModifierFlagControl ? ModCtrl : 0) | (flags & NSEventModifierFlagShift ? ModShift : 0);
}

@interface TlKeys : TlHover
@property(strong) TlBinding *binding;
/// Reads the command when there is no binding yet, for the row that takes any command.
@property(copy) NSString *(^typed)(void);
@property(assign) uint32_t held;
@end

static id key_monitor;

static void stop_recording(void) {
    if (!recorder) return;
    TlKeys *was = recorder;
    recorder = nil;
    [NSEvent removeMonitor:key_monitor];
    key_monitor = nil;
    was.needsDisplay = YES;
    send_change(@[@"recorded"]);
    if (stale) build_page(YES);
}

static void finish_recording(uint32_t code, uint32_t mods, NSString *typed_cap) {
    TlKeys *view = recorder;
    TlBinding *b = view.binding;
    NSString *command = view.typed ? view.typed() : b.command;
    stop_recording();
    NSString *c = [NSString stringWithFormat:@"%u", code], *m = [NSString stringWithFormat:@"%u", mods];
    NSArray *change = b.bound ? @[@"rebind", b.mode, b.key, c, m] : @[@"bind", b.mode, command, c, m];
    for (TlBinding *other in model.bindings) {
        if (!other.bound || other.code != code || other.mods != mods || ![other.mode isEqual:b.mode]) continue;
        if (b.bound && [other.key isEqual:b.key]) return;
        NSString *keys = [caps_of(mods, other.cap.length ? other.cap : typed_cap) componentsJoinedByString:@""];
        show_toast([NSString stringWithFormat:@"%@ is already “%@”.", keys, other.title], @"Replace", ^{ send_change(change); });
        return;
    }
    send_change(change);
}

static void start_recording(TlKeys *view) {
    if (recorder == view) return;
    stop_recording();
    hide_toast();
    if (view.typed && !view.typed().length) {
        show_toast(@"Type a command first, for example “workspace 1”.", nil, nil);
        return;
    }
    recorder = view;
    view.held = 0;
    view.needsDisplay = YES;
    [window makeFirstResponder:nil];
    // Tilux's own keys would act instead of being recorded. “recorded” registers them again.
    tl_unbind_all();
    send_change(@[@"record"]);
    key_monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskFlagsChanged | NSEventMaskLeftMouseDown
                                                        handler:^NSEvent *(NSEvent *event) {
        if (event.window != window) return event;
        if (event.type == NSEventTypeLeftMouseDown) {
            // Let the click act first: a second click on the same keys must not start over.
            BOOL same = NSPointInRect([recorder convertPoint:event.locationInWindow fromView:nil], recorder.bounds);
            stop_recording();
            return same ? nil : event;
        }
        uint32_t mods = mods_of(event.modifierFlags);
        recorder.held = mods;
        recorder.needsDisplay = YES;
        if (event.type == NSEventTypeFlagsChanged || event.isARepeat) return nil;
        BOOL main = [recorder.binding.mode isEqual:@"main"];
        if (main && !mods && event.keyCode == KeyEscape) {
            stop_recording();
        } else if (main && !mods && event.keyCode == KeyDelete) {
            TlBinding *b = recorder.binding;
            stop_recording();
            if (b.bound) send_change(@[@"unbind", b.mode, b.key]);
        } else {
            finish_recording(event.keyCode, mods, event.charactersIgnoringModifiers.uppercaseString ?: @"");
        }
        return nil;
    }];
}

@implementation TlKeys
- (NSArray<NSString *> *)caps {
    if (recorder == self) return caps_of(self.held, @"");
    return self.binding.bound ? caps_of(self.binding.mods, self.binding.cap) : @[@"+"];
}
static CGFloat cap_width(NSString *cap) {
    return MAX(CapHeight, ceil([cap sizeWithAttributes:style(11, NSFontWeightMedium, NSColor.blackColor)].width) + 11);
}
- (NSRect)removeRect {
    CGFloat x = NSWidth(self.bounds);
    for (NSString *cap in self.caps) x -= cap_width(cap) + 3;
    return NSMakeRect(x - 19, NSMidY(self.bounds) - 9, 18, 18);
}
/// Only the keys and their remove mark react, not the empty space before them.
- (BOOL)overKeys {
    return [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil].x >= NSMinX(self.removeRect);
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return hit && [self convertPoint:point fromView:self.superview].x < NSMinX(self.removeRect) ? nil : hit;
}
- (BOOL)overRemove {
    NSPoint p = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    return self.hovered && self.binding.bound && recorder != self && NSPointInRect(p, self.removeRect);
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat right = NSWidth(self.bounds), y = NSMidY(self.bounds) - CapHeight / 2;
    BOOL recording = recorder == self;
    if (recording) {
        NSString *hint = self.held ? @"…" : @"Press keys";
        NSDictionary *look = style(12, NSFontWeightMedium, Accent);
        CGFloat inner = ceil([hint sizeWithAttributes:look].width);
        for (NSString *cap in self.caps) inner += cap_width(cap) + 3;
        NSRect box = NSMakeRect(right - inner - 16, NSMidY(self.bounds) - 13, inner + 16, 26);
        fill_round(box, 7, [Accent colorWithAlphaComponent:0.12]);
        ring_round(box, 7, Accent, 1.5);
        right -= 8;
        CGFloat w = ceil([hint sizeWithAttributes:look].width);
        [hint drawAtPoint:NSMakePoint(right - w, NSMidY(self.bounds) - 7.5) withAttributes:look];
        right -= w + 3;
    }
    NSColor *ink = self.binding.taken && !recording ? Danger : self.binding.bound || recording ? TextMuted : TextFaint;
    BOOL lit = self.hovered && self.overKeys && !self.overRemove;
    for (NSString *cap in self.caps.reverseObjectEnumerator) {
        CGFloat w = cap_width(cap);
        NSRect r = NSMakeRect(right - w, y, w, CapHeight);
        if (self.binding.bound || recording) fill_round(r, 5, lit && !recording ? CapHover : CapFill);
        else if (lit) fill_round(r, 5, CapFill);
        else ring_round(r, 5, Hairline, 1);
        NSDictionary *look = style(11, NSFontWeightMedium, lit ? TextBase : ink);
        NSSize s = [cap sizeWithAttributes:look];
        [cap drawAtPoint:NSMakePoint(NSMidX(r) - s.width / 2, NSMidY(r) - s.height / 2) withAttributes:look];
        right -= w + 3;
    }
    if (self.hovered && self.binding.bound && !recording) {
        NSRect r = self.removeRect;
        if (self.overRemove) fill_round(r, 9, CapFill);
        NSBezierPath *x = [NSBezierPath bezierPath];
        NSRect mark = NSInsetRect(r, 6, 6);
        [x moveToPoint:mark.origin];
        [x lineToPoint:NSMakePoint(NSMaxX(mark), NSMaxY(mark))];
        [x moveToPoint:NSMakePoint(NSMaxX(mark), NSMinY(mark))];
        [x lineToPoint:NSMakePoint(NSMinX(mark), NSMaxY(mark))];
        x.lineWidth = 1.2;
        [(self.overRemove ? TextBase : TextFaint) setStroke];
        [x stroke];
    }
}
- (void)mouseDown:(NSEvent *)event {
    (void)event;
    if (self.overRemove) send_change(@[@"unbind", self.binding.mode, self.binding.key]);
    else start_recording(self);
}
- (NSString *)accessibilityLabel {
    if (!self.binding.bound) return [NSString stringWithFormat:@"%@, no shortcut", self.binding.title];
    return [NSString stringWithFormat:@"%@, %@", self.binding.title, [self.caps componentsJoinedByString:@" "]];
}
- (BOOL)accessibilityPerformPress { start_recording(self); return YES; }
- (NSArray *)accessibilityCustomActions {
    if (!self.binding.bound) return nil;
    TlBinding *b = self.binding;
    return @[[[NSAccessibilityCustomAction alloc] initWithName:@"Remove shortcut" handler:^BOOL {
        send_change(@[@"unbind", b.mode, b.key]);
        return YES;
    }]];
}
@end

static TlKeys *keys_view(TlBinding *b, NSRect frame) {
    TlKeys *view = [[TlKeys alloc] initWithFrame:frame];
    view.binding = b;
    view.toolTip = !b.bound ? @"Add a shortcut" : b.taken ? @"Another app already uses these keys, so they don't reach Tilux" : @"Change the shortcut";
    return view;
}

// ---- Look of the border

static BOOL border_is(NSString *style) { return [model.values[@"border.style"] isEqual:style]; }

static NSColor *border_color(void) {
    NSString *name = model.values[@"border.color"];
    unsigned long long v = 0;
    if (![name hasPrefix:@"#"] || ![[NSScanner scannerWithString:[name substringFromIndex:1]] scanHexLongLong:&v]) return NSColor.controlAccentColor;
    return rgba(name.length == 7 ? (uint32_t)v << 8 | 255 : (uint32_t)v);
}

// ---- Picture of the gaps

@interface TlPicture : TlFlat
@property(strong) NSArray<NSString *> *gap;
@end
@implementation TlPicture
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *s in NSScreen.screens) if ([s.localizedName isEqual:self.gap[1]]) screen = s;
    NSSize real = screen.frame.size;
    CGFloat scale = MIN((NSWidth(self.bounds) - 2 * Edge) / real.width, (NSHeight(self.bounds) - 2 * Edge) / real.height);
    NSRect glass = NSMakeRect(0, 0, real.width * scale, real.height * scale);
    glass.origin = NSMakePoint(NSMidX(self.bounds) - glass.size.width / 2, NSMidY(self.bounds) - glass.size.height / 2);
    fill_round(glass, 6, tone(0xdbdbdbff, 0x080808ff));
    ring_round(glass, 6, Hairline, 1);
    CGFloat g[6];
    for (int i = 0; i < 6; i++) g[i] = self.gap[(NSUInteger)i + 2].doubleValue * scale;
    CGFloat bar = 24 * scale;
    NSRect area = NSMakeRect(NSMinX(glass) + g[2], NSMinY(glass) + bar + g[3], NSWidth(glass) - g[2] - g[4], NSHeight(glass) - bar - g[3] - g[5]);
    CGFloat w = (NSWidth(area) - g[0]) / 2, h = (NSHeight(area) - g[1]) / 2;
    if (w < 4 || h < 4) return;
    NSRect tiles[3] = {NSMakeRect(NSMinX(area), NSMinY(area), w, NSHeight(area)), NSMakeRect(NSMinX(area) + w + g[0], NSMinY(area), w, h),
                       NSMakeRect(NSMinX(area) + w + g[0], NSMinY(area) + h + g[1], w, h)};
    for (int i = 0; i < 3; i++) {
        fill_round(tiles[i], 3, tone(0xffffffff, 0x3a3a3aff));
        BOOL bordered = i == 0 && model.values[@"border.enabled"].intValue;
        // To scale it would be too thin to see.
        CGFloat width = bordered ? MAX(1.5, model.values[@"border.width"].doubleValue * scale) : 1;
        ring_round(NSInsetRect(tiles[i], bordered ? -width : 0, bordered ? -width : 0), 3 + (bordered ? width : 0),
                   bordered ? border_is(@"glass") ? tone(0x00000040, 0xffffff80) : border_color() : Hairline, width);
    }
}
@end

// ---- Building pages

static TlFlat *doc;
static CGFloat at;

static void place(NSView *view, NSView *parent, CGFloat x) {
    view.frameOrigin = NSMakePoint(x, round((NSHeight(parent.bounds) - NSHeight(view.frame)) / 2));
    [parent addSubview:view];
}

static void place_right(NSView *view, NSView *parent) {
    if ([view isKindOfClass:NSSwitch.class]) {
        // A small switch reports the regular size until its first layout.
        [view layoutSubtreeIfNeeded];
        [(NSSwitch *)view sizeToFit];
    }
    place(view, parent, CardWidth - Edge - NSWidth(view.frame));
}

/// A title above a card, with an optional view at the other end.
static void heading(NSString *title, NSView *end) {
    if (at > 4) at += 28;
    TlFlat *line = [[TlFlat alloc] initWithFrame:NSMakeRect(Edge, at, CardWidth, 24)];
    if (title.length) place(text(title, 13, NSFontWeightSemibold, TextBase), line, 0);
    if (end) place(end, line, title.length ? CardWidth - NSWidth(end.frame) : 0);
    [doc addSubview:line];
    at += 24 + 8;
}

static void card(NSArray<NSView *> *rows) {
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
    surface.frame = NSMakeRect(Edge, at, CardWidth, y);
    [doc addSubview:surface];
    at += y;
}

static void note(NSString *string) {
    NSTextField *field = text(string, 12, NSFontWeightRegular, TextMuted);
    field.maximumNumberOfLines = 0;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.frameSize = [field sizeThatFits:NSMakeSize(CardWidth, 400)];
    field.frameOrigin = NSMakePoint(Edge, at + 8);
    [doc addSubview:field];
    at += NSHeight(field.frame) + 8;
}

/// A setting: title, one line below it, and a control at the end.
static NSView *row(NSString *title, NSString *detail, NSView *control) {
    TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, detail.length ? TallRow : RowHeight)];
    CGFloat room = CardWidth - 2 * Edge - (control ? NSWidth(control.frame) + 16 : 0);
    NSTextField *name = text(title, 13, NSFontWeightMedium, TextBase);
    if (NSWidth(name.frame) > room) [name setFrameSize:NSMakeSize(room, NSHeight(name.frame))];
    place(name, view, Edge);
    if (detail.length) {
        name.frameOrigin = NSMakePoint(Edge, 12);
        NSTextField *more = text(detail, 12, NSFontWeightRegular, TextMuted);
        if (NSWidth(more.frame) > room) [more setFrameSize:NSMakeSize(room, NSHeight(more.frame))];
        more.toolTip = detail;
        more.frameOrigin = NSMakePoint(Edge, 31);
        [view addSubview:more];
    }
    if (control) {
        control.accessibilityLabel = title;
        place_right(control, view);
    }
    return view;
}

static NSButton *button(NSString *title, dispatch_block_t run) {
    NSButton *b = [NSButton buttonWithTitle:title target:nil action:nil];
    [b sizeToFit];
    return on(b, ^(id sender) { (void)sender; run(); });
}

static NSSwitch *toggle(NSString *name) {
    NSSwitch *s = [NSSwitch new];
    s.controlSize = NSControlSizeSmall;
    s.state = model.values[name].intValue ? NSControlStateValueOn : NSControlStateValueOff;
    [s sizeToFit];
    return on(s, ^(NSSwitch *sender) { send_change(@[@"set", name, sender.state == NSControlStateValueOn ? @"1" : @"0"]); });
}

static NSSegmentedControl *choice(NSArray<NSString *> *titles, NSInteger selected, void (^run)(NSInteger index)) {
    NSSegmentedControl *c = [NSSegmentedControl segmentedControlWithLabels:titles trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:nil];
    c.selectedSegment = selected;
    [c sizeToFit];
    return on(c, ^(NSSegmentedControl *sender) { run(sender.selectedSegment); });
}

static NSSegmentedControl *setting_choice(NSString *name, NSArray<NSString *> *titles, NSArray<NSString *> *values) {
    NSUInteger i = [values indexOfObject:model.values[name] ?: @""];
    return choice(titles, i == NSNotFound ? -1 : (NSInteger)i, ^(NSInteger index) { send_change(@[@"set", name, values[(NSUInteger)index]]); });
}

/// A slider with its value. `live` runs while it moves, `done` once it is let go.
static NSView *slider(double value, double least, double most, void (^live)(NSString *), void (^done)(NSString *)) {
    TlFlat *box = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, 250, 28)];
    NSTextField *number = text(@"0000", 13, NSFontWeightRegular, TextMuted);
    number.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular];
    number.alignment = NSTextAlignmentRight;
    number.stringValue = [NSString stringWithFormat:@"%.0f", value];
    place(number, box, 250 - NSWidth(number.frame));
    NSSlider *s = [NSSlider sliderWithValue:value minValue:least maxValue:MAX(most, value) target:nil action:nil];
    s.controlSize = NSControlSizeSmall;
    s.continuous = YES;
    [s setFrameSize:NSMakeSize(200, 24)];
    on(s, ^(NSSlider *sender) {
        NSString *now = [NSString stringWithFormat:@"%.0f", sender.doubleValue];
        number.stringValue = now;
        if (live) live(now);
        NSEventType type = NSApp.currentEvent.type;
        if (type != NSEventTypeLeftMouseDown && type != NSEventTypeLeftMouseDragged) done(now);
    });
    place(s, box, 0);
    return box;
}

static void send_color(NSColor *color) {
    NSColor *c = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!c) return;
    send_change(@[@"set", @"border.color", [NSString stringWithFormat:@"#%02lx%02lx%02lx", lround(c.redComponent * 255),
                                            lround(c.greenComponent * 255), lround(c.blueComponent * 255)]]);
}

/// Opens the system's colour panel. The panel outlives the page, so it does not belong to a view.
static void choose_color(void) {
    static TlAction *picked;
    NSColorPanel *colors = NSColorPanel.sharedColorPanel;
    if (!picked) {
        picked = [TlAction new];
        picked.run = ^(NSColorPanel *sender) {
            send_color(sender.color);
        };
    }
    colors.target = nil;
    colors.showsAlpha = NO;
    // One change for each pick, not one for every point the pointer passes.
    colors.continuous = NO;
    colors.color = border_color();
    colors.target = picked;
    colors.action = @selector(fire:);
    [colors orderFront:nil];
}

static NSView *color_control(void) {
    NSString *name = model.values[@"border.color"];
    BOOL own = [name hasPrefix:@"#"];
    NSSegmentedControl *kind = choice(@[@"Accent", @"Custom"], own ? 1 : 0, ^(NSInteger index) {
        if (index == 0) {
            [NSColorPanel.sharedColorPanel orderOut:nil];
            send_change(@[@"set", @"border.color", @"accent"]);
        } else {
            choose_color();
            send_color(border_color());
        }
    });
    if (!own) return kind;
    NSImage *dot = [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) {
        fill_round(r, 8, border_color());
        ring_round(r, 8, Hairline, 1);
        return YES;
    }];
    NSButton *swatch = [NSButton buttonWithImage:dot target:nil action:nil];
    swatch.bordered = NO;
    swatch.toolTip = @"Change the color";
    swatch.accessibilityLabel = @"Border color";
    [swatch setFrameSize:NSMakeSize(24, 24)];
    on(swatch, ^(id sender) { (void)sender; choose_color(); });
    TlFlat *pair = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, 32 + NSWidth(kind.frame), 28)];
    place(swatch, pair, 0);
    place(kind, pair, 32);
    return pair;
}

static BOOL matches(TlBinding *b) {
    if (!query.length) return YES;
    NSString *keys = [caps_of(b.mods, b.cap) componentsJoinedByString:@""];
    NSString *all = [NSString stringWithFormat:@"%@ %@ %@ %@", b.title, b.bound ? keys : @"", b.key, b.command];
    for (NSString *word in [query componentsSeparatedByString:@" "])
        if (word.length && ![all localizedCaseInsensitiveContainsString:word]) return NO;
    return YES;
}

static NSView *binding_row(TlBinding *b) {
    TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, RowHeight)];
    NSTextField *name = text(b.title, 13, NSFontWeightMedium, b.bound ? TextBase : TextMuted);
    if (NSWidth(name.frame) > 320) [name setFrameSize:NSMakeSize(320, NSHeight(name.frame))];
    name.toolTip = b.command;
    place(name, view, Edge);
    place_right(keys_view(b, NSMakeRect(0, 0, 220, 30)), view);
    if (b.taken) {
        NSTextField *used = text(@"Used by another app", 12, NSFontWeightRegular, Danger);
        place(used, view, CardWidth - Edge - 130 - NSWidth(used.frame));
    }
    return view;
}

/// A table for commands that come in families, such as focus, move and join for every direction.
static NSArray<NSView *> *table(NSArray<TlBinding *> *cells, NSMutableArray<TlBinding *> *rest) {
    NSMutableArray<NSString *> *columns = [NSMutableArray new], *lines = [NSMutableArray new];
    for (TlBinding *b in cells) {
        if (![columns containsObject:b.column]) [columns addObject:b.column];
        if (![lines containsObject:b.line]) [lines addObject:b.line];
    }
    BOOL named = [cells.firstObject.group isEqual:@"Workspaces"];
    CGFloat w = columns.count > 2 ? 150 : 190;
    NSMutableArray<NSView *> *rows = [NSMutableArray new];
    TlFlat *top = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, 34)];
    for (NSUInteger c = 0; c < columns.count; c++) {
        NSTextField *title = text(columns[c], 12, NSFontWeightRegular, TextMuted);
        place(title, top, CardWidth - Edge - w * (columns.count - 1 - c) - NSWidth(title.frame) + 2);
    }
    [rows addObject:top];
    NSMutableSet *used = [NSMutableSet new];
    for (NSString *line in lines) {
        TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, 38)];
        place(text(named ? [@"Workspace " stringByAppendingString:line] : line, 13, NSFontWeightMedium, TextBase), view, Edge);
        for (NSUInteger c = 0; c < columns.count; c++) {
            TlBinding *found = nil;
            for (TlBinding *b in cells) if (!found && [b.line isEqual:line] && [b.column isEqual:columns[c]]) found = b;
            if (!found) continue;
            [used addObject:found];
            place(keys_view(found, NSMakeRect(0, 0, w - 8, 30)), view, CardWidth - Edge - w * (columns.count - 1 - c) - (w - 8));
        }
        [rows addObject:view];
    }
    // A second key for the same command has no place in the table.
    for (TlBinding *b in cells) if (![used containsObject:b]) [rest addObject:b];
    return rows;
}

static NSView *custom_row(void) {
    TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, RowHeight + 4)];
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.placeholderString = @"Any AeroSpace command, such as  layout floating";
    field.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    field.bezelStyle = NSTextFieldRoundedBezel;
    [field sizeToFit];
    [field setFrameSize:NSMakeSize(380, NSHeight(field.frame))];
    place(field, view, Edge - 2);
    TlBinding *b = [TlBinding new];
    b.mode = mode;
    b.title = @"Custom command";
    b.key = b.command = @"";
    TlKeys *keys = keys_view(b, NSMakeRect(0, 0, 160, 30));
    keys.typed = ^{ return [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; };
    place_right(keys, view);
    return view;
}

static NSString *mode_title(NSString *name) {
    return name.length ? [[name substringToIndex:1].uppercaseString stringByAppendingString:[name substringFromIndex:1]] : name;
}

static void page_shortcuts(void) {
    if (![model.modes containsObject:mode]) mode = @"main";
    if (model.modes.count > 1) {
        NSMutableArray *titles = [NSMutableArray new];
        for (NSString *name in model.modes) [titles addObject:mode_title(name)];
        NSArray *modes = model.modes;
        heading(@"", choice(titles, (NSInteger)[modes indexOfObject:mode], ^(NSInteger index) {
            mode = modes[(NSUInteger)index];
            build_page(NO);
        }));
        if ([mode isEqual:@"main"]) {
            at -= 12;
        } else {
            for (TlBinding *b in model.bindings) {
                NSString *enter = [@"mode " stringByAppendingString:mode];
                if (!b.bound || ![b.mode isEqual:@"main"] || ![[b.command componentsSeparatedByString:@"; "] containsObject:enter]) continue;
                note([NSString stringWithFormat:@"These keys work after %@ in the main mode.", [caps_of(b.mods, b.cap) componentsJoinedByString:@" "]]);
                break;
            }
        }
    }
    NSMutableArray<NSString *> *groups = [NSMutableArray new];
    for (TlBinding *b in model.bindings)
        if ([b.mode isEqual:mode] && matches(b) && ![groups containsObject:b.group]) [groups addObject:b.group];
    for (NSString *group in groups) {
        NSMutableArray<TlBinding *> *cells = [NSMutableArray new], *rest = [NSMutableArray new];
        for (TlBinding *b in model.bindings) {
            if (![b.mode isEqual:mode] || ![b.group isEqual:group] || !matches(b)) continue;
            [b.column.length && !query.length ? cells : rest addObject:b];
        }
        NSMutableArray<NSView *> *rows = [NSMutableArray new];
        if (cells.count) [rows addObjectsFromArray:table(cells, rest)];
        for (TlBinding *b in rest) [rows addObject:binding_row(b)];
        BOOL off = [group isEqual:@"Shell commands"] && !model.values[@"allow-exec"].intValue;
        heading(group, off ? text(@"Off. Turn them on in General.", 12, NSFontWeightRegular, TextMuted) : nil);
        card(rows);
    }
    if (query.length) {
        if (!groups.count) note([NSString stringWithFormat:@"No shortcut matches “%@”.", query]);
        return;
    }
    heading(@"Something else", nil);
    card(@[custom_row()]);
}

static void page_layout(void) {
    NSMutableArray<NSString *> *names = [NSMutableArray new], *titles = [NSMutableArray new];
    for (NSArray<NSString *> *g in model.gaps) {
        [names addObject:g[0]];
        [titles addObject:g[1]];
    }
    if (!display || ![names containsObject:display]) display = names.firstObject;
    NSUInteger shown = [names indexOfObject:display];
    if (shown == NSNotFound) return;
    NSMutableArray<NSString *> *gap = model.gaps[shown];
    heading(@"Gaps", choice(titles, (NSInteger)shown, ^(NSInteger index) {
        display = names[(NSUInteger)index];
        build_page(YES);
    }));

    TlPicture *picture = [[TlPicture alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, 230)];
    picture.gap = gap;
    NSString *here = display;
    NSView *(^size)(NSString *, NSArray<NSNumber *> *) = ^(NSString *where, NSArray<NSNumber *> *sides) {
        return slider(gap[sides[0].unsignedIntegerValue].doubleValue, 0, 80, ^(NSString *now) {
            for (NSNumber *i in sides) gap[i.unsignedIntegerValue] = now;
            picture.needsDisplay = YES;
        }, ^(NSString *now) { send_change(@[@"gap", here, where, now]); });
    };
    BOOL same_in = [gap[2] isEqual:gap[3]];
    BOOL same_out = [gap[4] isEqual:gap[5]] && [gap[4] isEqual:gap[6]] && [gap[4] isEqual:gap[7]];
    BOOL each = each_side || !same_in || !same_out;
    NSMutableArray *rows = [NSMutableArray arrayWithObject:picture];
    if (each) {
        [rows addObjectsFromArray:@[row(@"Between columns", nil, size(@"inner.horizontal", @[@2])), row(@"Between rows", nil, size(@"inner.vertical", @[@3])),
            row(@"Left edge", nil, size(@"outer.left", @[@4])), row(@"Top edge", nil, size(@"outer.top", @[@5])),
            row(@"Right edge", nil, size(@"outer.right", @[@6])), row(@"Bottom edge", nil, size(@"outer.bottom", @[@7]))]];
    } else {
        [rows addObjectsFromArray:@[row(@"Between windows", nil, size(@"inner", @[@2, @3])), row(@"Around the edges", nil, size(@"outer", @[@4, @5, @6, @7]))]];
    }
    NSSwitch *sides = [NSSwitch new];
    sides.controlSize = NSControlSizeSmall;
    sides.state = each ? NSControlStateValueOn : NSControlStateValueOff;
    // Sizes that differ have no single value to go back to.
    sides.enabled = same_in && same_out;
    [sides sizeToFit];
    on(sides, ^(NSSwitch *sender) {
        each_side = sender.state == NSControlStateValueOn;
        build_page(YES);
    });
    [rows addObject:row(@"Set each side on its own", nil, sides)];
    card(rows);

    heading(@"Focused window", nil);
    NSMutableArray *border = [NSMutableArray arrayWithObject:row(@"Show a border", @"Marks the window that gets your typing", toggle(@"border.enabled"))];
    if (model.values[@"border.enabled"].intValue) {
        if (@available(macOS 26.0, *))
            [border addObject:row(@"Style", nil, setting_choice(@"border.style", @[@"Solid", @"Glass", @"Tinted glass"], @[@"solid", @"glass", @"tinted-glass"]))];
        BOOL solid = border_is(@"solid");
        // Thinner glass is only a line.
        [border addObject:row(@"Thickness", nil, slider(model.values[@"border.width"].doubleValue, solid ? 1 : 3, solid ? 8 : 12, ^(NSString *now) {
            model.values[@"border.width"] = now;
            picture.needsDisplay = YES;
        }, ^(NSString *now) { send_change(@[@"set", @"border.width", now]); }))];
        if (!border_is(@"glass")) [border addObject:row(@"Color", nil, color_control())];
    }
    card(border);

    heading(@"New workspaces", nil);
    card(@[row(@"Arrange windows as", nil, setting_choice(@"default-root-container-layout", @[@"Tiles", @"Accordion"], @[@"tiles", @"accordion"])),
           row(@"Direction", @"Automatic follows the shape of the display",
               setting_choice(@"default-root-container-orientation", @[@"Automatic", @"Row", @"Column"], @[@"auto", @"horizontal", @"vertical"])),
           row(@"Accordion peek", @"How much of the next window shows at the side",
               slider(model.values[@"accordion-padding"].doubleValue, 0, 120, nil, ^(NSString *now) { send_change(@[@"set", @"accordion-padding", now]); }))]);

    heading(@"Tidying up", nil);
    card(@[row(@"Remove containers with one window", @"Keeps the layout free of empty nesting", toggle(@"enable-normalization-flatten-containers")),
           row(@"Alternate rows and columns", @"A container inside a row becomes a column, and the other way round",
               toggle(@"enable-normalization-opposite-orientation-for-nested-containers"))]);
}

/// An app for the icon of a rule that only knows a name.
static NSURL *app_named(NSString *name) {
    if (!name.length) return nil;
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications)
        if (app.activationPolicy == NSApplicationActivationPolicyRegular && [app.localizedName localizedCaseInsensitiveContainsString:name]) return app.bundleURL;
    NSURL *url = [[NSURL fileURLWithPath:@"/Applications"] URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"app"]];
    return [url checkResourceIsReachableAndReturnError:nil] ? url : nil;
}

static NSView *app_row(NSArray<NSString *> *rule) {
    NSString *index = rule[1], *app = rule[2], *named = rule[3], *titled = rule[4], *layout = rule[5], *workspace = rule[6], *others = rule[7];
    TlFlat *view = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, CardWidth, TallRow)];
    NSURL *url = app.length ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:app] : app_named(named);
    NSString *title = named.length ? named : @"Any app";
    if (app.length) title = url ? [NSFileManager.defaultManager displayNameAtPath:url.path] : app;
    if ([title hasSuffix:@".app"]) title = title.stringByDeletingPathExtension;
    NSImage *icon = url ? [NSWorkspace.sharedWorkspace iconForFile:url.path] : [NSWorkspace.sharedWorkspace iconForContentType:UTTypeApplication];
    NSImageView *image = [NSImageView imageViewWithImage:icon];
    [image setFrameSize:NSMakeSize(28, 28)];
    place(image, view, Edge);

    NSMutableArray *facts = [NSMutableArray new];
    if (titled.length) [facts addObject:[NSString stringWithFormat:@"Title matches %@", titled]];
    if (others.length) [facts addObject:[@"Also runs " stringByAppendingString:others]];
    if (!facts.count) [facts addObject:app.length ? url ? app : @"Not installed" : named.length ? @"Matches the app's name" : @"Every new window"];
    NSTextField *name = text(title, 13, NSFontWeightMedium, TextBase), *more = text([facts componentsJoinedByString:@". "], 12, NSFontWeightRegular, TextMuted);
    for (NSTextField *f in @[name, more]) if (NSWidth(f.frame) > 210) [f setFrameSize:NSMakeSize(210, NSHeight(f.frame))];
    more.toolTip = more.stringValue;
    name.frameOrigin = NSMakePoint(Edge + 40, 12);
    more.frameOrigin = NSMakePoint(Edge + 40, 31);
    [view addSubview:name];
    [view addSubview:more];

    NSButton *remove = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Remove rule"] target:nil action:nil];
    remove.bordered = NO;
    remove.contentTintColor = TextFaint;
    remove.toolTip = @"Remove rule";
    [remove setFrameSize:NSMakeSize(20, 20)];
    on(remove, ^(id sender) { (void)sender; send_change(@[@"rule-remove", index]); });
    place(remove, view, CardWidth - Edge - 16);

    NSPopUpButton *where = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [where addItemWithTitle:@"Any workspace"];
    NSArray<NSString *> *names = [model.workspaces containsObject:workspace] || !workspace.length ? model.workspaces : [model.workspaces arrayByAddingObject:workspace];
    // By menu item, because titles that repeat would be merged by the button.
    for (NSString *n in names) [where.menu addItem:[[NSMenuItem alloc] initWithTitle:[@"Workspace " stringByAppendingString:n] action:nil keyEquivalent:@""]];
    [where selectItemAtIndex:workspace.length ? (NSInteger)[names indexOfObject:workspace] + 1 : 0];
    on(where, ^(NSPopUpButton *sender) {
        NSInteger i = sender.indexOfSelectedItem;
        send_change(@[@"rule-workspace", index, i > 0 ? names[(NSUInteger)i - 1] : @""]);
    });
    where.accessibilityLabel = [title stringByAppendingString:@" workspace"];
    [where sizeToFit];
    [where setFrameSize:NSMakeSize(142, NSHeight(where.frame))];
    place(where, view, CardWidth - Edge - 28 - 142);

    NSPopUpButton *how = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [how addItemsWithTitles:@[@"Tiled", @"Floating"]];
    [how selectItemAtIndex:[layout isEqual:@"floating"] ? 1 : 0];
    on(how, ^(NSPopUpButton *sender) { send_change(@[@"rule-layout", index, sender.indexOfSelectedItem ? @"floating" : @"tiling"]); });
    how.accessibilityLabel = [title stringByAppendingString:@" layout"];
    [how sizeToFit];
    [how setFrameSize:NSMakeSize(102, NSHeight(how.frame))];
    place(how, view, CardWidth - Edge - 28 - 142 - 6 - 102);
    return view;
}

static void choose_app(void) {
    NSOpenPanel *open = [NSOpenPanel openPanel];
    open.directoryURL = [NSURL fileURLWithPath:@"/Applications"];
    open.allowedContentTypes = @[UTTypeApplicationBundle];
    [open beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) {
        if (answer != NSModalResponseOK) return;
        send_change(@[@"rule-add", [NSBundle bundleWithURL:open.URL].bundleIdentifier ?: @""]);
    }];
}

static void page_apps(void) {
    NSPopUpButton *add = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [add addItemWithTitle:@"Add app"];
    NSArray *running = [NSWorkspace.sharedWorkspace.runningApplications sortedArrayUsingComparator:^(NSRunningApplication *a, NSRunningApplication *b) {
        return [a.localizedName ?: @"" localizedCaseInsensitiveCompare:b.localizedName ?: @""];
    }];
    for (NSRunningApplication *app in running) {
        if (app.activationPolicy != NSApplicationActivationPolicyRegular || !app.bundleIdentifier || !app.localizedName) continue;
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:app.localizedName action:nil keyEquivalent:@""];
        item.representedObject = app.bundleIdentifier;
        NSImage *icon = [app.icon copy];
        icon.size = NSMakeSize(16, 16);
        item.image = icon;
        [add.menu addItem:item];
    }
    [add.menu addItem:NSMenuItem.separatorItem];
    [add.menu addItem:[[NSMenuItem alloc] initWithTitle:@"Choose from Applications…" action:nil keyEquivalent:@""]];
    [add sizeToFit];
    on(add, ^(NSPopUpButton *sender) {
        NSString *app = sender.selectedItem.representedObject;
        if (app) send_change(@[@"rule-add", app]);
        else choose_app();
    });
    heading(@"When an app opens a window", add);
    if (!model.rules.count) {
        card(@[row(@"No rules yet", @"New windows are tiled in the workspace you are in", nil)]);
        return;
    }
    NSMutableArray *rows = [NSMutableArray new];
    for (NSArray *rule in model.rules) [rows addObject:app_row(rule)];
    card(rows);
    note(@"If more than one rule fits a window, all of them run from top to bottom.");
}

static NSView *login_switch(void) {
    NSSwitch *s = [NSSwitch new];
    s.controlSize = NSControlSizeSmall;
    s.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [s sizeToFit];
    return on(s, ^(NSSwitch *sender) {
        NSError *error = nil;
        BOOL want = sender.state == NSControlStateValueOn;
        BOOL done = want ? [SMAppService.mainAppService registerAndReturnError:&error] : [SMAppService.mainAppService unregisterAndReturnError:&error];
        if (done) return;
        sender.state = want ? NSControlStateValueOff : NSControlStateValueOn;
        show_toast(error.localizedDescription ?: @"macOS refused the change.", nil, nil);
    });
}

static NSView *shell_switch(void) {
    NSSwitch *s = toggle(@"allow-exec");
    return on(s, ^(NSSwitch *sender) {
        if (sender.state == NSControlStateValueOff) {
            send_change(@[@"set", @"allow-exec", @"0"]);
            return;
        }
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Let Tilux run shell commands?";
        alert.informativeText = @"macOS treats every command in the config file as Tilux. Each one gets Tilux's access, which includes "
                                @"controlling other apps. Only allow this if you trust everything that can change the file.";
        [alert addButtonWithTitle:@"Cancel"];
        [alert addButtonWithTitle:@"Allow"];
        [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) {
            if (answer == NSAlertSecondButtonReturn) send_change(@[@"set", @"allow-exec", @"1"]);
            else sender.state = NSControlStateValueOff;
        }];
    });
}

static void page_general(void) {
    TlFlat *pair = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, 0, 32)];
    NSButton *open = button(@"Open", ^{
        NSURL *file = [NSURL fileURLWithPath:model.path];
        if (![NSWorkspace.sharedWorkspace openURL:file]) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[file]];
    });
    NSButton *reload = button(@"Reload", ^{ send_change(@[@"reload"]); });
    place(open, pair, 0);
    place(reload, pair, NSWidth(open.frame) + 6);
    [pair setFrameSize:NSMakeSize(NSMaxX(reload.frame), 32)];
    at = 4;
    card(@[row(@"Config file", model.path.stringByAbbreviatingWithTildeInPath, pair),
           row(@"Open at login", nil, login_switch()),
           row(@"Pointer follows the display in focus", nil, toggle(@"pointer-follows"))]);
    if (!model.own) note(@"This is your AeroSpace file, and Tilux never changes it. Your first change here makes a copy at "
                         @"~/.config/tilux/tilux.toml, and Tilux uses that from then on.");

    heading(@"Shell commands", nil);
    NSMutableArray *rows = [NSMutableArray arrayWithObject:row(@"Allow shell commands", @"They run with Tilux's access to your Mac", shell_switch())];
    for (NSString *line in model.exec) {
        NSView *view = row(line, nil, nil);
        NSTextField *field = view.subviews.firstObject;
        field.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
        field.textColor = TextMuted;
        [field setFrameSize:NSMakeSize(CardWidth - 2 * Edge, NSHeight(field.frame))];
        field.toolTip = line;
        [rows addObject:view];
    }
    card(rows);

    if (!model.warnings.count) return;
    heading(@"Skipped in the config file", nil);
    NSMutableArray *skipped = [NSMutableArray new];
    for (NSString *w in model.warnings) {
        NSView *view = row(w, nil, nil);
        ((NSTextField *)view.subviews.firstObject).toolTip = w;
        [skipped addObject:view];
    }
    card(skipped);
}

static void build_page(BOOL keep_place) {
    if (recorder && keep_place) {
        stale = YES;
        return;
    }
    stop_recording();
    stale = NO;
    if (!model || !scroll) return;
    CGFloat top = keep_place ? NSMinY(scroll.contentView.bounds) : 0;
    doc = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, 100)];
    at = 4;
    void (*pages[PageCount])(void) = {page_shortcuts, page_layout, page_apps, page_general};
    pages[page]();
    [doc setFrameSize:NSMakeSize(PanelWidth, MAX(at + 28, NSHeight(scroll.contentView.bounds)))];
    scroll.documentView = doc;
    [doc scrollPoint:NSMakePoint(0, MIN(top, NSHeight(doc.frame) - NSHeight(scroll.contentView.bounds)))];
}

static NSString *const Titles[PageCount] = {@"Shortcuts", @"Layout", @"App rules", @"General"};
static NSString *const Symbols[PageCount] = {@"keyboard", @"rectangle.split.2x1", @"macwindow.on.rectangle", @"slider.horizontal.3"};

/// Builds everything around the page: the sidebar and the header.
static void build(void) {
    stop_recording();
    for (NSView *view in sidebar.subviews.copy) [view removeFromSuperview];
    for (NSView *view in panel.subviews.copy) if (view != scroll && view != edge) [view removeFromSuperview];
    for (int i = 0; i < PageCount; i++) {
        TlTab *tab = [[TlTab alloc] initWithFrame:NSMakeRect(10, 52 + 34 * i, Sidebar - 20, 32)];
        tab.index = i;
        tab.title = Titles[i];
        tab.symbol = Symbols[i];
        [sidebar addSubview:tab];
    }
    CGFloat bottom = NSHeight(sidebar.bounds) - 34;
    NSString *number = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSTextField *version = text(number ? [@"Tilux " stringByAppendingString:number] : @"Tilux", 11, NSFontWeightRegular, TextMuted);
    version.frameOrigin = NSMakePoint(18, bottom);
    version.autoresizingMask = NSViewMinYMargin;
    [sidebar addSubview:version];
    NSButton *quit = button(@"Quit", ^{ tl_push_text(EvQuit, @""); });
    quit.bordered = NO;
    quit.font = [NSFont systemFontOfSize:11];
    quit.contentTintColor = TextMuted;
    [quit sizeToFit];
    quit.frameOrigin = NSMakePoint(Sidebar - 18 - NSWidth(quit.frame), bottom - (NSHeight(quit.frame) - NSHeight(version.frame)) / 2);
    quit.autoresizingMask = NSViewMinYMargin;
    [sidebar addSubview:quit];

    TlFlat *header = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, Header)];
    place(text(Titles[page], 17, NSFontWeightSemibold, TextBase), header, Edge);
    CGFloat right = PanelWidth - Edge;
    search = nil;
    if (page == PageShortcuts) {
        search = [NSSearchField new];
        search.placeholderString = @"Search shortcuts";
        search.stringValue = query;
        search.sendsSearchStringImmediately = YES;
        [search sizeToFit];
        [search setFrameSize:NSMakeSize(200, NSHeight(search.frame))];
        on(search, ^(NSSearchField *sender) {
            if ([query isEqual:sender.stringValue]) return;
            query = sender.stringValue;
            build_page(NO);
        });
        right -= 200;
        place(search, header, right);
        right -= 8;
    }
    if (model.undo) {
        NSButton *undo = button(@"Undo", ^{ send_change(@[@"undo"]); });
        undo.toolTip = @"Undo the last change (⌘Z)";
        place(undo, header, right - NSWidth(undo.frame));
    }
    [panel addSubview:header positioned:NSWindowBelow relativeTo:edge];
    build_page(NO);
}

static void go_to(int index) {
    page = index;
    query = @"";
    hide_toast();
    build();
}

// ---- The window

/// Handles the few shortcuts that an app without a menu bar has to bring itself.
@interface TlSettingsWindow : NSWindow <NSWindowDelegate>
@end
@implementation TlSettingsWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ([super performKeyEquivalent:event]) return YES;
    if (mods_of(event.modifierFlags) != ModCmd) return NO;
    NSString *key = event.charactersIgnoringModifiers;
    BOOL typing = [self.firstResponder isKindOfClass:NSText.class];
    SEL edit = [key isEqual:@"c"] ? @selector(copy:) : [key isEqual:@"v"] ? @selector(paste:) : [key isEqual:@"x"] ? @selector(cut:)
             : [key isEqual:@"a"] ? @selector(selectAll:) : NULL;
    if (typing && edit) return [NSApp sendAction:edit to:nil from:self];
    if ([key isEqual:@"w"]) {
        [self performClose:nil];
    } else if ([key isEqual:@"z"] && !typing) {
        send_change(@[@"undo"]);
    } else if ([key isEqual:@"f"]) {
        if (page != PageShortcuts) go_to(PageShortcuts);
        [self makeFirstResponder:search];
    } else if (key.intValue >= 1 && key.intValue <= PageCount) {
        go_to(key.intValue - 1);
    } else {
        return NO;
    }
    return YES;
}
- (void)windowDidResignKey:(NSNotification *)note { (void)note; stop_recording(); }
- (void)windowWillClose:(NSNotification *)note {
    (void)note;
    stop_recording();
    hide_toast();
    tl_push_text(EvSettings, @"closed");
}
@end

void tl_settings_open(void) {
    if (!window) {
        NSWindowStyleMask look = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                                 NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;
        TlSettingsWindow *made = [[TlSettingsWindow alloc] initWithContentRect:NSMakeRect(0, 0, Width, 660) styleMask:look
                                                                       backing:NSBackingStoreBuffered defer:YES];
        window = made;
        made.delegate = made;
        made.title = @"Tilux Settings";
        made.titleVisibility = NSWindowTitleHidden;
        made.titlebarAppearsTransparent = YES;
        made.releasedWhenClosed = NO;
        made.opaque = NO;
        made.backgroundColor = NSColor.clearColor;
        made.contentMinSize = NSMakeSize(Width, 420);
        made.contentMaxSize = NSMakeSize(Width, 2000);
        [made standardWindowButton:NSWindowZoomButton].enabled = NO;
        made.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenNone;

        TlFlat *root = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Width, 660)];
        sidebar = [[TlFlat alloc] initWithFrame:NSMakeRect(0, 0, Sidebar, 660)];
        sidebar.autoresizingMask = NSViewHeightSizable;
        [root addSubview:sidebar];
        TlSurface *surface = [[TlSurface alloc] initWithFrame:NSMakeRect(Sidebar, Frame, PanelWidth, 660 - 2 * Frame)];
        surface.fill = PanelFill;
        surface.radius = 8;
        surface.autoresizingMask = NSViewHeightSizable;
        panel = surface;
        [root addSubview:surface];
        scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, Header, PanelWidth, NSHeight(surface.frame) - Header - 1)];
        scroll.drawsBackground = NO;
        scroll.hasVerticalScroller = YES;
        scroll.scrollerStyle = NSScrollerStyleOverlay;
        scroll.automaticallyAdjustsContentInsets = NO;
        scroll.autoresizingMask = NSViewHeightSizable;
        [surface addSubview:scroll];
        edge = [[NSBox alloc] initWithFrame:NSMakeRect(1, Header - 1, PanelWidth - 2, 1)];
        edge.boxType = NSBoxSeparator;
        edge.hidden = YES;
        [surface addSubview:edge];
        scroll.contentView.postsBoundsChangedNotifications = YES;
        [NSNotificationCenter.defaultCenter addObserverForName:NSViewBoundsDidChangeNotification object:scroll.contentView queue:nil
            usingBlock:^(NSNotification *change) { (void)change; edge.hidden = NSMinY(scroll.contentView.bounds) < 1; }];
        NSView *glass = tl_on_glass(root, 0);
        glass.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        if (@available(macOS 26.0, *)) {
            // Keeps the sidebar readable over a colourful window.
            if ([glass isKindOfClass:NSGlassEffectView.class]) ((NSGlassEffectView *)glass).tintColor = tone(0xfafafa99, 0x08080899);
        }
        NSView *content = [[NSView alloc] initWithFrame:root.frame];
        [content addSubview:glass];
        made.contentView = content;
        [made center];
    }
    [window makeKeyAndOrderFront:nil];
    [NSApp activate];
    tl_push_text(EvSettings, @"open");
}

uint8_t tl_settings_visible(void) { return window.visible; }

/// Takes the current settings and shows them.
void tl_settings(const uint8_t *bytes, size_t len) {
    NSString *next = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (!next || !window) return;
    BOOL first = !model, undo = model.undo;
    model = parse_model(next);
    if (first || undo != model.undo) build();
    else build_page(YES);
}

/// Tells the person why something did not work.
void tl_settings_note(const uint8_t *bytes, size_t len) {
    NSString *message = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (window.visible && message.length) show_toast(message, nil, nil);
}
