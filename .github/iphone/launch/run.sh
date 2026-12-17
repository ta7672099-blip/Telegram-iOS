#!/bin/bash
set -euo pipefail

# A clean installation should progress from launch to the welcome screen with
# the plane, the Telegram title and Start Messaging. A second cold start must
# render the same button using the existing database key. No login or chat data.
out="$RUNNER_TEMP/launch"
mkdir -p "$out" "$RUNNER_TEMP/sim-stage"
ditto -x -k bazel-bin/Telegram/Swiftgram.ipa "$RUNNER_TEMP/sim-stage"
app=$(find "$RUNNER_TEMP/sim-stage/Payload" -maxdepth 1 -name '*.app' -type d -print -quit)
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist")
xcrun vtool -show-build "$app/$executable" | grep IOSSIMULATOR
xcrun --sdk macosx swiftc .github/iphone/launch/Welcome.swift -o "$RUNNER_TEMP/welcome"
device=$(bash .github/iphone/launch/device.sh "${1:-}")
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
data=$(xcrun simctl get_app_container "$device" "$bundle" data)
key="$data/Library/Application Support/SwiftgramStandalone/telegram-data/.tempkey"

recording=
finish_recording() {
    if [[ -n "$recording" ]]; then
        kill -INT "$recording" 2>/dev/null || true
        wait "$recording" || true
        recording=
    fi
}
trap finish_recording EXIT
for pass in first relaunch; do
    xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/$pass.mp4" > "$RUNNER_TEMP/record.log" 2>&1 &
    recording=$!
    for i in {1..100}; do
        if grep -q 'Recording started' "$RUNNER_TEMP/record.log"; then break; fi
        sleep 0.1
    done
    if ! bash .github/iphone/launch/start.sh "$device" "$bundle" --sg-no-app-group -AppleLanguages '(en)'; then
        finish_recording
        if [[ "$pass" == first && "${1:-}" != preinstalled ]]; then
            echo "SpringBoard could not launch on this runtime. Trying a preinstalled iPhone simulator."
            xcrun simctl shutdown "$device" || true
            exec bash "$0" preinstalled
        fi
        exit 1
    fi
    ready=false
    for attempt in {1..36}; do
        sleep 5
        xcrun simctl io "$device" screenshot "$out/$pass.png"
        if "$RUNNER_TEMP/welcome" "$out/$pass.png"; then
            ready=true
            break
        fi
    done
    sleep 2
    finish_recording
    if [[ "$ready" != true ]]; then
        xcrun simctl spawn "$device" log show --last 5m --style compact \
          --predicate 'eventMessage CONTAINS "[SG.Launch]"' | tail -20 || true
        exit 1
    fi
    test "$(stat -f%z "$key")" = 48
    if [[ "$pass" == first ]]; then
        cp "$key" "$RUNNER_TEMP/initial-key"
    else
        cmp -s "$key" "$RUNNER_TEMP/initial-key"
        echo 'PASS: private database encryption key survives relaunch'
    fi
    xcrun simctl terminate "$device" "$bundle"
done
