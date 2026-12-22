#!/bin/bash
# What AppKit makes of a window that opens larger than the screen.
set -u
mkdir -p out
sw_vers; xcodebuild -version | head -1
for key in reduceTransparency reduceMotion; do defaults write com.apple.universalaccess $key -bool false; done
killall universalaccessd cfprefsd 2>/dev/null; sleep 1
name=oversize
swiftc -O -swift-version 5 -suppress-warnings -target "$(uname -m)-apple-macos14.0" "$name.swift" -o "$name-probe" || exit 1
app="$PWD/$name/Probe.app"; mkdir -p "$app/Contents/MacOS"
vtool -set-build-version macos 14.0 26.2 -replace -output "$app/Contents/MacOS/Probe" "$name-probe"
printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleIdentifier</key><string>test.window.%s</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Probe</string></dict></plist>' "$name" > "$app/Contents/Info.plist"
codesign -f -s - "$app" 2>/dev/null
for like in nothing winit; do
  for kind in system grown "sized again"; do
    for how in ax call drag; do
      "$app/Contents/MacOS/Probe" "$kind" "$how" "$like" >> out/oversize.txt 2>&1 & pid=$!
      for _ in $(seq 40); do kill -0 $pid 2>/dev/null || break; sleep 0.5; done
      if kill $pid 2>/dev/null; then echo "    stopped after 20 s" >> out/oversize.txt; fi
    done
  done
done
cat out/oversize.txt
