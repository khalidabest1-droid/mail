#!/bin/bash
# photos.sh SCRIPT ARGS...: gets this Mac ready, then runs photos.py or menus.py.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; export OUT="$PWD/out"; mkdir -p "$OUT"
script="$1"; shift
# The runner's image turns transparency and motion off (configure-system.sh).
for key in reduceTransparency reduceMotion; do defaults write com.apple.universalaccess $key -bool false; done
killall universalaccessd cfprefsd Dock ControlCenter SystemUIServer WindowManager 2>/dev/null
sleep 4
swiftc -O -swift-version 5 -suppress-warnings "$here/helper.swift" -o "$PWD/helper" || exit 1
gzip -dc "$here/bench.db.gz" > "$PWD/bench.db"
python3 -u "$here/$script" "$@" 2>&1 | tee "$OUT/log.txt"
