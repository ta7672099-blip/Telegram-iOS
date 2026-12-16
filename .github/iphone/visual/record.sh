#!/bin/bash
set -euo pipefail
stage="$RUNNER_TEMP/SnowScene.app"
mkdir -p "$stage"
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios15.0-simulator" -parse-as-library \
  submodules/TelegramUI/Sources/ChatSnowfall.swift submodules/TelegramUI/Sources/ChatSnowView.swift \
  submodules/ChatListUI/Sources/Node/AvatarHolidayHat.swift .github/iphone/visual/Scene.swift -o "$stage/SnowScene"
python3 - "$stage/Info.plist" <<'PY'
import plistlib, sys
info = dict(CFBundleIdentifier="org.swiftgram.SnowScene", CFBundleName="SnowScene",
            CFBundleExecutable="SnowScene", CFBundleVersion="1", CFBundleShortVersionString="1.0",
            CFBundlePackageType="APPL", UILaunchScreen={}, MinimumOSVersion="15.0", UIDeviceFamily=[1])
with open(sys.argv[1], "wb") as file:
    plistlib.dump(info, file)
PY
codesign --force --sign - "$stage"
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
print(next(d["udid"] for os,devices in json.load(sys.stdin)["devices"].items() if "iOS" in os for d in devices if d["name"].startswith("iPhone 17")))')
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$stage"
data=$(xcrun simctl get_app_container "$device" org.swiftgram.SnowScene data)
xcrun simctl launch "$device" org.swiftgram.SnowScene
wait_for_marker() {
  local marker="$data/Documents/$1"
  for i in {1..300}; do
    if [[ -s "$marker" ]]; then cat "$marker"; echo; return 0; fi
    sleep 1
  done
  echo "Timed out waiting for $1 in simulator" >&2
  return 1
}
wait_for_marker ready
xcrun simctl io "$device" recordVideo --codec=h264 --force "$RUNNER_TEMP/snow.mp4" > "$RUNNER_TEMP/record.log" 2>&1 &
rec=$!
trap 'kill -INT "$rec" 2>/dev/null || true' EXIT
for i in {1..300}; do
  if grep -q 'Recording started' "$RUNNER_TEMP/record.log"; then break; fi
  sleep 0.1
done
kill -0 "$rec"
touch "$data/Documents/begin"
wait_for_marker done
sleep 1
kill -INT "$rec"
wait "$rec"
trap - EXIT
test -s "$RUNNER_TEMP/snow.mp4"
grep -q 'landed=true melted=true' "$data/Documents/done"
