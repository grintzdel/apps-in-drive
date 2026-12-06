# FSKit passthrough prototype (#36)

A read-only FSKit module that shows a local folder as a volume, to answer the three questions of #36 before the
engine is rewritten: does `hdiutil` attach an image stored on an FSKit volume, how fast is it, is FSKit stable enough.

```bash
prototypes/fskit-passthrough/build.sh --install   # into ~/Applications/FSKitProbe.app
```

Then turn on "Apps in Drive passthrough" in System Settings → General → Login Items & Extensions → File System
Extensions, and run `prototypes/fskit-passthrough/test.sh` (a 2 GB test image) or `test.sh <app folder on the drive>`.

The module carries `com.apple.developer.fskit.fsmodule`, a restricted entitlement: macOS refuses to run it when it is
ad-hoc signed, and personal (free) teams cannot get a profile for it. With a paid Apple Developer team signed in to
Xcode, build it with automatic signing instead of `build.sh`:

```bash
xcodebuild -project prototypes/fskit-passthrough/FSKitProbe.xcodeproj -scheme FSKitProbe \
  -derivedDataPath prototypes/fskit-passthrough/build/dd -allowProvisioningUpdates FSKIT_TEAM=<team id> build
```
