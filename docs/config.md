# Config

Tilux keeps its settings in `~/.config/tilux/config.toml`. The Settings window writes the same file and keeps your
comments. After an edit by hand, choose **Reload** in Settings > General or use the `reload` command. A mistake never costs
you the rest of the file: Tilux skips that line, and `tilux --check` names it.

```toml
version = 1

[gaps]
windows = 8
edges = 8

[keys]
alt-h = "focus left"
alt-shift-h = "move left"
alt-1 = "workspace 1"
alt-shift-1 = "send 1"
alt-shift-semicolon = "mode service"

[modes.service]
esc = "mode main"
r = ["reset-layout", "mode main"]

[[rules]]
app = "com.apple.finder"
float = true
```

Everything is optional.

## Gaps

| Setting | Meaning |
| --- | --- |
| `windows` | Points between windows |
| `edges` | Points between the windows and the edges of the display |
| `columns`, `rows` | Between columns or rows only, instead of `windows` |
| `left`, `top`, `right`, `bottom` | One edge only, instead of `edges` |

A section with a display's name, or a part of it, holds what differs there. `[gaps.main]` is for the main display, and
a name counts more than `main`.

```toml
[gaps]
windows = 12
edges = 32

[gaps."Built-in Retina Display"]
edges = 24
```

## Keys

A shortcut is any of `ctrl`, `alt`, `shift` and `cmd`, then the key: `alt-shift-h`. Keys go by their place on a US
keyboard. Those without a letter or number are `left`, `right`, `up`, `down`, `enter`, `space`, `tab`, `esc`, `backspace`,
`forwardDelete`, `home`, `end`, `pageUp`, `pageDown`, `minus`, `equal`, `comma`, `period`, `slash`, `backslash`, `semicolon`,
`quote`, `backtick`, `leftSquareBracket`, `rightSquareBracket`, `sectionSign`, `f1` to `f20`, and `keypad0` to `keypad9`,
`keypadPlus`, `keypadMinus`, `keypadMultiply`, `keypadDivide`, `keypadEnter`, `keypadEqual`, `keypadClear` and
`keypadDecimalMark`.

Each shortcut runs one command, or a list of them in order.

A mode is another set of shortcuts, in `[modes.NAME]`. `mode NAME` enters it, only its shortcuts work meanwhile, and
`mode main` goes back to `[keys]`.

## Commands

| Command | What it does |
| --- | --- |
| `focus left` | Focuses the window on that side. Also `right`, `up` and `down` |
| `move left` | Moves the window to that side |
| `join left` | Puts the window and its neighbour on that side in one container |
| `workspace 3` | Goes to a workspace. A name can be any word |
| `last-workspace` | Goes back to the workspace before this one |
| `send 3` | Sends the window to a workspace |
| `send-and-follow 3` | Sends the window and goes along |
| `workspace-to-display next` | Moves the workspace to another display. Also `previous`. `no-wrap` at the end stops at the last display |
| `tiles` | Places windows next to each other. Again to turn a row into a column |
| `accordion` | Stacks windows so that each one peeks out. Again to turn it |
| `float` | Lets the window float, or tiles it again |
| `layout row` | Sets one layout: `tiles`, `accordion`, `row`, `column`, `tiled` or `floating`. With more than one it goes to the next each time |
| `fullscreen` | Fills the display, or goes back. `fullscreen no-gaps` leaves no gaps |
| `grow 50`, `shrink 50` | Changes the size by that many points. `grow width 50` and `grow height 50` choose the direction |
| `balance` | Makes windows the same size |
| `reset-layout` | Puts all windows of the workspace back in one row or column |
| `mode service` | Enters a mode |
| `reload` | Reads the config file again |
| `close`, `close-others` | Closes the window, or all others in the workspace |
| `volume up` | Also `down`, `mute` and a level such as `volume 40` |
| `pointer display` | Moves the pointer to the middle of the display, or with `pointer window` of the window, unless it is there already. `always` at the end moves it anyway |
| `run open -a Notes` | Runs a shell command, when `allow-run` is on |

## Rules

Each `[[rules]]` is for new windows that fit all of its conditions.

| Setting | Meaning |
| --- | --- |
| `app` | The app's bundle identifier |
| `app-name`, `title` | A [regular expression](https://en.wikipedia.org/wiki/Regular_expression) that the app's name or the window's title contains, ignoring case |
| `float` | `true` lets the window float, `false` tiles it |
| `workspace` | Where the window goes |

When more than one rule fits, the lowest one counts. Tilux skips a rule with a mistake in it.

## Layout

```toml
[layout]
style = "tiles"        # how a new workspace places windows: "tiles" or "accordion"
direction = "auto"     # "row", "column", or "auto" for the shape of the display
accordion-peek = 30    # points that show of the next window in an accordion
flatten = true         # removes containers with only one window
alternate = true       # a container inside a row becomes a column, and the other way round
```

## Border

```toml
[border]
enabled = false
style = "solid"        # or "glass" or "tinted-glass"
width = 2              # points, up to 20; glass starts at 6
color = "accent"       # or a color such as "#7aa2f7"; plain glass has none
```

## General

```toml
[general]
pointer-follows-display = false   # the pointer goes along when the focus moves to another display
on-start = []                     # commands to run when Tilux starts
allow-run = false                 # lets the run command start shell commands
```

`run` is off at first, because macOS treats what it starts as Tilux, with Tilux's access. With `allow-run = true`,
Tilux prints every command it may run when it starts, and refuses when another user could change the config file or a folder above it.
A command that sends Apple events to another app may be blocked, because Tilux does not have that entitlement.

## Versions

`version` says which version of this format the file is in. Tilux writes it, so leave it as it is. A file without it counts
as version 1.

When a later Tilux changes the format, it upgrades an older file when it starts or reloads. Your comments and the order of the file stay, and
the old file is kept next to it, for example as `config.v1.toml`. When an upgrade fails, the file stays as it was
and Settings > General says why.

An older Tilux reads what it knows from a newer file, and does not change it. To go back to an older Tilux for good, put
the kept copy back.

## Coming from AeroSpace

When there is no `config.toml` yet, Tilux makes one from `~/.aerospace.toml`, or from the `tilux.toml` of an earlier Tilux.
It happens once. The old file is not changed, and Tilux does not read it again. What Tilux has no setting for is listed at the top
of the new file. Comments stay behind. `tilux --check` shows the new file without writing it, as long as there is none.
To move your settings over again, delete `config.toml` and start Tilux.
