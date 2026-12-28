# Contributing

Open an issue before a large change, so nobody builds something that will not be merged.

## Set up

You need Blood 0.0.23. The core builds and tests on Linux and macOS. The app needs an Apple silicon Mac with the
Xcode Command Line Tools and [ShellCheck](https://www.shellcheck.net) (`brew install shellcheck`).

```sh
scripts/check.sh
```

This runs every check that leaves the screen alone: types, lints, logic tests, shell scripts, and on a Mac also format,
compiler warnings, Clang's analyzer and the build of `build/Tilux.app`. A warning counts as a failure. `blood-lint.json` turns
off two lints about the style of parameters, and the other lints apply everywhere. The style of the Mac code is in
`.clang-format`. Blood has no formatter yet, so follow the code around yours.

## Speed and flash check

```sh
scripts/check-switching.sh --take-over-screen
```

This covers your main display with test windows for about 20 seconds and switches between two workspaces 24 times. It
fails when switches get slower than the limits at its top, when the desktop shows through in between, or when a window
does not come back to its place. The Tilux you use is paused meanwhile. Your own windows and settings are not touched.

## Comparison with AeroSpace

The "Compare with AeroSpace" workflow runs `scripts/compare.sh` on a GitHub Mac when someone starts it by hand. It
measures memory, processor time, switch time and app size of both, in turns and in the same way, and says so when the Mac
was too busy for results worth using. Quote its numbers with the versions, Mac and macOS version it prints. AeroSpace's
version and hash are at the top of the script.

## Where things go

- Decisions about windows, workspaces and settings belong in `core/`, with a test. The core has no access to the
  system.
- Calls to macOS belong in `app/native/`. Keep them small, and leave the decision to the core.
- Workflows never use the `pull_request_target` trigger, because it can hand secrets to code from a stranger. A check
  fails on it, and the repository's Actions policy blocks it.

## Before you open a pull request

- `scripts/check.sh` passes on a Mac.
- After a change to how windows move, `scripts/check-switching.sh` passes too, and you tried it with
  real apps. Say which macOS version and which displays you used.
- Logs, screenshots and config files hold no private window titles or paths.

Do not run `scripts/smoke.sh` or `scripts/compare.sh` on your own Mac. They take over every open window.

Your contribution is released under the [MIT License](LICENSE).
