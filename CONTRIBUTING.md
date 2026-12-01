# Contributing

Thanks for helping. apps-in-drive is small: a bash engine (`bin/apps-in-drive`) and a SwiftUI app (`macos/`) that
drives it. Everything in the repository is in English.

## Setup

- macOS 15 or later, Xcode or the Swift 6 toolchain.
- rclone for the rclone drive tests: `brew install rclone`.

```bash
test/smoke.sh                      # engine, drive as a plain folder (like iCloud)
test/smoke.sh rclone               # engine, rclone drive on a temporary local remote
(cd macos && swift test)           # Swift tests
macos/build.sh --install           # builds the app into ~/Applications
```

The tests never touch iCloud, a real bucket or your own apps: they work in a temporary folder with a fake app.
Never put a real account id, bucket address or key in a test or a fixture.

Run the app from `~/Applications`, not from the build folder inside `~/Desktop` or `~/Documents`: macOS blocks the
engine script when the app is launched from a protected folder, and every action hangs.

## Changes

- **Tests first.** A smoke check for engine behaviour, a Swift test for anything in `AppsInDriveCore`. Name each test
  as a sentence that says what must hold.
- **Keep the views thin.** Logic that can be tested goes into `AppsInDriveCore`; the `AppsInDrive` target holds the
  SwiftUI views and the stores that call the engine.
- **Engine output is an interface.** The app reads `list --porcelain`, `drive --porcelain` and the `@step` lines.
  Add porcelain fields at the end and keep old fields where they are.
- **Comments only when the code cannot say it**: a macOS or rclone quirk, an approach that was tried and dropped.
- **Interface changes start as mockups.** Open an issue with a mockup before writing a new screen.
- Bash: `set -euo pipefail` holds everywhere, so check how each new command fails.

## Pull requests

One topic per pull request, with the tests that cover it and `Closes #<issue>` in the description. The three test
commands above must pass.
