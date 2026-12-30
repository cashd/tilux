# Tilux

A tiling window manager for macOS, written in [Blood](https://github.com/anomalyco/blood). It aims to make a
workspace switch one visible step.

> Early version. Blood itself is pre-alpha.

## Start

Needs an Apple silicon Mac with macOS 26 or later, the Xcode Command Line Tools and Blood 0.0.23.

```sh
scripts/bundle.sh --install
open ~/Applications/Tilux.app
```

The first start opens a small setup window. It leads to the page where macOS gives access, goes on by itself once
Tilux has it, and then shows the main shortcuts on one page. No window moves before you click Start. Setup also opens
when Tilux has lost its access or AeroSpace is still running, and with `tilux --setup`.

Tilux needs access to move other apps' windows. On macOS 27.3 and later that is Privacy & Security >
System & App Protection Override, on macOS 27.0 to 27.2 Device Control and Data Access, and before that Accessibility.
If you allow only some apps there, Tilux arranges only those.

The menu bar shows the focused workspace. Click it for a Liquid Glass panel with every workspace in use. Quitting from there puts hidden windows back on screen.

## Access

macOS has one permission for moving other apps' windows, and it allows far more than Tilux uses. Tilux reads each
window's type, title, position, size and state, and which one has the focus. It receives only the shortcuts in your config, not your other typing.
It does not read what is inside windows. It goes online only to send crash reports, and only if you turn them on.

## Crash reports

Reports are off until you turn on **Send crash reports** in setup or in Settings > General, on macOS 27 or later. Then, when
Tilux has crashed or frozen, it sends what macOS noted about it the next time it runs: the functions that were running, the kind
of error, the versions of Tilux and macOS, and the model of your Mac. A report holds no window titles, no typing, no
config and nothing that names you. The site keeps no address, and saves the report where only Tilux's maker can read it.

Each report carries a proof from Apple's [App Attest](https://developer.apple.com/documentation/devicecheck) that a signed Tilux wrote
it on a real Mac with its protections on. The site refuses anything else, so nobody can make reports up with a script or a changed copy.
A copy that you build yourself cannot send any.

**Report a bug** in Settings > General opens a new issue on GitHub instead.

## Settings

Click the menu bar item and choose **Settings** to change shortcuts, gaps, app rules and the border around the focused
window. `tilux --settings` opens the same window without managing any windows.

Everything is in one small file, `~/.config/tilux/config.toml`:

```toml
[gaps]
windows = 8
edges = 8

[keys]
alt-h = "focus left"
alt-1 = "workspace 1"
alt-shift-1 = "send 1"

[[rules]]
app = "com.apple.finder"
float = true
```

[docs/config.md](docs/config.md) lists every setting and command. `tilux --check` names the lines that Tilux would skip.

## Remembering workspaces

Tilux keeps the workspace of each app and window in `~/Library/Application Support/Tilux/workspaces`. After a restart
of Tilux every window goes back to its place. After a restart of the Mac each app opens on the workspace where it was
last, unless a window rule in the config says otherwise. The file holds app ids and workspace names, but no window titles.

## Border

The border around the focused window is off until you turn it on in **Settings > Layout**. It has the same corners as its
window, lies outside it and ignores the mouse. It covers the edge of a neighbour when the gaps are smaller than its width.

The glass styles use Apple's Liquid Glass. A hollow shape and glass that stays lit around another
app's window are not in Apple's public interface. On a Mac without them, Tilux draws the solid border.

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

Crash reports need two more things. The release also gets a `.dSYM.zip` with the names of functions, which `scripts/symbols.sh` uses to
read a report. And the app needs a Developer ID provisioning profile from Apple, for an App ID with App Attest turned on:
`scripts/signing-setup.sh profile FILE.provisionprofile OWNER/REPO`. Without one everything else works.

`scripts/signing-setup.sh` creates the certificate and saves it with Apple's API key as GitHub secrets. In a public
repository only version tags can read them, and each release waits for your approval on GitHub. The
certificate expires every year, so run the script again then.

## Code

- `core/` decides everything: tree, layout, workspaces, commands, config. It has no access to the system, so
  `blood test core` runs anywhere.
- `app/main.blood` is the event loop. `app/native/tilux.m` talks to macOS, `app/native/border.m` draws the
  border, `app/native/panel.m` the menu bar panel, `app/native/settings.m` the settings window, and
  `app/native/setup.m` the setup window. `app/native/report.m` sends crash reports.
- `app/icon/Tilux.icon` is the app icon and opens in Icon Composer. After a change, run `scripts/icon.sh` on a Mac with
  Xcode 26.0 and commit what it compiles. Building Tilux only copies that file.
- `site/` is the download page, see [its README](site/README.md).
- `scripts/smoke.sh` drives real windows on a throwaway Mac. CI runs it.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Thanks

- [AeroSpace](https://github.com/nikitabobko/AeroSpace) for the workspace model and the idea behind many commands.
- [yabai](https://github.com/koekeishiya/yabai) for the way to focus a single window.
- [Hex](https://github.com/anomalyco/hex) for the look of the settings window.

## License

[MIT](LICENSE). The app also contains the Blood runtime and packages. Their notices are inside the app, in
`Contents/Resources`.
