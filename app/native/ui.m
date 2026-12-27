#include "ui.h"
#import <ServiceManagement/ServiceManagement.h>

@implementation TlFlat
- (BOOL)isFlipped { return YES; }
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

@implementation TlAction
- (void)fire:(id)sender { self.run(sender); }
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

NSView *tl_login_switch(void (^failed)(NSString *why)) {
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
        failed(error.localizedDescription ?: @"macOS refused the change.");
    });
}
