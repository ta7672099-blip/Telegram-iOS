#!/bin/bash
set -euo pipefail

out="$RUNNER_TEMP/chat-recording"
mkdir -p "$out" "$RUNNER_TEMP/chat-stage"
ditto -x -k bazel-bin/Tests/WidgetHarness/WidgetHarness.ipa "$RUNNER_TEMP/chat-stage"
app="$RUNNER_TEMP/chat-stage/Payload/WidgetHarness.app"
bundle=org.telegram.WidgetHarness
xcrun vtool -show-build "$app/WidgetHarness" | grep IOSSIMULATOR
device=$(bash .github/iphone/visual/device.sh preinstalled)
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
data=$(xcrun simctl get_app_container "$device" "$bundle" data)
for attempt in 1 2 3; do
    if xcrun simctl launch "$device" "$bundle" -harness-theme dark -snow-chat; then break; fi
    sleep 10
done

wait_for_marker() {
    local marker="$data/Documents/$1"
    for i in {1..420}; do
        if [[ -s "$marker" ]]; then cat "$marker"; echo; return 0; fi
        sleep 1
        if (( i % 30 == 0 )); then
            if ! xcrun simctl spawn "$device" launchctl list | grep -F "$bundle" > /dev/null; then break; fi
        fi
    done
    echo "Missing marker $1"
    xcrun simctl io "$device" screenshot "$out/failure.png" || true
    xcrun simctl spawn "$device" log show --last 5m --style compact --predicate 'process == "WidgetHarness"' | tail -50 || true
    find "$HOME/Library/Logs/DiagnosticReports" -name 'WidgetHarness*.ips' -exec head -c 7000 {} \; || true
    return 1
}
wait_for_marker ready
sleep 3
xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/Swiftgram-snow.mp4" > "$RUNNER_TEMP/record.log" 2>&1 &
rec=$!
trap 'kill -INT "$rec" 2>/dev/null || true' EXIT
for i in {1..300}; do
    if grep -q 'Recording started' "$RUNNER_TEMP/record.log"; then break; fi
    sleep 0.1
done
kill -0 "$rec"
touch "$data/Documents/begin"
wait_for_marker done
kill -INT "$rec"
wait "$rec"
trap - EXIT
wait_for_marker cleared
test -s "$out/Swiftgram-snow.mp4"
grep -q 'incoming=true outgoing=true melting=true follows=true' "$data/Documents/cleared"
