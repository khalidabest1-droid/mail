#!/bin/bash
# AppKit's own tooltips, scroll bars, menus and popovers.
set -u
mkdir -p out
sw_vers; xcodebuild -version | head -1
for key in reduceTransparency reduceMotion; do defaults write com.apple.universalaccess $key -bool false; done
killall universalaccessd cfprefsd 2>/dev/null; sleep 1
probe() {
  name=$1 limit=$2
  swiftc -O -swift-version 5 -suppress-warnings -target "$(uname -m)-apple-macos14.0" "$name.swift" -o "$name-probe" || return 1
  app="$PWD/$name/Probe.app"; mkdir -p "$app/Contents/MacOS"
  vtool -set-build-version macos 14.0 26.2 -replace -output "$app/Contents/MacOS/Probe" "$name-probe"
  printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleIdentifier</key><string>test.window.%s</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Probe</string></dict></plist>' "$name" > "$app/Contents/Info.plist"
  codesign -f -s - "$app" 2>/dev/null
  "$app/Contents/MacOS/Probe" > "out/$name.txt" 2>&1 & pid=$!
  for _ in $(seq "$limit"); do kill -0 $pid 2>/dev/null || break; sleep 1; done
  kill $pid 2>/dev/null; cat "out/$name.txt"
}
probe bars 60
probe off 60
probe edge 60
case "$(sw_vers -productVersion)" in
  27*) probe tips 170; bash zoom.sh ;;
esac
