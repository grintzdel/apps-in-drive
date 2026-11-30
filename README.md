# apps-in-drive

Run macOS apps whose files stay on a drive: iCloud Drive, or any storage rclone can mount (Cloudflare R2 for example). Only the part of the app that is actually read gets downloaded to the Mac.

## How it works

Two kinds of drive:

- **iCloud Drive** (default): the `apps-in-drive` folder in iCloud Drive, managed by macOS.
- **rclone remote** (`apps-in-drive use r2:apps-in-drive`): `apps-in-drive` mounts the remote in `~/Library/Application Support/apps-in-drive/drive` with `rclone nfsmount`, and keeps the bands it reads in a bounded local cache (`APPS_IN_DRIVE_CACHE_MAX`, 20 GB by default). The least recently read bands leave the cache when it is full, and `evict` empties it for one app. Throughput and freed space are predictable, unlike iCloud (see Limits).

```
iCloud Drive/apps-in-drive/<name>/
├── image/              disk image (sparsebundle) split into 8 MB bands
│   └── bands/0 1 2 …   each band is an iCloud file, downloaded only when read
├── apps-in-drive.conf       app name, bundle id, version
└── startup-bands       bands read at startup, prefetched in parallel on later launches

~/Library/Application Support/apps-in-drive/
├── drive/              rclone remote mount (rclone drive only)
├── cache/              bands read, capped at APPS_IN_DRIVE_CACHE_MAX (rclone drive only)
├── mnt/<name>/         image mount point
├── shadows/<name>.shadow  writes made by the app: they stay on the Mac, the image on the drive is never modified
└── state/<name>.verified  the app has already been checked by macOS on this Mac
```

- **Disk image**: the app keeps its symbolic links, execute permissions, extended attributes and therefore its signature, which an iCloud folder does not preserve.
- **Plain folder, not a `.sparsebundle` package**: iCloud uploads a package in one piece (4 GB at once). In a plain folder, each band is an independent file that iCloud uploads, removes from the Mac and downloads again on its own.
- **Shadow file**: the app can write into its own folder (caches, updates) without triggering a sync or a conflict.

## Launches

- **First launch on a Mac**: macOS checks the app's signature and reads all of its files to do so. `apps-in-drive` therefore downloads the whole image in parallel before launching the app. This happens again after an update (`mount --writable`).
- **Later launches**: `apps-in-drive` prefetches in parallel the bands read during previous sessions, then launches the app. Bands read are found through their access date on iCloud (reset before each mount), and on rclone as the ones that entered the cache during the session.

Measurements with GoLand (3.9 GB, 498 bands), cold, meaning with 0 bytes on the Mac at the start:

| Launch | Bands downloaded | App ready |
|---|---|---|
| 1st, one band at a time, macOS check | 496 | ~9 min |
| 2nd, one band at a time | 298 (2.4 GB) | ~5 min 30 |
| with parallel prefetch (16) | 298 (2.4 GB) | **~35 s** |

Same measurements on Cloudflare R2, connection measured at 161 Mbit/s (≈ 20 MB/s) by `networkQuality`. Downloads run at the speed of the connection. Uploading the image with `pack` took 127 s.

| Launch | Downloaded | App ready |
|---|---|---|
| 1st, macOS check (full image in parallel) | 3.9 GB in 263 s | ~285 s |
| 2nd, empty cache, no startup list | ~1.4 GB as needed | ~2 min |
| empty cache, parallel prefetch (16) | 2.0 GB in 108 s | ~150 s |
| cache already filled (usual case) | nothing | ~25 s |

On R2 there is no need to run `evict` after each session: the cache is capped and keeps recently used apps.

## Usage

```bash
bin/apps-in-drive use r2:apps-in-drive                  # once: apps on R2 ("use icloud" to go back)
bin/apps-in-drive pack ~/Applications/GoLand.app   # creates the image on the drive (the original is not touched)
bin/apps-in-drive evict goland                     # frees local space (iCloud: once the upload is done)
bin/apps-in-drive run goland                       # mounts the image and launches the app
bin/apps-in-drive eject goland --evict             # unmounts, records the bands read, frees local space
bin/apps-in-drive run goland --evict               # launches, waits for the app to quit, then unmounts and frees space
bin/apps-in-drive status goland
bin/apps-in-drive list
```

After the first successful `evict`, the original can be deleted by hand to get the space back.

For an app that other software looks for at a specific place (League of Legends and the Riot client, for example), rename the original, then:

```bash
bin/apps-in-drive link lol "/Applications/League of Legends.app"   # link to the mounted image
```

The link leads nowhere while the image is not mounted: launch the app with `apps-in-drive run`, not directly.

Other commands:
- `prefetch <name>` downloads the whole image, for offline use.
- `evict <name> --no-release` removes the bands from the Mac without restarting the iCloud Drive processes (see Limits).
- `mount <name> --writable` writes directly into the image on the drive, to apply an app update. Only the modified bands are uploaded again. If writes remain in the shadow file, add `--discard-shadow`: they will be dropped.
- `migrate` finishes moving the data of an older version to the current names. It runs on its own with every command; run it by hand only when a command asks you to eject your apps first.

Variables: `APPS_IN_DRIVE_ROOT` (folder on the drive), `APPS_IN_DRIVE_HOME` (local data), `APPS_IN_DRIVE_PARALLEL` (simultaneous downloads, 16 by default).

## Limits

- `pack` temporarily needs as much free space as the size of the app.
- Without a connection, only the bands already on the Mac can be read. To go offline, run `prefetch` first.
- iCloud takes about 1 s per band when the app requests them one by one. Parallel prefetch makes a cold launch acceptable when iCloud keeps up: 2.4 GB in 33 s one morning, but 18 min the afternoon of the same day, on a 343 Mbit/s connection.
- On macOS 27, a file removed from the Mac by iCloud (`brctl evict`) keeps taking disk space. The space comes back when the Mac restarts, or after restarting the `bird`, `fileproviderd` and `cloudd` processes — which `evict` does — sometimes only a few minutes later.
- iCloud may remove prefetched bands by itself during a session: they are downloaded again when read.
- rclone drive: `rclone` must be installed (`brew install rclone`) and the remote configured (`rclone config`). The remote is mounted by the first command and stays mounted. For an app larger than the cache (LoL: 39 GB), the full download of the first launch exceeds `APPS_IN_DRIVE_CACHE_MAX`: the oldest bands leave the cache and may be downloaded again during the macOS check.
- Direct access to iCloud by rclone (without the macOS client) has been refused by Apple since late 2025 (error 400 at login).
- Apps with anti-cheat, or that check their install path, may refuse to run from a mounted image.

## Tests

```bash
test/smoke.sh          # drive as a plain folder, like iCloud
test/smoke.sh rclone   # rclone drive, on a temporary local remote
```

The test creates a fake signed app and checks: the round trip through the image (signature, symbolic links, extended attributes, content), the isolation of writes in the shadow file, `--writable` mode and the list of startup bands. With `rclone`, it also checks the upload, the cache (full first launch, then only the startup bands) and `evict`. It runs in a temporary folder, without iCloud or R2. On iCloud, `evict` and `prefetch` are checked by hand.
