// What the windows of Tilux are drawn with: colours, text, cards and keycaps.
#include "tilux.h"
#import <objc/runtime.h>

enum { ModCmd = 1, ModAlt = 2, ModCtrl = 4, ModShift = 8 };

/// Space between the edge of a card and what is in it.
static const CGFloat Edge = 20;

// ---- Colours and text. The numbers are Hex's own theme, light then dark.

static inline NSColor *rgba(uint32_t v) {
    return [NSColor colorWithSRGBRed:(v >> 24) / 255.0 green:(v >> 16 & 255) / 255.0 blue:(v >> 8 & 255) / 255.0 alpha:(v & 255) / 255.0];
}

static inline NSColor *tone(uint32_t light, uint32_t dark) {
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

static inline NSDictionary *style(CGFloat size, NSFontWeight weight, NSColor *color) {
    return @{NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName: color};
}

static inline NSTextField *text(NSString *string, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *field = [NSTextField labelWithString:string];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [field sizeToFit];
    return field;
}

static inline void fill_round(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

static inline void ring_round(NSRect r, CGFloat radius, NSColor *color, CGFloat width) {
    [color setStroke];
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, width / 2, width / 2) xRadius:radius yRadius:radius];
    path.lineWidth = width;
    [path stroke];
}

/// Counts down from its top, like the lists it holds.
@interface TlFlat : NSView
@end

/// Rounded surface with a hairline ring, and hairlines between its rows.
@interface TlSurface : TlFlat
@property(strong) NSColor *fill;
@property(assign) CGFloat radius;
@property(strong) NSArray<NSNumber *> *lines;
@end

/// Runs a block when a control is used, and lives as long as the control.
@interface TlAction : NSObject
@property(copy) void (^run)(id sender);
@end

/// Calls `run` whenever the control is used.
static inline id on(id control, void (^run)(id sender)) {
    TlAction *action = [TlAction new];
    action.run = run;
    [control setTarget:action];
    [control setAction:@selector(fire:)];
    objc_setAssociatedObject(control, "action", action, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return control;
}

/// The keycaps of a shortcut, in the order that macOS writes them.
static inline NSArray<NSString *> *caps_of(uint32_t mods, NSString *cap) {
    NSMutableArray *out = [NSMutableArray new];
    if (mods & ModCtrl) [out addObject:@"⌃"];
    if (mods & ModAlt) [out addObject:@"⌥"];
    if (mods & ModShift) [out addObject:@"⇧"];
    if (mods & ModCmd) [out addObject:@"⌘"];
    if (cap.length) [out addObject:cap];
    return out;
}

/// The switch for opening Tilux at login. `failed` gets the reason when macOS refuses.
NSView *tl_login_switch(void (^failed)(NSString *why));

/// What the person reads before turning reports on.
#define ReportsDetail @"What broke in Tilux, its version, your macOS and Mac model. No window titles or typing."

/// The switch for crash and freeze reports, or nil when this copy of Tilux cannot prove to the site who it is.
NSSwitch *tl_reports_switch(void);

/// Opens a new issue on GitHub.
void tl_report_bug(void);
