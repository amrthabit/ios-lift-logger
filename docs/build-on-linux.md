# Building an iPhone app on Linux

Apple's toolchain is macOS only. This repo gets around that with three pieces, and each exists for one reason.

- **swiftly** installs the Swift toolchain. Linux has no SwiftUI, so a plain `swift build` fails by design.
- **An iOS SDK for the Swift toolchain**, built by `xtool setup` from an Xcode download. With it,
  `swift build --swift-sdk arm64-apple-ios` type-checks the whole app against the real SwiftUI interfaces. That
  command is the compile check; it takes seconds when warm.
- **xtool** wraps the rest: signing, packaging and install over USB. `xtool.yml` names the bundle id, the Info.plist,
  one 1024 px icon (xtool derives every size, because `actool` is a macOS binary) and the widget extension.

## Why the scripts exist

`tools/install.sh` quits the running app first, because installing over a foregrounded app hangs; it waits for the
phone if it is not attached, and reopens the app afterwards. `tools/release.sh` flips the build to a local-only
flavor (sync off, its own bundle id so it installs beside another copy) for the length of the build and restores
the files on exit however it exits.

## What to know before it surprises you

- A cold build is 8-10 minutes of SwiftUI module cache; do not delete `.build`.
- On a many-core machine a cold build can deadlock on the shared module cache. Run the first build with `-j 1`.
- Do not pipe `xtool dev` into `tail`: it buffers until exit, so a stuck install looks like a working one.
- Apple's Intents need a macOS tool, so the lock-screen widget is display only.
- Logic that does not need SwiftUI (the stepper) lives in plain Foundation files, so `swift test` runs it on Linux.
