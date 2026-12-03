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

## Releases

Pushing a tag such as `v0.2.0` or `v0.2.0-beta.1` runs `.github/workflows/release.yml`: it builds the app with
`macos/release.sh`, attaches the zip to a draft release (a pre-release when the version has a `-`), and writes the
filled Homebrew cask (`packaging/apps-in-drive.rb`) in the run summary. Publish the draft by hand after reading it.

The build is signed with a Developer ID and notarized only when these repository secrets exist; otherwise it is
ad-hoc signed:

| Secret | What it holds |
|---|---|
| `DEVELOPER_ID_P12` | The "Developer ID Application" certificate and its private key, exported as .p12 and base64-encoded |
| `DEVELOPER_ID_P12_PASSWORD` | The password of that .p12 |
| `NOTARY_KEY_P8` | An App Store Connect API key (Developer role), the content of its .p8 file |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER` | That key's ID and its issuer ID |

`macos/release.sh <version>` does the same locally, with `APPS_IN_DRIVE_SIGN_IDENTITY` and `NOTARY_KEY_PATH`,
`NOTARY_KEY_ID`, `NOTARY_ISSUER` in the environment.
