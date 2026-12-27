// Shared by the Objective-C files of Tilux.
#import <AppKit/AppKit.h>

enum { EvAdded = 1, EvRemoved, EvFocused, EvHotkey, EvMonitors, EvDropped, EvMoved, EvQuit, EvReload, EvPicked, EvSettings };

/// Queues an event for Blood that carries nothing but a text.
void tl_push_text(uint32_t kind, NSString *text);

/// Opens the workspace panel below the menu bar item, or closes it.
void tl_panel_toggle(NSStatusBarButton *button);

/// Opens the settings window, or brings it forward.
void tl_settings_open(void);

/// Lets go of every hotkey, so that the settings window can read any key.
void tl_unbind_all(void);

/// Shows the border around its window as it is now, or hides it when there is none.
void tl_border_show(void);

/// Moves the border to its window. `expected` may be NULL, see `border.m`.
void tl_border_update(const CGRect *expected);

/// The body on Liquid Glass, or on the older frosted material before macOS 26.
NSView *tl_on_glass(NSView *body, CGFloat radius);
