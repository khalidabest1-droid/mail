#!/bin/bash
# What becomes of a window's size after full screen.
set -u
mkdir -p out
swiftc -O -swift-version 5 -suppress-warnings -target arm64-apple-macos14.0 zoom.swift -o probe || exit 1
app="$PWD/sdk26.2/Probe.app"; mkdir -p "$app/Contents/MacOS"
vtool -set-build-version macos 14.0 26.2 -replace -output "$app/Contents/MacOS/Probe" probe
printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleIdentifier</key><string>test.window.zoom</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Probe</string></dict></plist>' > "$app/Contents/Info.plist"
codesign -f -s - "$app" 2>/dev/null
"$app/Contents/MacOS/Probe" > out/zoom.txt 2>&1 & pid=$!
for _ in $(seq 90); do kill -0 $pid 2>/dev/null || break; sleep 1; done
kill $pid 2>/dev/null; cat out/zoom.txt
