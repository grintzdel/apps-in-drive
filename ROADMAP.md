# Roadmap

From most urgent to most ambitious. The design system and UI/UX redesign come early: the views are already separate
from the engine, so the interface can be redone without waiting for the new engine. Sizes (S, M, L) give a relative
order of magnitude, not a duration. Each item has an issue on
[grintzdel/apps-in-drive](https://github.com/grintzdel/apps-in-drive/issues).

## Phase 0 — Finish the current version (S)

- LoL cache: when an app quits, keep only what it read (first look at the smart cache of phase 3).
- R2 keys in the macOS keychain instead of `rclone.conf`, with an "Import from rclone" button in the settings.
- Block "Move to drive" until the drive list has loaded, so the same app is not uploaded twice.
- "Full check": if a game has an invalid signature because it modifies its own app, fall back to comparing checksums
  instead of failing.
- Update the README, then delete the test apps on R2 and on the Mac.

## Phase 1 — Name, repo and open-sourcing (M)

**Name: apps-in-drive.** Chosen because it is about storage, not about apps running in the cloud. The app is shown as
"Apps in Drive"; the command, folders and identifiers use `apps-in-drive`.

- Check the Homebrew cask, the domain (`.app`, `.dev` or `.com`) and trademarks (INPI, EUIPO, USPTO).
- Buy the domain.

**GitHub repo**: [grintzdel/apps-in-drive](https://github.com/grintzdel/apps-in-drive).

- Private for now, made public with the 0.2 release.
- MIT license, contributing guide, issue templates.
- Automated tests on a macOS machine on every change: the script tests and the Swift tests, against a local drive.

**Distribution.**

- App signed with an Apple Developer account and notarized, published through Homebrew (`brew install --cask`).
- Security note: where the keys are, what someone with access to the bucket can do, how image integrity is checked.

**Landing page.**

- One page on the new domain: what the app does in one sentence, a short video of an app launched from the drive, the
  `brew install` command, the link to GitHub, an FAQ (storage cost, security, compatible apps).
- Hosted on GitHub Pages or Vercel, deployed from the repo.
- A sign-up to hear about new releases (optional).

## Phase 2 — Design system and UI/UX redesign (L)

**Audit** of the problems seen in real use:

- important actions hidden in the "…" menu;
- a full cache nobody understands;
- a 36 min first launch with no estimate of the time left;
- a primary button that is hard to see;
- two separate lists, Mac and drive, for a single object: the app.

**Design system**, in a separate Swift module (`<Name>UI`) with previews and screenshot tests:

- Colors by meaning: on the Mac, on the drive, checked, in progress, warning, error. All in light and dark.
- System typography, consistent spacing and SF Symbols icons.
- Components: app row, status badge, step progress, storage gauge, button hierarchy, confirmation dialog templates,
  empty state, notification message.
- Accessibility (VoiceOver, keyboard navigation, contrast) and French localization.
- App icon and visual identity, shared with the landing page.

**New structure:**

- A single library: each app has a state (on the Mac, on the drive, both, in progress), with filters.
- A page per app: space on the drive, in the cache and in local writes, last check, launcher, cache rule, visible
  actions.
- A Storage view: the cache app by app, with "Free up" and each app's limit.
- An activity center: long tasks with the time left, and a macOS notification when they finish.
- A guided first run: choice of provider, keys, connection test, then the first app to move.
- An improved menu bar and error messages that say what to do.

**Method:** every design system and UI/UX item is first delivered as a Claude artifact (audit, tokens, component
gallery, mockups), then 3 to 5 user tests run on those artifacts before coding. The phase 3 screens are designed now so
the interface is not redone twice. At the end, the landing page gets screenshots and a video of the new interface.

## Phase 3 — Smart per-app cache (M)

- A cache limit per app.
- After each session, shrink the cache to what the app actually read.
- An option to keep an app entirely on the Mac.
- Better prefetch of what an app reads at startup.
- Statistics: launch time, data downloaded.

## Phase 4 — Native engine, without rclone or bash (L, the riskiest)

- Rewrite the engine in Swift, keeping the command-line tool.
- An FSKit file system that reads bands from S3 directly and manages its own cache, modeled on Open Drive.
- First, a prototype to clear three doubts:
  - Does `hdiutil` accept opening an image stored on an FSKit volume?
  - Is performance good enough on LoL?
  - Is FSKit stable enough? Found so far (#36): a file system that is not on a disk needs FSKit 2 (macOS 26), and
    any FSKit module needs a paid Apple Developer team to be signed.
- Keep rclone as a fallback during the transition.

## Phase 5 — Updates and multiple Macs (M)

- Image versions, with rollback after a failed update.
- Content-addressed bands, so what did not change between two versions is not stored twice.
- Several Macs on the same bucket, with a lock so only one writes at a time.
- Detection of launcher updates (a Riot patch, for example), offering an "Update" session.

## Phase 6 — Ecosystem (ongoing)

- A compatibility list per launcher and per game: Steam, Battle.net, Epic, Riot, JetBrains.
- Guides for Backblaze B2, Wasabi, Scaleway, self-hosted MinIO and a NAS.
- A storage cost estimate.
- The landing page becomes a documentation site (guides, compatibility, changelog).

## Versions

| Version | Content                                                   |
| ------- | --------------------------------------------------------- |
| 0.1     | Current version, personal use                             |
| 0.2     | Phases 0 and 1: public repo, landing page, first test release |
| 0.3     | Phase 2: new interface                                    |
| 0.4     | Phase 3: smart cache                                      |
| 1.0     | Phase 4: native engine                                    |
| 1.x     | Phases 5 and 6                                            |

## Decisions

- **Audience** (2026-12-03): gamers first. Games take tens of GB on small Mac SSDs; the interface is a game library and
  the landing page talks about games. The engine stays generic, so IDEs and other big apps keep working.
- **Minimum macOS version** (2026-12-03): macOS 15, what the app declares and CI tests. Phase 4 raises it to 26 for
  FSKit: macOS 15.4 only mounts block devices, and reading bands from S3 needs the URL resources of macOS 26 (#36).
- **License** (2026-12-03): MIT.
