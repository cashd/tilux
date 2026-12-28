# Tilux

A tiling window manager for macOS, written in [Blood](https://github.com/anomalyco/blood). It reads an
AeroSpace config file and aims to make a workspace switch one visible step.

> Early version. Blood itself is pre-alpha.

## Start

Needs an Apple silicon Mac with macOS 26 or later, the Xcode Command Line Tools and Blood 0.0.23.

```sh
scripts/bundle.sh --install
open ~/Applications/Tilux.app
```

The first start opens a short guided setup. It opens the page where macOS gives access, goes on by itself once
Tilux has it, and ends with a first workspace switch. Your AeroSpace shortcuts are kept. Without an AeroSpace file it
writes a small set of new ones to `tilux.toml`. No window moves before you click Start. Setup also opens when Tilux
has lost its access or AeroSpace is still running, and with `tilux --setup`.

Tilux needs access to move other apps' windows. On macOS 27.3 and later that is Privacy & Security >
System & App Protection Override, on macOS 27.0 to 27.2 Device Control and Data Access, and before that Accessibility.
If you allow only some apps there, Tilux arranges only those.

`tilux --check` lists the settings in your config file that Tilux would skip.

Tilux reads `~/.config/tilux/tilux.toml`, or `~/.aerospace.toml` when that does not exist. The menu bar shows
the focused workspace. Click it for a Liquid Glass panel with every workspace in use. Quitting from there puts hidden windows back on screen.

## Access

macOS has one permission for moving other apps' windows, and it allows far more than Tilux uses. Tilux reads each
window's type, title, position, size and state, and which one has the focus. It receives only the shortcuts in your config, not your other typing.
It does not read what is inside windows, and it has no code that goes online.

## Settings

Click the menu bar item and choose **Settings** to change shortcuts, gaps and app rules. `tilux --settings` opens
the same window without managing any windows. Changes go to `tilux.toml`. The first one copies `~/.aerospace.toml`
there, and the AeroSpace file itself is never written.

## Remembering workspaces

Tilux keeps the workspace of each app and window in `~/Library/Application Support/Tilux/workspaces`. After a restart
of Tilux every window goes back to its place. After a restart of the Mac each app opens on the workspace where it was
last, unless a window rule in the config says otherwise. The file holds app ids and workspace names, but no window titles.

## Border

Tilux can draw a border around the focused window. It is off until you turn it on in **Settings… > Layout**, or in
`tilux.toml`:

```toml
[border]
    enabled = true
    style = 'solid'    # or 'glass' or 'tinted-glass'
    width = 2          # points, up to 20; glass starts at 6
    color = 'accent'   # or a color such as '#7aa2f7'; plain glass has none
```

The border has the same corners as its window, lies outside it and ignores the mouse. It covers the edge of a
neighbour when the gaps are smaller than its width. AeroSpace does not know this section, so do not add it to
`~/.aerospace.toml`.

The glass styles use Apple's Liquid Glass. A hollow shape and glass that stays lit around another
app's window are not in Apple's public interface. On a Mac without them, Tilux draws the solid border.

## Shell commands

`exec-and-forget` is off, because macOS treats what it starts as Tilux, with Tilux's access. To turn it on,
put `allow-exec = true` at the top of `tilux.toml`. AeroSpace does not know that key, so do not add it to
`~/.aerospace.toml`. Tilux refuses when another user could change the file or a folder above it, and prints
every command it may run. A command that sends Apple events to another app may be blocked, because Tilux does not
have that entitlement.

## How a switch works

A window manager can hide another app's windows in three ways:

- **Native Spaces** play an animation, and macOS 27.3 rejects the private calls that moved windows between them.
- **Hiding the app** hides all of its windows, so an app cannot have windows on two workspaces.
- **Parking windows in a screen corner** works everywhere. macOS pulls back a window that is entirely off screen,
  so one point has to stay. AeroSpace does this too.

Tilux parks windows as well, and changes what happens around it:

1. **New windows first.** The windows of the new workspace arrive on top. Only when they are there do the old ones
   leave, so the desktop does not flash in between.
2. **Moves only.** Hidden windows already have the size they will need. A switch never resizes, which is the slow
   part, because apps have to lay out their content again.
3. **All apps at once.** Each app is asked on its own thread. A slow app is left behind after 120 ms.

`tilux --timing` prints how long it took until the new windows were there.

## Releases

Pushing a version tag publishes a release:

```sh
git tag v0.1.0 && git push origin v0.1.0
```

`.github/workflows/release.yml` builds the app, signs it with a Developer ID certificate, has Apple notarize it and
puts the zip on GitHub Releases. `scripts/app.env` holds the app's name and bundle ID.

`scripts/signing-setup.sh` creates the certificate and saves it with Apple's API key as GitHub secrets. In a public
repository only version tags can read them. The certificate expires every year, so run the script again then.

## Code

- `core/` decides everything: tree, layout, workspaces, commands, config. It has no access to the system, so
  `blood test core` runs anywhere.
- `app/main.blood` is the event loop. `app/native/tilux.m` talks to macOS, `app/native/border.m` draws the
  border, `app/native/panel.m` the menu bar panel, `app/native/settings.m` the settings window, and
  `app/native/setup.m` the guided setup.
- `app/icon/Tilux.icon` is the app icon and opens in Icon Composer. After a change, run `scripts/icon.sh` on a Mac with
  Xcode 26.0 and commit what it compiles. Building Tilux only copies that file.
- `site/` is the download page, see [its README](site/README.md).
- `scripts/smoke.sh` drives real windows on a throwaway Mac. CI runs it.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Thanks

- [AeroSpace](https://github.com/nikitabobko/AeroSpace) for the config format, the commands and the workspace model.
- [yabai](https://github.com/koekeishiya/yabai) for the way to focus a single window.
- [Hex](https://github.com/anomalyco/hex) for the look of the settings window.

## License

[MIT](LICENSE). The app also contains the Blood runtime and packages. Their notices are inside the app, in
`Contents/Resources`.
