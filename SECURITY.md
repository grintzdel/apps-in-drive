# Security

apps-in-drive runs apps whose files live on a drive you do not fully control. This note says where your keys are,
what someone with access to the drive can do, and what the integrity checks protect against.

## Where the keys are

| Drive | Keys |
| --- | --- |
| iCloud Drive | None: macOS handles the connection with your Apple Account. |
| Cloudflare R2 or another S3 storage, set up in the app | In your login keychain, service `apps-in-drive`, accounts `access_key_id` and `secret_access_key`. |
| Existing rclone remote | Wherever rclone keeps them: `~/.config/rclone/rclone.conf`, in plain text unless you set an rclone configuration password. The app offers to move the keys of an S3 or R2 remote to the keychain. |

- The keys are never written to `drive.conf` or to the drive.
- For R2 and S3 drives, the engine reads the keys from the keychain (or from `APPS_IN_DRIVE_ACCESS_KEY_ID` and
  `APPS_IN_DRIVE_SECRET_ACCESS_KEY`) and passes them to rclone through environment variables. The rclone process that
  keeps the drive mounted holds them in memory. Other processes running as your user can read that environment.
- That rclone process also answers on a local control socket (`rclone.sock` in the data folder, or in `/tmp` when
  that path is too long), used to refresh its view of a folder the engine changed on the drive. Only your user can
  connect to it, and it gives the same access to the drive as the keys.
- Create a key limited to the bucket of apps-in-drive, with the "Object Read & Write" permission only. A key for the
  whole account gives the same access to every other bucket.

## What someone with access to the drive can do

Anyone who has the keys, or access to the bucket or the iCloud folder, can:

- **Read** every app stored there, including anything an app wrote into its own bundle during an update session.
  Writes made during normal sessions stay on your Mac in the shadow file and are never uploaded.
- **Delete** the images. Keep the original of an app until you no longer need it, or keep a second copy elsewhere.
- **Modify** an image. The next launch then runs the modified code on your Mac, with your user's rights.

That last point is the important one: **the drive is part of what you trust to run code on your Mac**, just like the
place you downloaded the app from.

## How image integrity is checked

- `pack` records the checksum of every band in `image.md5` next to the image, uploads the image, then compares the
  bands on the drive with those checksums before saying the move succeeded.
- `verify <name>` compares the image on the drive with `image.md5` again. An update session rewrites `image.md5`
  after the app has updated itself.
- `verify <name> --deep` downloads the whole image and checks the app's code signature. When an app has an invalid
  signature because it modifies itself, it compares every file, folder, link and permission with the copy installed on
  the Mac instead.
- macOS checks the code signature of the app when it launches.

What these checks do **not** cover:

- `image.md5` is stored on the same drive as the image. Someone who can modify the image can rewrite the checksums
  too, so `verify` detects corruption and incomplete uploads, not tampering.
- `codesign --verify` accepts any valid signature, including an ad-hoc one made by whoever modified the app. It does
  not check that the app is still signed by its original developer. Compare the `Authority` and `TeamIdentifier`
  lines of `codesign -dv` with the original when in doubt.

## Data on the Mac

`~/Library/Application Support/apps-in-drive` holds the cache of bands that were read, the shadow files with what
the apps wrote, and the mounted images. It is not encrypted by apps-in-drive: turn on FileVault.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private vulnerability reporting on the repository (Security tab,
"Report a vulnerability").
