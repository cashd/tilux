// Shared by the Objective-C files of Tilux.
#import <AppKit/AppKit.h>

enum { EvAdded = 1, EvRemoved, EvFocused, EvHotkey, EvMonitors, EvDropped, EvMoved, EvQuit, EvReload, EvPicked, EvSettings, EvSetup, EvNotDialog };

/// Queues an event for Blood that carries nothing but a text.
void tl_push_text(uint32_t kind, NSString *text);

/// Holds the last reference to a window that closes, so that AppKit can finish with it, and frees its memory.
void tl_let_go(NSWindow *window);

/// Opens the workspace panel below the menu bar item, or closes it.
void tl_panel_toggle(NSStatusBarButton *button);

/// Opens the settings window, or brings it forward.
void tl_settings_open(void);

/// What macOS lets Tilux move: 0 is nothing, 1 the windows of some apps, 2 those of every app.
/// `ask` makes macOS ask, and list Tilux where access is given.
uint8_t tl_access(uint8_t ask);

uint8_t tl_aerospace_running(void);

/// Listens for crashes and freezes that macOS noticed, if the person turned reports on.
void tl_reports_start(void);

/// Lets macOS write a full crash report, instead of Blood's own few lines.
void tl_reports_leave_to_macos(void);

/// Lets go of every hotkey, so that the settings window can read any key.
void tl_unbind_all(void);

/// Shows the border around its window as it is now, or hides it when there is none.
void tl_border_show(void);

/// Moves the border to its window. `expected` may be NULL, see `border.m`.
void tl_border_update(const CGRect *expected);

/// The body on Liquid Glass.
NSGlassEffectView *tl_on_glass(NSView *body, CGFloat radius);
