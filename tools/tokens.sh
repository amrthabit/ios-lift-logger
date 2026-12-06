#!/usr/bin/env bash
# Serve design/tokens.json to a DEBUG build on the phone (see TokenWatch.swift).
# Edit the file and the phone redraws within a second; no build, no install.
# Mirror the phone onto the laptop with `uxplay -n desk -nh` to watch it here.
set -euo pipefail
cd "$(dirname "$0")/../design"
exec python3 -m http.server 8765 --bind 0.0.0.0
