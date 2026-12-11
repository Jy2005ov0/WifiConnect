#!/usr/bin/env bash
# A first-time user, step by step, by tapping and typing on the screen like a person:
# install the app, swipe past the welcome page, type the student ID and password,
# tap the circle, check the internet works, leave and come back, then sign out.
# The only test hook: the app checks for the login page at the mock portal
# (scripts/mock_portal.py on port 8080) instead of Apple's address.
# Needs idb (https://fbidb.io) to tap and type, and applesimutils to answer the
# notifications question the way a user tapping Allow would.
# Usage: ios-journey.sh path/to/WifiConnect.app
# Optional: PORTAL (the mock's address), EXTRA_ARGS (more launch arguments for the app) and
# BUILDING (a mock campus building, e.g. F) and RECORD=1 (save a video of the whole journey as journey/ios-journey.mp4).
set -euo pipefail

APP="$1"
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")
PORTAL=${PORTAL:-http://127.0.0.1:8080}
read -r -a EXTRA <<< "${EXTRA_ARGS:-}"
OUT=${OUT:-journey}
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in ds]
phones = [d for d in devices if d["name"].startswith("iPhone")]
print(next((d for d in phones if d["name"] == "iPhone 16 Pro"), phones[-1])["udid"])
')
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b > /dev/null
if ! idb connect "$UDID" > /tmp/idb-connect.log 2>&1; then
  echo "::error::idb couldn't connect to the simulator: $(tail -5 /tmp/idb-connect.log | tr '\n' ' ')"
  exit 1
fi

if [[ "${RECORD:-}" == 1 ]]; then
  xcrun simctl io "$UDID" recordVideo --codec h264 --force "$OUT/ios-journey.mp4" > /dev/null 2>&1 &
  recorder=$!
  sleep 2
fi

step=0
results=""
shot() { step=$((step + 1)); xcrun simctl io "$UDID" screenshot "$OUT/ios-$(printf %02d $step)-$1.png" > /dev/null 2>&1; }
screen() { idb ui describe-all --udid "$UDID" --json 2>/dev/null || true; }
find_on_screen() { screen | python3 "$HERE/ui_find.py" ios "$1"; }
pass() { echo "PASS: $1"; results+="PASS  $1"$'\n'; }
fail() {
  echo "::error::FAIL: $1"
  results+="FAIL  $1"$'\n'
  shot failed
  screen > "$OUT/ios-failed-screen.json"
  echo "Screen description (start): $(head -c 600 "$OUT/ios-failed-screen.json" | tr '\n' ' ')"
  # What was on screen, readable on the run's page.
  echo "::error title=On screen when it failed::$(python3 -c '
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except ValueError:
    data = []
print(" | ".join(str(e.get("AXLabel")) + " (" + str(e.get("type")) + ")" for e in data if e.get("AXLabel") or e.get("type") in ("TextField", "SecureTextField", "Button"))[:900])
' "$OUT/ios-failed-screen.json")"
  finish 1
}
finish() {
  if [[ -n "${recorder:-}" ]]; then
    sleep 2
    kill -INT "$recorder" 2>/dev/null || true
    wait "$recorder" 2>/dev/null || true
  fi
  echo "===== User journey on iPhone ====="
  printf "%s" "$results"
  echo "::notice title=iPhone user journey::$(printf "%s" "$results" | sed -e ':a' -e 'N' -e '$!ba' -e 's/\n/%0A/g')"
  exit "$1"
}
wait_for() {
  local want=$1 seconds=${2:-30}
  for _ in $(seq 1 "$seconds"); do
    find_on_screen "$want" > /dev/null && return 0
    sleep 1
  done
  return 1
}
tap() {
  local point
  # Give a page that's still sliding in a few seconds to show what's needed.
  wait_for "$1" 5 || true
  point=$(find_on_screen "$1") || point=$(top_bar_button "$1") || fail "Couldn't find \"$1\" to tap"
  idb ui tap --udid "$UDID" $point
}
# idb's screen list leaves out the buttons in the top bar (? and Settings), so try where they sit,
# checking the name of what's there before tapping.
top_bar_button() {
  local width x
  width=$(screen | python3 -c 'import json,sys; d=json.load(sys.stdin); print(round(d[0]["frame"]["width"]))' 2>/dev/null || echo 402)
  for x in 30 40 50 $((width - 30)) $((width - 40)) $((width - 50)) $((width - 76)) $((width - 86)); do
    for y in 80 84 90 98 104; do
      if idb ui describe-point --udid "$UDID" --json "$x" "$y" 2>/dev/null |
        python3 -c 'import json,sys; e=json.load(sys.stdin); sys.exit(0 if e.get("AXLabel") == sys.argv[1] else 1)' "$1"; then
        echo "$x $y"
        return 0
      fi
    done
  done
  return 1
}
type_text() { idb ui text --udid "$UDID" "$1"; }
attempts() { curl -s "$PORTAL/status" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["attempts"]))'; }
authorized() { curl -s "$PORTAL/status" | python3 -c 'import json,sys; print(str(json.load(sys.stdin)["authorized"]).lower())'; }
internet_works() { [[ "$(curl -s -o /dev/null -w '%{http_code}' "$PORTAL/hotspot-detect.html")" == 200 ]] &&
  curl -s "$PORTAL/hotspot-detect.html" | grep -q Success; }

# The mock login page starts in the step before; wait until it answers.
for _ in $(seq 1 30); do curl -s "$PORTAL/status" > /dev/null && break; sleep 1; done
curl -s -X POST "$PORTAL/reset" > /dev/null || fail "The mock login page is running"
# On the mock campus, which building's login page to use (F is like UTAR's).
[[ -n "${BUILDING:-}" ]] && curl -s -X POST "$PORTAL/move?to=$BUILDING" > /dev/null
internet_works && fail "The mock campus should start signed out"

# 1. Install, as if from the download.
xcrun simctl uninstall "$UDID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install "$UDID" "$APP" && pass "Install the app" || fail "Install the app"
# The user taps Allow when asked about notifications.
applesimutils --byId "$UDID" --bundle "$BUNDLE_ID" --setPermissions notifications=YES > /dev/null 2>&1 || true

# 2. Open it from the Home Screen.
xcrun simctl launch "$UDID" "$BUNDLE_ID" -testProbeURL "$PORTAL/hotspot-detect.html" ${EXTRA[@]+"${EXTRA[@]}"} > /dev/null
wait_for "Swipe up to start" 60 || fail "Welcome page shows when the app opens"
shot welcome
pass "Welcome page shows when the app opens"

# 3. Swipe up past the welcome page.
read -r X Y < <(find_on_screen "Swipe up to start")
idb ui swipe --udid "$UDID" --duration 0.3 "$X" "$Y" "$X" 120
wait_for "type=TextField" 20 || fail "Swiping up opens Settings to add the student ID"
shot settings
pass "Swiping up opens Settings to add the student ID"

# 4. Type the student ID and password, then Done.
tap "Student ID"; sleep 1
type_text 2201234
point=$(find_on_screen "Password") || fail "Couldn't find the password box"
idb ui tap --udid "$UDID" $point; sleep 1
type_text utar-test
sleep 1
find_on_screen "2201234" > /dev/null || fail "The student ID shows in its box after typing"
shot settings-filled
pass "Type the student ID and password"
tap "Done"
wait_for "Tap to Connect" 20 || fail "Done goes back to the main page with Tap to Connect"
shot ready
find_on_screen "2201234" > /dev/null || fail "The main page shows the saved student ID"
pass "Done saves and shows Tap to Connect with the student ID"

# 4b. Tap the ? and read the How to Use guide, step by step.
tap "Help"
wait_for "Step 1 of 6" 20 || fail "The ? button opens the How to Use guide"
find_on_screen "Completed" > /dev/null || fail "The guide ticks off step 1 once the student ID is saved"
shot guide-step-1
for n in 2 3 4 5 6; do
  tap "Next"
  wait_for "Step $n of 6" 10 || fail "Next goes to step $n of the guide"
done
shot guide-step-6
tap "Got It"
wait_for "Tap to Connect" 20 || fail "Got It closes the guide and goes back to the main page"
pass "The ? guide opens, walks through all 6 steps and closes"

# 5. Tap the circle to connect.
tap "Tap to Connect"
sleep 0.3
shot signing-in
for _ in $(seq 1 60); do
  find_on_screen "Connected" > /dev/null && break
  find_on_screen "Couldn" > /dev/null && fail "Tapping the circle signs in (it said Couldn't Sign In)"
  sleep 1
done
find_on_screen "Connected" > /dev/null || fail "Tapping the circle signs in"
shot connected
[[ $(authorized) == true ]] || fail "The login page accepted the student ID and password"
pass "Tapping the circle signs in: Connected"
internet_works && pass "The internet works after signing in" || fail "The internet works after signing in"

# 6. Leave the app and come back; pull down Notification Center and put it back.
before=$(attempts)
idb ui button --udid "$UDID" HOME; sleep 2
xcrun simctl launch "$UDID" "$BUNDLE_ID" > /dev/null; sleep 3
idb ui swipe --udid "$UDID" --duration 0.3 60 2 60 600; sleep 2
idb ui swipe --udid "$UDID" --duration 0.3 200 820 200 100; sleep 3
xcrun simctl launch "$UDID" "$BUNDLE_ID" > /dev/null; sleep 3
shot back-in-app
find_on_screen "Connected" > /dev/null || fail "Still Connected after leaving the app and pulling down Notification Center"
[[ $(attempts) == "$before" ]] || fail "Coming back to the app doesn't sign in again"
pass "Coming back to the app stays Connected without signing in again"

# 7. Tap the green circle to disconnect.
tap "Tap to Disconnect"
wait_for "Signed Out" 30 || fail "Tapping the green circle signs out"
shot signed-out
[[ $(authorized) == false ]] || fail "The login page signed the student out"
pass "Tapping the green circle signs out"

# 8. And back in again.
tap "Tap to Connect"
wait_for "Connected" 60 || fail "Signing in again after signing out"
[[ $(authorized) == true ]] && internet_works || fail "The internet works after signing in again"
shot connected-again
pass "Signing in again works, and so does the internet"

# 9. Turn off the welcome page in Settings, then open the app again.
tap "Settings"
wait_for "Done" 20 || fail "The gear opens Settings"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
  point=$(find_on_screen "Show Welcome Page When Opening the App") && [[ ${point#* } -lt 700 ]] && break
  idb ui swipe --udid "$UDID" --duration 0.3 200 650 200 250
  sleep 1
done
# Tap the switch, checking after each try that it now reads off.
switch_value() {
  screen | python3 -c '
import json, sys
for e in json.load(sys.stdin):
    if e.get("AXLabel") == "Show Welcome Page When Opening the App":
        f = e["frame"]
        print(e.get("AXValue"), round(f["x"]), round(f["y"]), round(f["width"]), round(f["height"])); break
'
}
read -r switch sx sy sw sh < <(switch_value)
echo "Welcome page switch: value $switch, frame $sx,$sy ${sw}x$sh"
# A switch wants a touch that lasts a moment, or a slide, rather than an instant tap.
y=$((sy + sh / 2))
for attempt in press press-wide slide; do
  case $attempt in
    press) idb ui tap --udid "$UDID" --duration 0.2 $((sx + sw - 35)) "$y" ;;
    press-wide) idb ui tap --udid "$UDID" --duration 0.3 $((sx + sw - 25)) "$y" ;;
    slide) idb ui swipe --udid "$UDID" --duration 0.3 $((sx + sw - 22)) "$y" $((sx + sw - 70)) "$y" ;;
  esac
  sleep 1
  read -r switch _ < <(switch_value)
  echo "After $attempt: $switch"
  [[ "$switch" == "0" ]] && break
done
shot welcome-off
echo "Welcome page switch now reads: $switch"
[[ "$switch" == "0" ]] || fail "Tapping the switch turns the welcome page off (it reads \"$switch\")"
tap "Done"
wait_for "Tap to Disconnect" 20 || fail "Done goes back to the main page"
sleep 3
xcrun simctl terminate "$UDID" "$BUNDLE_ID"
xcrun simctl launch "$UDID" "$BUNDLE_ID" -testProbeURL "$PORTAL/hotspot-detect.html" ${EXTRA[@]+"${EXTRA[@]}"} > /dev/null
sleep 3
# Still signed in from step 8, so the app should open straight to the green Connected page.
wait_for "Tap to Disconnect" 30 || fail "Reopening the app while signed in shows Connected, with the welcome page off"
find_on_screen "Swipe up to start" > /dev/null && fail "With the welcome page off, the welcome page doesn't show"
shot opens-without-welcome
pass "Welcome page off: the app reopens straight to the circle, already showing Connected"

finish 0
