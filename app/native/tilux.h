// Shared by the Objective-C files of Tilux.
#import <AppKit/AppKit.h>

enum { EvAdded = 1, EvRemoved, EvFocused, EvHotkey, EvMonitors, EvDropped, EvMoved, EvQuit, EvReload, EvPicked, EvSettings, EvSetup };

/// Queues an event for Blood that carries nothing but a text.
void tl_push_text(uint32_t kind, NSString *text);

/// Opens the workspace panel below the menu bar item, or closes it.
void tl_panel_toggle(NSStatusBarButton *button);

/// Opens the settings window, or brings it forward.
void tl_settings_open(void);

/// Opens guided setup, or brings it forward.
void tl_setup_open(void);

/// Whether Tilux arranges windows now, and not only shows its settings or setup.
BOOL tl_running(void);

/// What macOS lets Tilux move: 0 is nothing, 1 the windows of some apps, 2 those of every app.
/// `ask` makes macOS ask, and list Tilux where access is given.
uint8_t tl_access(uint8_t ask);

uint8_t tl_aerospace_running(void);

/// Lets go of every hotkey, so that the settings window can read any key.
void tl_unbind_all(void);

/// The body on Liquid Glass, or on the older frosted material before macOS 26.
NSView *tl_on_glass(NSView *body, CGFloat radius);
