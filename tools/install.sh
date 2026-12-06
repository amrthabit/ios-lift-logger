#!/usr/bin/env bash
# Put the current build on the phone, now or as soon as it is plugged in.
#
# THE RULE THIS EXISTS FOR (owner, for teca 2026-08-12, for fleet 2026-08-07,
# restated here 2026-09-08): never leave a finished build sitting on the machine.
# If the phone is attached, install immediately. If it is not, wait for it in the
# BACKGROUND and install the moment it appears - never stop and ask, and never
# make him say "install it".
#
# Run it detached and poll the log:
#
#   tools/install.sh >/tmp/tally-install.log 2>&1 &
#
# Do NOT pipe `xtool dev` to `tail`. It buffers until exit, so a stuck run looks
# exactly like a working one - which is why this writes to a file that can be
# read while it is still going.
#
# PORTED FROM ios-teca/tools/install.sh, minus its build-number bump. teca bumps
# CFBundleVersion because it shows the number on screen at all times, so a remark
# about the UI is always about a known build. Tally shows no such number, so a
# bump here would be a version nobody can read - ceremony, and this app is a
# deliberate argument against ceremony.
set -euo pipefail

BOLD=$'\e[1m'; DIM=$'\e[2m'; RED=$'\e[31m'; GRN=$'\e[32m'; YEL=$'\e[33m'; OFF=$'\e[0m'
say() { printf '%s[%s]%s %s\n' "$DIM" "$(date +%H:%M:%S)" "$OFF" "$*"; }
ok()  { printf '%s  ok%s %s\n' "$GRN" "$OFF" "$*"; }
warn(){ printf '%s want%s %s\n' "$YEL" "$OFF" "$*"; }
die() { printf '%s fail%s %s\n' "$RED" "$OFF" "$*" >&2; exit 1; }

cd "$(dirname "$0")/.."
# A non-login shell has no `swift`.
# shellcheck disable=SC1091
. "$HOME/.local/share/swiftly/env.sh"

# How long to wait for a phone before giving up, in seconds.
#
# SIX HOURS, not one. An hour was the first guess and it expired three times in a
# row on 2026-09-09, each time leaving a finished build sitting on the machine -
# the exact thing this script exists to prevent. Builds land while the phone is
# in another room, so the wait has to outlast a working afternoon rather than a
# coffee break. There is no cost to waiting: it is one sleeping shell.
WAIT_FOR=${WAIT_FOR:-21600}

attached() { idevice_id -l 2>/dev/null | grep -q .; }

# Two installs at once collide over the device.
if pgrep -x xtool >/dev/null 2>&1; then
    die "an xtool run is already going (pgrep -x xtool). not starting a second"
fi

say "${BOLD}compile check${OFF}"
# --swift-sdk is not optional: a bare `swift build` cannot see SwiftUI on Linux
# and fails for a reason that has nothing to do with the code.
swift build --swift-sdk arm64-apple-ios || die "build failed, nothing installed"
ok "builds"

if attached; then
    ok "phone attached"
else
    warn "no phone. waiting up to $((WAIT_FOR / 60)) min"
    waited=0
    until attached; do
        sleep 5
        waited=$((waited + 5))
        # usbmuxd loses the device more often than the cable does. A restart is
        # the documented fix and costs nothing when it was not the problem.
        if [ $((waited % 120)) -eq 0 ]; then
            say "still waiting (${waited}s), nudging usbmuxd"
            sudo systemctl restart usbmuxd 2>/dev/null || true
        fi
        [ "$waited" -ge "$WAIT_FOR" ] && die "no phone after ${waited}s"
    done
    ok "phone appeared after ${waited}s"
fi

# **FORCE-QUIT THE APP BEFORE INSTALLING** (the deploy script hung when the app was left open in the background). An
# install over a foregrounded app is the hang; killing it first costs a couple of
# seconds. BEST-EFFORT ONLY - every guard falls through to the install, because a
# missing venv or a cold tunnel must never block the one job this script has.
#
# The pymobiledevice3 venv is teca's, and is reused rather than duplicated: it is
# a tool for talking to THE PHONE, not a thing teca owns. If it is not there this
# whole block is skipped and the install simply runs.
PMD=""
for candidate in "$HOME/.local/share/tally/pmd3/bin/pymobiledevice3" \
                 "$HOME/.local/share/teca/pmd3/bin/pymobiledevice3" \
                 "$(command -v pymobiledevice3 2>/dev/null || true)"; do
    [ -n "$candidate" ] && [ -x "$candidate" ] && PMD="$candidate" && break
done

if [ -n "$PMD" ]; then
    if [ "$("$PMD" mounter list 2>/dev/null)" = "[]" ]; then
        say "mounting the developer disk image"
        "$PMD" mounter auto-mount >/dev/null 2>&1 || true
    fi
    if ! curl -s --max-time 2 http://127.0.0.1:49151/ >/dev/null 2>&1; then
        say "starting the tunnel (sudo)"
        sudo "$PMD" remote tunneld >/tmp/tally-tunneld.log 2>&1 &
        for _ in $(seq 12); do
            sleep 1
            curl -s --max-time 2 http://127.0.0.1:49151/ >/dev/null 2>&1 && break
        done
        sleep 4
    fi
    if timeout 15 "$PMD" developer dvt pkill Tally --tunnel '' >/dev/null 2>&1; then
        ok "app quit before install"
    else
        say "could not quit the app (fine if it was not running)"
    fi
else
    say "no pymobiledevice3, skipping the force-quit"
fi

# WHICH COPY TO REOPEN. xtool installs as `XTL-<team>.com.amrthabit.tally`, and
# the phone holds one copy per PC that installs it (each signs with its own
# team), so the plain bundle id launches nothing. Snapshot every copy's container
# path before the install; the one whose path changed is the one just put there.
tally_paths() {
    "$PMD" apps list 2>/dev/null | python3 -c '
import json, sys
try: d = json.load(sys.stdin)
except Exception: sys.exit(0)
for k, v in d.items():
    if k.startswith("XTL-") and k.endswith(".com.amrthabit.tally"):
        print(k, v.get("Path", ""))'
}
BEFORE=""
[ -n "$PMD" ] && BEFORE=$(tally_paths || true)

say "${BOLD}xtool dev${OFF}"
xtool dev
ok "installed"

# **AND OPEN IT AGAIN** (the installer should also relaunch the app). The new build is only worth anything once it
# is on screen. Best-effort like the quit: needs the same tunnel, and a locked
# phone refuses the launch, which is fine.
if [ -n "$PMD" ]; then
    AFTER=$(tally_paths || true)
    APP=$(comm -13 <(printf '%s\n' "$BEFORE" | sort) <(printf '%s\n' "$AFTER" | sort) \
          | awk 'NF {print $1; exit}')
    # Nothing changed path (or the list failed): fall back by machine. EACH PC
    # SIGNS WITH ITS OWN TEAM, so each keeps its own copy on the phone (owner,
    # 2026-10-11): the desktop installs XTL-7918F256 (the API team), the other PC
    # XTL-DVUQDK2TTL (the personal team). Neither copy is stale.
    case "$(hostname)" in
        the desktop) APP=${APP:-XTL-7918F256.com.amrthabit.tally} ;;
        *)      APP=${APP:-XTL-DVUQDK2TTL.com.amrthabit.tally} ;;
    esac
    if timeout 20 "$PMD" developer dvt launch "$APP" --tunnel '' >/dev/null 2>&1; then
        ok "app reopened ($APP)"
    else
        say "could not reopen the app (phone locked?)"
    fi
fi
