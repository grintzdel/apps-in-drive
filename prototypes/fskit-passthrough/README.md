# FSKit passthrough prototype (#36)

A read-only FSKit module that shows a local folder as a volume, to answer the three questions of #36 before the
engine is rewritten: does `hdiutil` attach an image stored on an FSKit volume, how fast is it, is FSKit stable enough.

```bash
prototypes/fskit-passthrough/build.sh --install   # into ~/Applications/FSKitProbe.app
```

Then turn on "Apps in Drive passthrough" in System Settings → General → Login Items & Extensions → File System
Extensions, and run `prototypes/fskit-passthrough/test.sh` (a 2 GB test image) or `test.sh <app folder on the drive>`.

The module carries `com.apple.developer.fskit.fsmodule`, a restricted entitlement: macOS refuses to run it when it is
ad-hoc signed. Build it with `APPS_IN_DRIVE_SIGN_IDENTITY` set to an Apple Development or Developer ID identity and
`PROVISIONING_PROFILE` pointing to a profile that grants the FSKit Module capability for
`io.apps-in-drive.fskitprobe.passthrough`.
