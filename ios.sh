#!/bin/bash
# What UIKit draws under a finger, in the newest iPhone simulator this machine has. The Mac's mouse is the finger.
set -u
xcrun simctl list runtimes | grep iOS
type=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[67]' | tail -1)
runtime=$(xcrun simctl list runtimes -j | TYPE="$type" python3 -I -c 'import json,os,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and x["name"].startswith("iOS") and any(d["identifier"]==os.environ["TYPE"] for d in x["supportedDeviceTypes"])]; r.sort(key=lambda x:[int(n) for n in x["version"].split(".")]); print(r[-1]["identifier"] if r else "")')
[ -n "$runtime" ] || { echo "no iOS runtime"; exit 0; }
echo "$runtime $type $(uname -m)"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
app="$PWD/ios/Probe.app"; mkdir -p "$app"
xcrun --sdk iphonesimulator swiftc -O -parse-as-library -swift-version 5 -suppress-warnings -sdk "$sdk" -target "$(uname -m)-apple-ios17.4-simulator" ios/popover.swift -o "$app/Probe" || exit 1
swiftc -O hold.swift -o hold || exit 1
printf '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleIdentifier</key><string>test.window.ios</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>Probe</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>' > "$app/Info.plist"
codesign -f -s - "$app"
device=$(xcrun simctl create probe "$type" "$runtime") || exit 1
time xcrun simctl bootstatus "$device" -b | tail -1
xcrun simctl install "$device" "$app" || exit 1
defaults write com.apple.iphonesimulator ShowChrome -bool false
ls "$(xcode-select -p)/Applications" "$(dirname "$(xcode-select -p)")/Applications" 2>&1
mdfind "kMDItemContentType == 'com.apple.application-bundle'" 2>/dev/null | grep -iE 'simul|device' | head
for name in Simulator "Device Hub" DeviceHub "Simulator Hub"; do open -a "$name" --args -CurrentDeviceUDID "$device" 2>/dev/null && echo "opened $name" && break; done
open -b com.apple.iphonesimulator 2>&1 | head -2
for _ in $(seq 20); do ./hold up 1 1 393 852 | grep -q "^up" && break; sleep 1; done
./hold list 1 1 1 1
screencapture -x out/screen-start.png
xcrun simctl launch --console "$device" test.window.ios > out/ios.txt 2>&1 & pid=$!
data=$(xcrun simctl get_app_container "$device" test.window.ios data)/Documents
for _ in $(seq 1200); do
  for file in "$data"/shot-*; do
    name=${file##*/shot-}
    if [ ! -e "$file" ] || [ -e "$data/done-$name" ]; then continue; fi
    xcrun simctl io "$device" screenshot "out/$name.png" >/dev/null 2>&1
    touch "$data/done-$name"
  done
  for file in "$data"/press-*; do
    name=${file##*/press-}
    if [ ! -e "$file" ] || [ -e "$data/done-$name" ]; then continue; fi
    read -r x y w h < "$file"
    ./hold down "$x" "$y" "$w" "$h"
    sleep 0.25
    xcrun simctl io "$device" screenshot "out/$name.png" >/dev/null 2>&1
    ./hold up "$x" "$y" "$w" "$h" >/dev/null
    [ -e out/screen-first.png ] || screencapture -x out/screen-first.png
    touch "$data/done-$name"
  done
  grep -aq '^DONE' out/ios.txt && break
  kill -0 $pid 2>/dev/null || break
  sleep 0.1
done
cat out/ios.txt | head -400
