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
    # Wait for progress, not a fixed wall clock. On a shared Intel runner a
    # single rendered frame can take seconds despite a healthy simulator.
    local previous=-1
    local stalls=0
    for i in {1..2400}; do
        if [[ -s "$marker" ]]; then cat "$marker"; echo; return 0; fi
        sleep 1
        if (( i % 30 == 0 )); then
            local count
            count=$(find "$data/Documents" -name 'chat-*.png' | wc -l)
            echo "Waiting for $1, captured $count of 271 frames"
            if (( count > previous )); then
                previous=$count
                stalls=0
            else
                stalls=$((stalls+1))
            fi
            if (( stalls > 20 )); then break; fi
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
source .github/iphone/visual/video.sh
record_scene "$RUNNER_TEMP/real-time.mp4"
wait_for_marker cleared
if ! swift .github/iphone/visual/EncodeChat.swift "$data/Documents" "$out/Swiftgram-snow.mp4"; then
    command -v ffmpeg || brew install ffmpeg
    ffmpeg -y -loglevel error -framerate 30 -i "$data/Documents/chat-%03d.png" -pix_fmt yuv420p -c:v libx264 -crf 16 "$out/Swiftgram-snow.mp4"
fi
swift .github/iphone/visual/CheckRecording.swift "$out/Swiftgram-snow.mp4" 271
grep -q 'incoming=true outgoing=true melting=true follows=true' "$data/Documents/cleared"
