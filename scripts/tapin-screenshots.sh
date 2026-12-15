#!/usr/bin/env bash
# Screenshots of TapIn, the second app (the Lecture 3 layout), after the main screenshot script.
# Usage: tapin-screenshots.sh ios path/to/WifiConnect.app   (a TapIn build, simulator booted)
#        tapin-screenshots.sh android path/to/app-debug.apk (a TapIn build, emulator running)
set -euo pipefail
PLATFORM=$1
APP=$2
OUT=new-screenshots
mkdir -p "$OUT"

if [[ "$PLATFORM" == ios ]]; then
  UDID=$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
devices = [d for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"].startswith("iPhone")]
print(devices[0]["udid"])
')
  BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")
  xcrun simctl install "$UDID" "$APP"
  shoot() {
    local name=$1; shift
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$UDID" "$BUNDLE_ID" -demoStudentID 2304512 "$@"
    sleep 5
    xcrun simctl io "$UDID" screenshot "$OUT/tapin-ios-$name.png"
  }
  xcrun simctl ui "$UDID" appearance light
  shoot 1-ready      -demoState idle
  shoot 2-signing-in -demoState working
  shoot 3-connected  -demoState connected
  shoot 4-tools      -demoState connected -demoScreen tools
  shoot 5-activity   -demoState connected -demoScreen activity
  shoot 0-welcome    -demoState idle -demoScreen welcome
  xcrun simctl ui "$UDID" appearance dark
  shoot 6-dark       -demoState connected
  xcrun simctl ui "$UDID" appearance light
else
  PACKAGE=com.wificonnect.tapin
  adb install -r "$APP"
  adb shell cmd uimode night no
  adb shell pm grant "$PACKAGE" android.permission.POST_NOTIFICATIONS || true
  shoot() {
    local name=$1; shift
    adb shell am force-stop "$PACKAGE"
    adb shell am start -W -n "$PACKAGE/com.wificonnect.app.MainActivity" --es demoStudentId 2304512 "$@"
    sleep 5
    adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null || true
    sleep 1
    adb exec-out screencap -p > "$OUT/tapin-android-$name.png"
  }
  shoot 1-ready      --es demoState idle
  shoot 2-signing-in --es demoState working
  shoot 3-connected  --es demoState connected
  shoot 4-tools      --es demoState connected --es demoScreen tools
  shoot 5-activity   --es demoState connected --es demoScreen activity
  shoot 0-welcome    --es demoState idle --es demoScreen welcome
  adb shell cmd uimode night yes
  sleep 2
  shoot 6-dark       --es demoState connected
  adb shell cmd uimode night no
fi
