# tally

An iPhone lift and run logger, built and signed on Linux with xtool.

Work is tracked in GitHub issues on `amrthabit/ios-tally` (private). The
`roadmap` label is the feature list from the ctx inbox; `conflicts-spec` marks
one that contradicts a SPEC decision and needs his call before it is built.

**Read `SPEC.md` first.** It carries every decision and the reasoning behind it,
including the design rules that must not be quietly undone. This file is only
how to work on the repo; the reasons live there.

## Build and install

```sh
. "$HOME/.local/share/swiftly/env.sh"     # a non-login shell has no `swift`
swift build --swift-sdk arm64-apple-ios   # compile check, no device needed
tools/install.sh                          # quit the app, build, sign, install, reopen it
```

`tools/install.sh` wraps `xtool dev`: it force-quits Tally first (an install over
a foregrounded app hangs), waits for the phone if it is not attached, and
reopens the app afterwards. Both ends are best-effort through pymobiledevice3.

**ALWAYS INSTALL A FINISHED BUILD. DO NOT ASK.** The owner said this for `teca`
on 2026-08-12 and for `fleet` on 2026-08-07, and restated it here on 2026-09-08.
It is a standing rule across all of `ios-*`, not a per-repo one. If the phone is
attached, install immediately; if it is not, background the install so it lands
the moment the phone appears, and never make him say "install it".

```sh
tools/install.sh >/tmp/tally-install.log 2>&1 &   # not attached: it waits, then installs
```

Work that compiles but is not on the phone cannot be looked at, and looking at it
is the only test this app has. `xtool dev build` alone only writes
`xtool/Tally.app`, which does him no good.

- **`swift build` with no SDK flag fails**, and that is expected rather than a
  regression: the targets import SwiftUI, which the Linux toolchain has no copy
  of. It is NOT a reason to skip the compile check - `--swift-sdk
  arm64-apple-ios` is the check, it takes two seconds, and it is the only one
  that exists. A SourceKit "No such module 'SwiftUI'" diagnostic in the editor is
  the same non-problem.
- **Never pipe `xtool dev` into `tail`.** It buffers until exit, so a stuck run
  looks exactly like a working one and the stage it died at is the one fact being
  hidden. Redirect to a file and read that.
- When it hangs it is waiting on a device `usbmuxd` cannot see. `xtool devices`,
  then `idevice_id -l`, then `sudo systemctl restart usbmuxd`. If `lsusb | grep
  -i apple` is empty too it is the cable, not the daemon.
- **Do not kill an install mid-flight** - that is how `usbmuxd` gets into the bad
  state in the first place. And never `pkill -f "xtool dev"`: the pattern matches
  the shell running it, so it kills itself and everything chained after it
  silently does not run.
- **The stepper is unit tested, on Linux:** `swift test --package-path
  Tests/stepper`. `Sources/TallyKit/Stepper.swift` is plain Foundation on
  purpose, and the test package compiles just that file through a symlink. Any
  maths that can be lifted out of a view that way should be: looking at the
  phone missed two stepper bugs in one day.
- Do NOT delete `.build`. A cold build is 8-10 minutes of SwiftUI module cache; a
  warm one is seconds.
- **A cold build on a many-core machine deadlocks: use `-j 1` for it.** SwiftPM
  starts one compiler per core, they all need the same SwiftUI module cache, and
  they take its file locks in different orders, so two of them each hold a lock
  the other wants and everything waits for a timeout. On the desktop (24 cores) it
  sat at 4% CPU for 30 minutes. `swift build --swift-sdk arm64-apple-ios -j 1`
  fills the cache once; after that, build normally.

## The design loop

Design values (colours, type sizes, the font, radii, the gap) are TOKENS, read at
draw time through `Sources/TallyKit/Tokens.swift`. A DEBUG build polls
`design/tokens.json` from the laptop and redraws when it changes, so most visual
tuning needs no build at all:

```sh
tools/tokens.sh           # serves design/ on :8765 to the phone (DEBUG builds only)
uxplay -n desk -nh      # then Screen Mirroring -> the desktop on the phone
```

`TokenWatch.url` holds the laptop's LAN address; change it if the laptop's
address changes. Once a value settles, move it into its compiled default and
take it out of `tokens.json`. Layout changes still need a build and install.

## Two builds

His build is the one above: `com.amrthabit.tally`, syncs to the server, backed up to
the RAID. The RELEASE build is "PPL Tally", `com.amrthabit.ppltally`, local only
with CSV export as its backup (GitHub #13):

```sh
tools/release.sh          # build and install the release app, beside his
tools/release.sh build    # build only
```

It flips `Flavor.release`, the bundle id and the display name for the length of
the build and restores all three on exit. `Flavor.release` is FALSE in every
commit; a true there silently turns his sync off. After a release build, run
`xtool dev` again so the last thing in `.build` is his flavor.



## The widget

`Sources/TallyWidget` is a WidgetKit extension carrying one Live Activity, and
it is a DISPLAY ONLY - a clock, the exercise and the set count, no buttons. App
Intents cannot work in an xtool build on Linux (`appintentsmetadataprocessor` is
macOS only), so a button there would resolve to nothing, silently. Do not add
one until that is solved; SPEC has the detail.

`xtool.yml` lists it under `extensions:`, `Info.plist` carries
`NSSupportsLiveActivities`, and the shared types live in `TallyKit` because the
app and the widget are separate processes that must compile against one type.

## The icons

Two sources, in this order: the DRAWING of the exercise if there is one, an SF
Symbol if there is not. `ExerciseIcon` is the only view that decides; no screen
should be asking which it gets.

`Sources/TallyKit/ExerciseArt.swift` is GENERATED by `tools/art.py`. Never edit it.

**Every drawing is the project's own** (2026-10-08), so the App Store build can
ship it. They were generated from words by ChatGPT's image model through Codex
(`python3 tools/art-gen.py <name>`), the only reference ever attached being our
own master sheet `tools/art/own/master.png`, and traced with potrace into
`tools/art/own/<slug>.png` -> Swift. `tools/art-prompts.md` holds the style
block, the fixed camera and every pose, plus what was learned getting them right.

No third-party art is used: `art.py` takes the own PNG for every exercise.

**When a pose will not come right, do not keep rolling the same picture.** The
model gets stuck: rewording and edit mode both returned the same mistake. What
worked was changing something else about the image - drop the frame and float
the handles, a different camera, a mirrored side - and accepting a pose drawn
with the equipment simplified (the semi-sup and lateral raise machine float their
handles and pads with no machine around them).

## The server

`server/tally-sync.py` runs on the server as `tally-sync.service` on port 8123, LAN and
VPN only. Deploy by copying it to `/opt/tally/tally-sync.py` and restarting the
unit. `python3 server/test_tally_sync.py` covers the merge and takes no setup.

**Dates on the wire are floats, not ISO strings.** There is no
`dateEncodingStrategy` anywhere in `Sources/`, so Swift's default applies and a
`Date` is seconds since 2001-01-01. Hand-writing a record with an ISO timestamp
makes the whole document undecodable by the app, and it once took the merge
endpoint down.

## The MCP

`server/tally_mcp.py` runs on the server as `tally-mcp.service` at https://tally.example.com
(deployed 2026-10-06), and it REPLACED ctx: one connector for the training log,
the health context ctxpush publishes, and the phone inbox.

- Tools: `tally_overview`, `tally_days`, `tally_exercise`, `tally_live`, the
  envelope-wrapped `tally_exercises`, `tally_session`, `tally_history`,
  `tally_trend`, `tally_runs`, `tally_plans`; writes `tally_log`,
  `tally_amend`, `tally_target`, `tally_tag`, `tally_save_plan`, `tally_push`,
  `tally_push_day`;
  and ctx's `list_context`, `get_context`, `append_context`.
- Deploy: copy `tally_mcp.py`, `estimate.py`, `tally-sync.py` and `security-test.py` to
  `/opt/tally/`, the unit to `/etc/systemd/system/`, restart both services.
  Venv at `/opt/tally/venv`, pinned to the versions ctx ran. Secrets in
  `/etc/tally-mcp/env` (root 0600, template `server/tally-mcp.env.example`).
- It runs as `User=tally-sync` with DynamicUser, so it SHARES tally-sync's uid
  and can write `tally.json`; both take an flock on `tally.lock`. On disk the
  state shows as `nobody` - systemd 257 id-maps it - which is normal.
- Auth is ctx's: Authelia OIDC client `tally-mcp` in the homelab repo, Caddy
  blocks for tally.example.com on the Pi and the VPS, DNS by the existing wildcard.
- **After ANY change: `python3 server/test_tally_mcp.py` here, then on the server
  `set -a; . /etc/tally-mcp/env; set +a; /opt/tally/venv/bin/python
  /opt/tally/security-test.py`** - 32 adversarial checks against the live
  service; it pages, and announces itself first. Non-zero means do not ship.


