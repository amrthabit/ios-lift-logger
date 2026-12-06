#!/usr/bin/env bash
# THE RELEASE BUILD: "PPL Tally", local only, its own bundle id (GitHub #13).
#
# Same tree as his build, three things swapped for the duration and restored on
# exit however it exits: the Flavor flag (sync off), the bundle id (so it
# installs BESIDE his app with its own empty data, never over it), and the
# display name. Arguments pass through to `xtool dev`, so `tools/release.sh`
# builds and installs and `tools/release.sh build` only builds.
set -euo pipefail
cd "$(dirname "$0")/.."

flavor=Sources/TallyKit/Flavor.swift
saved=$(mktemp -d)
cp xtool.yml Info.plist "$flavor" "$saved/"
restore() {
    cp "$saved/xtool.yml" xtool.yml
    cp "$saved/Info.plist" Info.plist
    cp "$saved/Flavor.swift" "$flavor"
    rm -rf "$saved"
}
trap restore EXIT

swap() {   # file, from, to: refuse to carry on if the text is not there
    grep -qF -- "$2" "$1" || { echo "release.sh: '$2' not found in $1" >&2; exit 1; }
    python3 - "$1" "$2" "$3" <<'PY'
import sys
path, a, b = sys.argv[1:]
s = open(path).read()
open(path, "w").write(s.replace(a, b, 1))
PY
}

swap "$flavor" "static let release = false" "static let release = true"
swap xtool.yml "bundleID: com.amrthabit.tally" "bundleID: com.amrthabit.ppltally"
swap Info.plist "<key>CFBundleDisplayName</key>
    <string>Tally</string>" "<key>CFBundleDisplayName</key>
    <string>PPL Tally</string>"

. "$HOME/.local/share/swiftly/env.sh"
xtool dev "$@"
