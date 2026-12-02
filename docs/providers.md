# Storage providers

Apps in Drive works with any storage rclone can mount. Cloudflare R2 is the recommended one: the app has a guide for
it in **Drive settings**, and downloads are free. This page covers the others. Prices are list prices of December
2026; check the provider's own pricing page, they change.

Whatever the provider:

- Make a **private** bucket used only by Apps in Drive (`apps-in-drive` for example).
- Make an access key limited to that bucket, with read and write rights.
- Downloads matter more than storage: each Mac downloads what an app reads at launch, and the whole app on its first
  launch. Prefer a provider whose downloads are free or cheap for your volume.
- Keys typed in **Drive settings** go to the macOS keychain. "Save and test" checks the bucket can be read and written.

## S3-compatible storage

In **Drive settings**, choose **Other S3 storage** and fill in the address (endpoint), the region, the bucket and the
key. The same fields go to `drive.conf` (`provider=s3`, `endpoint=`, `region=`, `bucket=`) for the command line.

| Provider | Address (endpoint) | Region | Notes |
|---|---|---|---|
| Backblaze B2 | `https://s3.<region>.backblazeb2.com` | the region of the bucket, e.g. `eu-central-003` | $6.95/TB per month. The bucket page shows its endpoint. Use an *application key* restricted to the bucket: its keyID is the access key, its applicationKey the secret. |
| Wasabi | `https://s3.<region>.wasabisys.com` | e.g. `eu-central-2` | $7.99/TB per month, billed for at least 1 TB, and each object for at least 90 days: an update session that changes the app bills the replaced bands for the rest of those 90 days. |
| Scaleway Object Storage | `https://s3.<region>.scw.cloud` | `fr-par`, `nl-ams` or `pl-waw` | Make the key in IAM, with an Object Storage policy limited to the project of the bucket. |
| Amazon S3 | `https://s3.<region>.amazonaws.com` | e.g. `eu-west-3` | $0.023/GB per month in Standard, plus downloads: the most expensive option here for apps read at every launch. |
| MinIO (self-hosted) | `http://<host>:9000` | `us-east-1` unless the server sets another | Fast on a local network. Use HTTPS when the server is reached over the internet. |

The summary bar estimates the monthly storage bill for R2, B2, Wasabi and Amazon S3.

## A NAS or another rclone remote

For anything else (a NAS over SFTP or SMB, Google Drive, Dropbox, OneDrive…), set up a remote with `rclone config`,
then choose **Existing rclone remote** in **Drive settings** and give it as `<remote>:<folder>`, for example
`nas:apps-in-drive`. On the command line: `apps-in-drive use nas:apps-in-drive`.

- A NAS reached over SFTP or SMB cannot copy files on its own: the copy kept before each update session goes through
  the Mac, downloading and uploading the whole image (see Limits in the [README](../README.md)).
- Consumer drives (Google Drive, Dropbox, OneDrive) limit how many requests a client makes per second. A launch reads
  hundreds of bands in parallel and may be slowed down or refused. They have not been tested.
- iCloud Drive is supported directly, without rclone, with the limits listed in the README.
