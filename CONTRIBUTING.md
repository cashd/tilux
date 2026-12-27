# Contributing

Open an issue before a large change, so nobody builds something that will not be merged.

## Set up

You need Blood 0.0.23. The core builds and tests on Linux and macOS. The app needs an Apple silicon Mac with the
Xcode Command Line Tools.

```sh
blood pkg fetch
blood check
blood test core
scripts/bundle.sh   # macOS only, builds build/Tilux.app
```

## Where things go

- Decisions about windows, workspaces and settings belong in `core/`, with a test. The core has no access to the
  system.
- Calls to macOS belong in `app/native/`. Keep them small, and leave the decision to the core.

## Before you open a pull request

- `blood check` and `blood test core` pass.
- A change to how windows move was tried on a real Mac. Say which macOS version and which displays you used.
- Logs, screenshots and config files hold no private window titles or paths.

Do not run `scripts/smoke.sh` on your own Mac. It takes over every open window.

Your contribution is released under the [MIT License](LICENSE).
