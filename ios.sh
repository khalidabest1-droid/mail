#!/bin/bash
# UIKit's alert and menu in the newest iPhone simulator this machine has.
set -u
xcrun simctl list runtimes | grep iOS
runtime=$(xcrun simctl list runtimes -j | python3 -I -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and x["name"].startswith("iOS")]; r.sort(key=lambda x:[int(n) for n in x["version"].split(".")]); print(r[-1]["identifier"] if r else "")')
[ -n "$runtime" ] || { echo "no iOS runtime"; exit 0; }
type=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[67]' | tail -1)
echo "$runtime $type $(uname -m)"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
app="$PWD/ios/Probe.app"; mkdir -p "$app"
xcrun --sdk iphonesimulator swiftc -O -parse-as-library -swift-version 5 -suppress-warnings -sdk "$sdk" -target "$(uname -m)-apple-ios17.4-simulator" ios/alerts.swift -o "$app/Probe" || exit 1
printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleIdentifier</key><string>test.window.ios</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Probe</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>' > "$app/Info.plist"
codesign -f -s - "$app"
device=$(xcrun simctl create probe "$type" "$runtime") || exit 1
time xcrun simctl bootstatus "$device" -b | tail -1
xcrun simctl install "$device" "$app" || exit 1
xcrun simctl launch --console "$device" test.window.ios > out/ios.txt 2>&1 & pid=$!
seen=0
for _ in $(seq 300); do
  while read -r name; do
    [ -n "$name" ] && [ ! -e "out/$name.png" ] && xcrun simctl io "$device" screenshot "out/$name.png" >/dev/null 2>&1
  done < <(grep -a '^SHOT' out/ios.txt | cut -d' ' -f2 | tr -d '\r')
  grep -aq '^DONE' out/ios.txt && break
  kill -0 $pid 2>/dev/null || break
  sleep 0.2
done
cat out/ios.txt | head -400
