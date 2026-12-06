# ios-lift-logger

![The idle screen, a set in progress, an exercise panel and the recents calendar](screenshots/screenshots.png)

An iPhone app for logging weight lifting and runs, built, signed and installed from Linux with
[xtool](https://github.com/xtool-org/xtool). No Mac, no Xcode.

## For

- Someone who lifts and wants a log that gets out of the way: one big button for the move of the moment, rest and
  time under load measured by the app rather than typed, and the last time you did this day one tap away.
- Someone who writes iOS apps and works on Linux. This repo is a complete, working example: SwiftUI app, widget
  extension (Live Activity), unit tests that run on Linux, and the build and install scripts around xtool.
- Not for someone who wants a program written for them or a social feed. The app logs; it does not coach.

## What it is

- The set loop: idle, ready, lifting, count, feel, and back. `SPEC.md` holds every decision with its reasons.
- A day picker, a plan you reorder by dragging, retroactive correction of sets, a recent screen of days as cards.
- A Live Activity that puts the clock on the lock screen (display only).
- Optional sync to a small server you run yourself (`server/`), plus an MCP server so an assistant can read the log.
- All exercise drawings are this project's own (`tools/art/own/`), traced to paths and compiled in.

## Requirements

Deliberately small: one Linux laptop, one iPhone, and optionally a tiny server.

- **Laptop:** any x86-64 or arm64 Linux machine. It was built on a Surface Laptop 3 running Ubuntu 24.04, nothing
  special. A cold build takes about 10 minutes and a warm one seconds.
- **Toolchain:** Swift (from swiftly) and xtool, with an iOS SDK built by `xtool setup`.
- **iPhone:** developer mode on, a USB cable, and an Apple ID to sign with. It was built for an iPhone 15 Pro.
- **Server (optional):** only for sync and the MCP server. It is not heavy: `server/tally-sync.py` is Python 3 with
  the standard library only, one small process that merges one JSON file, so a Raspberry Pi is plenty. The MCP server
  adds `fastmcp` in a venv. Without a server the app works alone and keeps everything on the phone.

## Build and run

You need Linux, an iPhone with developer mode, and [swiftly](https://github.com/swiftlang/swiftly) with xtool set up
(`docs/build-on-linux.md` says how and why each step is there).

```sh
swift build --swift-sdk arm64-apple-ios     # compile check, two seconds when warm
tools/release.sh                            # build and install the local-only app (sync off)
swift test --package-path Tests/stepper     # unit tests, on Linux
```

`bundleID` in `xtool.yml` is the author's; change it to yours before you sign. The sync address in
`Sources/TallyKit/Sync.swift` is a documentation address (192.0.2.5): point it at your own server or leave sync off.

## Layout

- `Sources/TallyKit` - the model, store, sync and drawings; plain Swift where it can be, so it tests on Linux.
- `Sources/Tally`, `Sources/TallyWidget` - the screens and the Live Activity.
- `server/` - the sync endpoint, the MCP server, and their tests.
- `tools/` - install and release scripts, the icon, the exercise-art generator.
- `SPEC.md`, `INVARIANTS.md`, `CLAUDE.md`, `docs/` - the decisions, the rules that must not be undone, how to work on it.

## Licence

See `LICENSE.md`. Free for people and small organisations; not for AI training.
