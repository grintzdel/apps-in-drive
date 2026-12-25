# apps-in-drive

Run macOS apps whose files stay on a drive: Cloudflare R2, another S3 storage, any storage rclone can mount, or iCloud
Drive. Only the part of the app that is actually read gets downloaded to the Mac.

It has two parts:

- **Apps in Drive**, a Mac app (`macos/`): moves your apps to the drive, launches them, frees up space, and sets up
  the drive.
- **`apps-in-drive`**, the command-line engine (`bin/apps-in-drive`) that does the work. The app runs it for every
  action; you can also use it on its own.

## Install

Requires macOS 15 or later.

```bash
brew install rclone              # not needed for iCloud Drive
macos/build.sh --install         # builds "Apps in Drive" into ~/Applications
```

Launch Apps in Drive from `~/Applications`. On first launch, open **Drive settings** and choose where the apps go:

| Drive | What you need |
|---|---|
| Cloudflare R2 (recommended) | An R2 bucket and an access key. The settings include a 10-minute guide. Storage is about $0.015 per GB per month after the first 10 GB, and downloads are free. |
| Other S3 storage | Its address (endpoint), region, bucket and an access key: Backblaze B2, Wasabi, Scaleway, AWS, MinIO… See [docs/providers.md](docs/providers.md). |
| Existing rclone remote | A remote set up with `rclone config`: Google Drive, Dropbox, OneDrive, SFTP, a NAS… |
| iCloud Drive | Nothing, but throughput and freed space are unpredictable (see Limits). |

Access keys go to the macOS keychain, never to a file. "Save and test" checks that the drive can be read and written.
For an existing rclone remote that points to an S3 or R2 bucket, "Move the keys to the keychain" takes the keys out of
`rclone.conf`. See [SECURITY.md](SECURITY.md) for where everything is kept and what the checks cover.

## Using the app

- The bar at the top shows the drive, what it holds, the local cache and the free space. On Cloudflare R2, Backblaze
  B2, Wasabi and Amazon S3 (an S3 drive or an rclone remote pointing to one), it also estimates the monthly storage
  bill of the apps and their previous versions, from list prices of December 2026 (R2 $0.015/GB after 10 GB free, B2
  $6.95/TB, Wasabi $7.99/TB with 1 TB minimum, S3 Standard $0.023/GB). Requests, taxes and regional prices are left
  out: check the provider's own pricing page before relying on it.
- **On this Mac** lists the installed apps, largest first. **Move to drive** copies an app into an image, checks the
  copy, uploads it and checks the uploaded image. The app stays installed: once it is on the drive, **Uninstall** puts
  it in the Trash and can leave a link where other software expects it.
- **On the drive** lists the apps on the drive. **Launch** downloads what the app needs and opens it; the image is
  unmounted once the app and its launcher quit. The **…** menu has the other actions: check the image, update the app,
  roll it back to the version before its last update, eject, free up space, keep the whole app on this Mac, and choose
  another app to open it (the Riot Client for League of Legends).
- Opening that other app yourself (the Riot Client from the Dock) mounts the app it opens while Apps in Drive runs, and
  unmounts it once both quit.
- The menu bar icon launches any app on the drive.

## How it works

```
<drive>/<name>/
├── image/              disk image (sparsebundle) split into 8 MB bands
│   └── bands/0 1 2 …   each band is a separate file, downloaded only when read
├── image.md5           checksum of every band
├── previous/           the version before the last update, to roll back to (see Versions and rollback)
│   ├── image/          only the bands that update changed or removed, and the small files of the image
│   └── image.md5       checksum of every band of that version
├── apps-in-drive.conf  app name, bundle id, version, launcher
├── startup-bands       bands read in the last sessions, prefetched in parallel at the next launch
├── launch-bands        the part of them read while the app was launching, which holds up the launch
└── *.ages              for each band of those lists, how many sessions in a row the app went without reading it

~/Library/Application Support/apps-in-drive/
├── drive.conf          drive settings (no keys)
├── drive/              rclone remote mount (rclone drives only)
├── cache/              bands read (rclone drives only)
├── drives/<drive>/     other drives: their own drive.conf, drive/ and cache/
├── mnt/<name>/         image mount point
├── shadows/<name>.shadow  writes made by the app: they stay on the Mac, the image on the drive is never modified
└── state/              per-app state: checked on this Mac, last image check, link, cache rule and limit, sessions,
                        image version this Mac last used
```

- **Disk image**: the app keeps its symbolic links, execute permissions, extended attributes and therefore its
  signature, which a synced folder does not preserve.
- **Plain folder, not a `.sparsebundle` package**: iCloud uploads a package in one piece. In a plain folder, each band
  is an independent file that is uploaded, removed from the Mac and downloaded again on its own.
- **Shadow file**: the app can write into its own folder (caches, updates) without modifying the image on the drive.
- **rclone drives** are served by `rclone serve nfs` and mounted in `~/Library/Application Support/apps-in-drive/drive`,
  with a bounded local cache (20 GB by default, set in the settings or with `APPS_IN_DRIVE_CACHE_MAX`). The server
  answers one request at a time per connection, so downloads go through extra read-only mounts of the same server
  (`lanes/1` to `lanes/16`): a slow band no longer holds up the others, nor the reads of the app in use.

### Launches

- **First launch on a Mac**: macOS checks the app's signature and reads all of its files to do so. The whole image is
  therefore downloaded in parallel before the app opens. This happens again after an update made on another Mac (see
  Several Macs); the Mac that made the update already holds what changed. On rclone drives the download stops at what
  the cache can hold (the app's cache limit, or the drive cache), startup bands first: the rest downloads as macOS
  reads it, since bands downloaded beyond the cache would leave it before macOS gets to them.
- **Later launches**: the bands read during earlier sessions are prefetched in parallel, then the app opens. Once a
  session launched with `run --wait` (the app's Launch button) has learned which of them the app reads while it
  launches, only those are prefetched before it opens; the others download in the background once its launch reads
  settle (no new band read for 10 s, `APPS_IN_DRIVE_LAUNCH_QUIET`, or 120 s after it started,
  `APPS_IN_DRIVE_LAUNCH_MAX`), before the app usually needs them. A game no longer waits for its match files to open.
- **End of a session** (`run --wait`, the app's Launch button, `--update`): the session lasts while a process runs
  whose executable is in the launcher, in the image or behind its link, including processes started or relaunched
  later (the Riot Client relaunches itself, then starts League of Legends from the image). The image is unmounted 5 s
  after the last one quits. A process that only names a file of the image in its arguments does not count.

### The cache on rclone drives

- After each session, the cache keeps only the bands the app read: its startup list. Bands read for the macOS check
  of the first launch leave the cache when the app quits, so the next session learns what the app really reads.
- The startup list and the launch list hold what the app read in its last 5 sessions: a band the app goes 5 sessions
  in a row without reading leaves the list, and then the cache. A session that reads a whole app once (a launcher
  checking every file of a game) only keeps it on the Mac for those 5 sessions.
- A session learns the bands it reads even when they were already in the cache, from the access time rclone keeps for
  each band. The Mac's NFS client answers a second read of a band from its own memory without asking rclone, so bands
  the drive already served since it started (a `prefetch`, a deep `verify`, a session that kept the whole app) stay in
  the cache until a session after the next drive stop shows whether the app reads them.
- Removing bands from the cache needs the drive unmounted for a moment. While other apps are open, or another command
  uses the drive (a move, a check), it waits until they are done.
- **Keep the whole app on this Mac** (`set <name> cache all`) downloads the whole app at each launch if needed and
  never shrinks it. The drive-wide cache limit still applies: the download stops at what the drive cache holds.
- **Cache limit** (`set <name> cache-limit 2G`, `none` to remove it; sizes in K, M, G or T, such as `500M` or
  `1.5G`) caps what one app keeps on this Mac. Each time its cache shrinks (after a session, after `prefetch`), the
  cache keeps the bands the app reads while it launches first, then its other startup bands, then its other bands,
  each most recently read first, and drops the rest once the limit is reached. A lower limit applies at once when no
  app is open, and otherwise when the app is ejected or the other apps are done. A launch, and the download that
  follows it in the background, only bring back the startup bands that fit under the limit, launch bands first: the
  others download when the app reads them.
  An app kept whole ignores its limit until it goes back to `set <name> cache read`. The limit is per Mac and only on
  rclone drives: on iCloud Drive, macOS decides which bands stay on the Mac, and the space of bands removed with
  `brctl evict` only comes back once the iCloud Drive processes restart.
- **Free up space** (`evict`) empties the cache of one app.

### Several Macs

Several Macs can use the same drive. The image, its fingerprint and the startup list are shared; the cache, the local
writes (shadow) and the session history stay on each Mac. Only one Mac writes an app at a time (see the write lock
under Command line).

After an update session on one Mac, the cache and the local writes of the other Macs were made against the old image:
old bands mixed with new ones, or old local writes attached to the new image, can corrupt what the app sees, and an
update session on top of them could damage the image on the drive. So each Mac remembers the image version its cache
and local writes were made against (`state/<name>.image-version`): a hash of the fingerprint `image.md5`, which every
update session, `pack` and `verify --deep` write again. At each mount, `prefetch` and `verify --deep`, the engine reads
the fingerprint from the drive, on rclone drives straight from the remote rather than through the mount, which can be
30 s behind. That is one small read per launch. When the version changed since this Mac last used the app:

- The local writes of this Mac are deleted, and the launch says so. They only fit the old image; keeping them aside
  would only take disk space.
- The launch counts as a first launch: the whole app is downloaded again for the macOS check.
- On rclone drives, the bands of the old image leave the cache first. That needs the drive unmounted for a moment, as
  when the cache shrinks: while other apps from the drive are open on this Mac, or another command uses the drive, the
  launch is refused with a message and works once they are closed. It never waits for them on its own, since the
  other apps may run for hours.
- On iCloud Drive, iCloud replaces the bands itself: only the local writes are dropped. iCloud syncs each band and the
  fingerprint on its own, so a launch right after the update on the other Mac may still see part of the old image:
  wait until iCloud is done.

`status <name>` says when the image changed since this Mac last used it. When the fingerprint cannot be read (drive
unreachable), the check is skipped and everything is kept. An app packed before fingerprints existed has the version
`none` until an update or `verify --deep` writes one, which counts as a change. The first launch with this version of
the engine takes the image on the drive as the one this Mac knows: an update made elsewhere before it goes unnoticed.

### Versions and rollback

Each update session that changes the app keeps the version before it on the drive, in `<name>/previous`, so a failed
update can be undone with `apps-in-drive rollback <name>`, or **Roll back to previous version** in the **…** menu.

- hdiutil rewrites the bands of an image in place, so the bands an update is going to change must be saved before it
  starts. Before mounting the image for writing, the engine copies it: on rclone drives with a copy made by the drive
  itself (on R2 and S3, nothing is downloaded or uploaded: one request per band), on iCloud Drive as an APFS clone in
  a folder on the Mac, which takes no space and is not uploaded.
- When the session ends, the bands whose checksum did not change are deleted from that copy. What stays in `previous/`
  is the bands the update changed or removed, the small files of the image (`Info.plist`, `token`…) and the
  fingerprint of that version (`image.md5`). Bands the update added are not stored: the fingerprint tells rollback to
  remove them. On rclone drives the drive holds a second copy of the image during the session, and only what changed
  after it.
- One previous version is kept per app: the next update session that changes the app replaces it.
- An update session that changes nothing in the app (no file of the volume added, removed or modified, judged from the
  sizes, dates and permissions of its files) leaves no version behind. Mounting an image for writing rewrites a few
  bands of file system bookkeeping: they are put back as they were, so the image and its fingerprint stay identical
  and the other Macs keep their cache.
- `rollback <name>` takes the write lock, refuses while the app is mounted on this Mac or written by another Mac, and
  checks that every band it needs is in the previous version with the right checksum. It then swaps the two versions:
  the saved bands go back into the image, the bands the update added are removed, the fingerprint is restored, and the
  version it replaced becomes the previous version. Running `rollback` again re-applies the update.
- After a rollback, this Mac drops the cache of the app and its local writes, as after another Mac's update; on rclone
  drives the drive stops for a moment, so a rollback is refused while other apps from the drive are open. The other
  Macs see the fingerprint change at their next launch and follow it (see Several Macs). A Mac that never used the
  rolled back version keeps its cache: the image is again, byte for byte, the one it knows.
- `status <name>` shows the size of the previous version.

### Changes made on this Mac

A launcher that updates its game during a normal session (the Riot Client patching League of Legends) writes the
update into this Mac's local writes (the shadow file): this Mac sees the new version, the image on the drive and the
other Macs do not, and an update session would drop it. `apps-in-drive keep-changes <name>`, or **Put them on the
drive…** in the row of an app whose local writes reach 256 MB (also **Put this Mac's changes on the drive…** in the
**…** menu), puts them on the drive without downloading the update again:

- With the app ejected, the image is mounted twice, read-only: with the local writes and without. The files added,
  changed (size, dates, permissions) or removed between the two are listed, and the changed ones are copied aside on
  this Mac, which needs as much free space as they take.
- An update session then writes them into the image: removals first, then the new folders and files, then folder
  permissions. As with any update session, the version before is kept for `rollback`, and the other Macs follow the
  new version at their next launch.
- The local writes are deleted once the session ends: they are in the image now. With nothing changed, the image is
  left as it was.
- It is refused while the app is mounted, while another Mac holds its write lock, and after another Mac updated or
  rolled back the app: the local writes were made against an older image.

### Removing an app from the drive

`apps-in-drive remove <name>` deletes the app from the drive for every Mac: its image, its previous version and its
startup lists. It takes the write lock first, so it is refused while the app is open on this Mac or another Mac writes
it; on rclone drives the drive stops for a moment, so it is also refused while other apps from the drive are open. This
Mac then drops the app's cache, local writes, link and records. Other Macs stop listing it at once; their own records
of it stay until they are cleaned up. The installed copy, if any, is not touched.

### Session statistics

Each session (from `run` or `mount` to `eject`) adds one line to `state/<name>.sessions` on this Mac, which keeps the
last 100. The app shows the last launch in the row of each app; `apps-in-drive stats <name>` shows them all. The
fields, separated by tabs:

| Field | Meaning |
|---|---|
| start | when the session started (`run` or `mount` called), UTC, `2026-12-02T14:03:12Z` |
| kind | `first` (first launch on this Mac or after another Mac's update: the whole app is downloaded for the macOS check), `normal`, `writable` (update session) or `prefetch` |
| mount | seconds from the start until the image is mounted, startup prefetch included |
| launch | seconds from the start of `run` until the app runs: with `--wait` (the app), until a process runs from its `Contents/MacOS`; without, until `open` returns. Empty for `mount` alone, or when no such process was seen before the app quit |
| duration | seconds from the start until the image is unmounted |
| downloaded | KB of the app's bands downloaded to this Mac during the session |

`prefetch` adds a line of its own (kind `prefetch`, no mount or launch time) when it downloads something while the
app is not mounted. What the downloaded amount counts:

- On rclone drives, the growth of each band of the app in the cache, in disk blocks, between the start of the session
  and the unmount, before the cache shrinks. It counts the startup prefetch, the bands the app read and the full
  download of a first launch. It does not count a band rclone removed from the cache during the session to stay under
  the drive-wide cache size, nor a band downloaded a second time after such a removal (large apps), nor the small
  files next to the image. A band already in the cache counts for nothing, even when the app reads it again.
- On iCloud Drive, the growth of each band on the Mac in disk blocks, measured the same way. A band iCloud removes from
  the Mac during the session is not counted.
- In an update session, data the update writes into bands also counts as downloaded.

### Measurements

GoLand (3.9 GB, 498 bands), cold, meaning with 0 bytes on the Mac at the start, on iCloud Drive:

| Launch | Bands downloaded | App ready |
|---|---|---|
| 1st, one band at a time, macOS check | 496 | ~9 min |
| 2nd, one band at a time | 298 (2.4 GB) | ~5 min 30 |
| with parallel prefetch (16) | 298 (2.4 GB) | **~35 s** |

Same app on Cloudflare R2, connection measured at 161 Mbit/s (≈ 20 MB/s) by `networkQuality`. Downloads run at the
speed of the connection. Uploading the image with `pack` took 127 s.

| Launch | Downloaded | App ready |
|---|---|---|
| 1st, macOS check (full image in parallel) | 3.9 GB in 263 s | ~285 s |
| 2nd, empty cache, no startup list | ~1.4 GB as needed | ~2 min |
| empty cache, parallel prefetch (16) | 2.0 GB in 108 s | ~150 s |
| cache already filled (usual case) | nothing | ~25 s |

## Command line

```bash
bin/apps-in-drive use r2:apps-in-drive             # an rclone remote as the drive ("use icloud" to go back)
bin/apps-in-drive check                            # checks that the drive can be read and written, and says why not
bin/apps-in-drive check --speed                    # same, and times an 8 MB upload and download from this Mac
bin/apps-in-drive pack ~/Applications/GoLand.app   # creates the image on the drive (the original is not touched)
bin/apps-in-drive run goland                       # mounts the image and launches the app
bin/apps-in-drive run goland --wait                # same, then unmounts once the app and its launcher quit
bin/apps-in-drive run lol --attach                 # the launcher is already open: mounts, unmounts once both quit
bin/apps-in-drive run goland --update              # update session: the app updates itself into the image
bin/apps-in-drive rollback goland                  # back to the version before the last update (again: undo it)
bin/apps-in-drive keep-changes lol                 # put what the launcher patched on this Mac on the drive
bin/apps-in-drive eject goland                     # unmounts, records the bands read, shrinks the cache
bin/apps-in-drive evict goland                     # frees local space
bin/apps-in-drive remove goland                    # deletes it from the drive, for every Mac
bin/apps-in-drive status goland
bin/apps-in-drive stats goland                     # sessions on this Mac: launch time, data downloaded
bin/apps-in-drive list
```

R2 and S3 drives set up in the app are stored in `drive.conf` (`provider=r2|s3`, `endpoint`, `region`, `bucket`);
the engine reads their keys from the keychain (service `apps-in-drive`) or from `APPS_IN_DRIVE_ACCESS_KEY_ID` and
`APPS_IN_DRIVE_SECRET_ACCESS_KEY`.

For an app that other software looks for at a specific place (League of Legends and the Riot client, for example),
rename the original, then:

```bash
bin/apps-in-drive link lol "/Applications/League of Legends.app"   # link to the mounted image
bin/apps-in-drive set lol launch "/Applications/Riot Client.app"   # open the launcher instead of the app
```

The link leads nowhere while the image is not mounted: launch the app with `apps-in-drive run` or from the app. While
the app runs, it also mounts the image when the launcher is opened directly (`apps-in-drive run lol --attach`).

Other commands:

- `verify <name>` checks the image on the drive against its checksums. `verify <name> --deep` downloads the whole
  image and checks the app's signature; for an app that modifies itself and so has an invalid signature, it compares
  every file with the installed copy instead (`--against <App.app>`, or found in /Applications and ~/Applications).
- `set <name> cache all | read` keeps the whole app on this Mac, or only what it reads (the default).
- `set <name> cache-limit <size | none>` keeps at most that much of the app in the cache on this Mac (rclone drives).
- `prefetch <name>` downloads the whole image, for offline use, or as much of it as the cache holds (startup bands first).
- `stats <name>` shows the sessions of the app on this Mac, newest first, with a summary: number of sessions, average
  launch time, data downloaded in all. `stats <name> --porcelain` prints the raw history (see Session statistics).
- `run <name> --update` (or `mount <name> --writable`) writes directly into the image on the drive, to apply an app
  update. Only the modified bands are uploaded again. If writes remain in the shadow file, `mount` needs
  `--discard-shadow`: they will be dropped.
  Only one Mac writes an app at a time: the session takes a write lock in the app folder on the drive
  (`write.lock`: Mac name, start, last refresh every minute), and another Mac that tries to write gets an error naming
  the Mac that holds it. Read-only launches stay allowed meanwhile. `pack`, `set <name> launch` and `verify --deep`
  take the same lock for their few writes.
- `rollback <name>` puts back the version kept before the last update session that changed the app, and keeps the
  version it replaced, so a second `rollback` re-applies the update (see Versions and rollback). It takes the write
  lock and refuses while the app is mounted on this Mac.
- `unlock <name>` removes a write lock left by a Mac that is off or crashed, once it has not been refreshed for 15 min.
  A lock is never removed on its own.
- `evict <name> --no-release` (iCloud) removes the bands from the Mac without restarting the iCloud Drive processes.
- `check --porcelain` prints one line for the app: the kind (`ok`, `readonly`, `keys` refused, `nokeys` on this Mac,
  `nobucket`, `unreachable`, `offline`, `error`), the time the listing took in ms, the number of apps, rclone's last
  error line, and the folders on the drive that hold no app (such as the copy a stopped move left), comma-separated.
- `stop` unmounts the rclone drives.
- Several drives: `--drive <drive> use <remote:path>` adds a drive next to the main one, and `--drive <drive>` before
  any command runs it on that drive. A command on an app finds the app's drive on its own, so only `pack`, `list`,
  `check` and `use` need the option. App names are unique across drives. `drives` lists the drives (a `name=` line in a
  drive's `drive.conf` gives the name the app shows), and `drives remove <drive>` forgets one on this Mac; what it stores is not touched. A drive that holds apps needs
  `--keep-apps` (this Mac forgets them too, and they stay on the drive) or `--delete-apps` (they are deleted from the
  drive, for every Mac); neither runs while one of its apps is open. The app also offers to move them to another drive
  first. If a move stops half-way (a quit, a crash), the app shows it at the next launch, to try again or drop the copy.
  `move <name> --to <drive>` copies an app to another drive through this Mac, checks the copy against the image's
  checksums, switches the app to it, then removes the old copy. Until the check passes the app stays where it was; if
  a step stops, running the same command again resumes it; `move <name> --cancel` drops a move that stopped before the
  switch, with its copy. The app must be ejected, and what this Mac kept of it is downloaded again from the new drive.
  An R2 or S3 drive other than the main one keeps its keys in the keychain under `<drive>/access_key_id` and
  `<drive>/secret_access_key`, or in `APPS_IN_DRIVE_<DRIVE>_ACCESS_KEY_ID` and `APPS_IN_DRIVE_<DRIVE>_SECRET_ACCESS_KEY`.
- `migrate` finishes moving the data of an older version (AppDrive) to the current names. It runs on its own with
  every command; run it by hand only when a command asks you to eject your apps first.

Variables: `APPS_IN_DRIVE_REMOTE` (rclone remote, overrides the main drive's `drive.conf`), `APPS_IN_DRIVE_ROOT`
(iCloud folder), `APPS_IN_DRIVE_DRIVE` (same as `--drive`),
`APPS_IN_DRIVE_HOME` (local data), `APPS_IN_DRIVE_PARALLEL` (simultaneous downloads, 16 by default),
`APPS_IN_DRIVE_CACHE_MAX` (rclone cache size), `APPS_IN_DRIVE_APP_FOLDERS` (where `verify --deep` looks for installed
copies), `APPS_IN_DRIVE_OFFLINE_WAIT` (how long an upload, a move between drives, a whole-app download or the
background download after a launch waits for a drive that stopped answering before it gives up, 3600 s by default)
and `APPS_IN_DRIVE_RETRY_EVERY` (how often it asks the drive meanwhile, 10 s).

## Limits

- `pack` temporarily needs as much free space as the size of the app.
- When the drive stops answering during an upload, a move between drives, a whole-app download or the background
  download after a launch, the transfer pauses and resumes by itself once the drive answers again, for up to an hour.
  An upload that gave up keeps its image on the Mac and the app's write lock: running `pack` again uploads what is
  left. A background download that gave up leaves the app open; what it did not get downloads as the app reads it.
- Without a connection, only the bands already on the Mac can be read. To go offline, keep the whole app on the Mac:
  `prefetch` alone lasts until a later session shrinks the cache.
- A session that starts while the drive still holds bands it served earlier cannot tell whether the app reads them:
  it keeps them, stops the drive, and the session after that learns and shrinks.
- rclone drives: the drive is mounted by the first command and stays mounted, apart from a short stop after a session
  to shrink the cache. For an app larger than the cache (League of Legends: 39 GB), the first launch downloads only
  what the cache holds, startup bands first: macOS reads the rest one band at a time during its check, which is
  slower than the parallel download.
- iCloud takes about 1 s per band when the app requests them one by one. Parallel prefetch makes a cold launch
  acceptable when iCloud keeps up: 2.4 GB in 33 s one morning, but 18 min the afternoon of the same day, on a
  343 Mbit/s connection.
- On macOS 27, a file removed from the Mac by iCloud (`brctl evict`) keeps taking disk space. The space comes back when
  the Mac restarts, or after restarting the `bird`, `fileproviderd` and `cloudd` processes — which `evict` does —
  sometimes only a few minutes later. iCloud may also remove prefetched bands by itself during a session.
- Direct access to iCloud by rclone (without the macOS client) has been refused by Apple since late 2025.
- The write lock is not atomic: the drive offers no create-if-absent. A Mac writes the lock, waits 2 s and reads it
  back; when two Macs take it at the same moment, the one whose lock was overwritten sees it and gives up. Both can
  still write if the second lock takes more than 2 s to land after the first Mac read the drive. On an iCloud folder
  the lock only reaches the other Mac once iCloud syncs it, so the window is as long as the sync delay.
- An update session cut short (crash, power loss, `unlock` of an abandoned lock) leaves the fingerprint of the old
  image, so the other Macs do not see the change: `verify <name>` reports the mismatch, and `verify <name> --deep`
  records the fingerprint of the image as it is, which the other Macs then see as an update.
- On an rclone remote that cannot copy files by itself (SFTP, crypt…), the copy made before an update session
  downloads and uploads the whole image.
- An update session cut short leaves its copy of the image (`<name>/previous.new` on rclone drives,
  `staging/<name>.previous` on the Mac otherwise) until the next update session replaces it. The version kept by the
  update before no longer matches the image: `rollback` refuses it when a band it needs is missing.
- A rollback, like an update, cannot see a read-only launch on another Mac, and a rollback cut short leaves the image
  half rolled back: `verify <name>` reports it.
- Apps with anti-cheat, or that check their install path, may refuse to run from a mounted image. What has been
  tried so far, launcher by launcher: [docs/compatibility.md](docs/compatibility.md).
- Run the app from `~/Applications`: launched from `~/Desktop` or `~/Documents`, every action hangs because macOS
  blocks the engine script.

## Tests

```bash
test/smoke.sh          # engine, drive as a plain folder, like iCloud
test/smoke.sh rclone   # engine, rclone drive on a temporary local remote
(cd macos && swift test)
```

The smoke test creates a fake signed app and checks the round trip through the image (signature, symbolic links,
extended attributes, content), the isolation of writes in the shadow file, update sessions, the startup list, the
checks, and on rclone the upload, the cache and its shrinking. It runs in a temporary folder, without iCloud or a real
bucket. The same tests run on GitHub Actions for every change. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Languages

The app is in English and French. Its strings live in `macos/Sources/AppsInDrive/Resources/Localizable.xcstrings`.
After adding or changing a string in the app, run `macos/strings.sh`: it builds the app and brings the catalog in step
with the strings the compiler finds. Then give each new string its French. A test fails while a string has no French
or its French loses a placeholder, and CI fails while the catalog and the code differ. The command line stays in
English.

## App icon

`macos/icon/AppIcon.icns` is built from the two drawings in `macos/icon/draw.mjs`: the 1024 master, and a simplified
master for 16 and 32 px. After changing a drawing, run `macos/icon/render.sh`, which needs Node and Google Chrome (it
renders headless) and writes a new `AppIcon.icns`. `build.sh` only copies that file, so building needs neither. The
same script writes the landing page's `site/icon.svg` and `site/favicon.svg`, so commit them with the `.icns`.

## Roadmap

See [ROADMAP.md](ROADMAP.md) and the [issues](https://github.com/grintzdel/apps-in-drive/issues).

## License

[MIT](LICENSE).
