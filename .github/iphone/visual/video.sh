#!/bin/bash
# Source after the simulator app has written its ready marker. A busy runner can
# spend over a minute starting simctl. Never advance the scene before it is ready.
record_scene() (
    local output=$1
    xcrun simctl io "$device" recordVideo --codec=h264 --force "$output" > "$RUNNER_TEMP/record.log" 2>&1 &
    local rec=$!
    trap 'kill -INT "$rec" 2>/dev/null || true' EXIT
    local ready=false
    for i in {1..300}; do
        if grep -Fq 'Recording started' "$RUNNER_TEMP/record.log"; then
            ready=true
            break
        fi
        if ! kill -0 "$rec" 2>/dev/null; then break; fi
        sleep 1
    done
    cat "$RUNNER_TEMP/record.log"
    if [[ "$ready" != true ]]; then
        echo 'Simulator did not report a started recording' >&2
        return 1
    fi
    touch "$data/Documents/begin"
    wait_for_marker done
    sleep 1
    kill -INT "$rec"
    wait "$rec"
    trap - EXIT
    swift .github/iphone/visual/CheckRecording.swift "$output"
)
