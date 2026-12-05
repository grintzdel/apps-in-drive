# Compatibility

What has been tried, with which launcher, and what it needs. Apps in Drive moves `.app` bundles: games that a launcher
keeps outside `/Applications` (Steam libraries, for example) are out of reach until the launcher can be pointed at a
folder inside an image.

To add an entry, open an issue with the app, its version, the launcher, the drive (R2, iCloud…) and what happened.

## Tested

| App | Launcher | Drive | Result | What it needs |
|---|---|---|---|---|
| GoLand (JetBrains), 3.9 GB | none (opened directly) | Cloudflare R2, iCloud Drive | Works | Nothing. First launch on a Mac ~285 s on R2 (macOS checks the whole app), later launches ~25 s with a warm cache. |
| League of Legends, 39.5 GB | Riot Client | Cloudflare R2 | Works | Set the Riot Client as the app that opens it (**Choose the app that opens it…**, or `set lol launch <path of the Riot Client app>`; its name depends on the language of macOS, "Client Riot" in French) and link the app to `/Applications/League of Legends.app`. The Riot Client relaunches itself right after it starts: the session follows it and stays open while it or the game runs. |
| Teamfight Tactics, 11 GB | Riot Client | Cloudflare R2 | Packed, not launched from the drive yet | Same setup as League of Legends. |

### League of Legends patches

The Riot Client patches the game when it starts. During a normal session the patch lands in the local writes of this
Mac only: the Riot Client then shows the new version on this Mac, while other Macs still have the old one and ask to
patch again. Two ways to put the patch on the drive:

- **Put them on the drive…** in the row of the app (or `apps-in-drive keep-changes lol`), after the session that
  patched: nothing is downloaded again.
- **Update…** (`apps-in-drive run lol --update`) before patching: the Riot Client writes the patch straight into the
  image.

Ejecting the image while the Riot Client still runs (`eject --force`) makes it show **Repair** at the next launch: let
the session end by quitting the Riot Client. When the game quits first, the session waits for the Riot Client
(`eject --wait`, "Waiting for Riot Client to quit" in the app) and ejects the image once it quits.

## Not tested yet

| Launcher | Expected issues |
|---|---|
| Steam | Games live in Steam's own library folder, not in `/Applications`. |
| Battle.net | Same question: where the launcher installs, and whether it accepts a link. |
| Epic Games Launcher | Same question. |
| JetBrains Toolbox | Toolbox updates IDEs in place: an update session, or keep-changes after the update, should cover it. |

Apps with anti-cheat, or that check their own install path, may refuse to run from a mounted image.
