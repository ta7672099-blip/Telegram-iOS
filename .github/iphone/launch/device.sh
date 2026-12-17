#!/bin/bash
set -euo pipefail
if [[ "${1:-}" == preinstalled ]]; then
    xcrun simctl list devices available -j | python3 -c '
import json,sys
print(next(d["udid"] for os,devices in json.load(sys.stdin)["devices"].items() if "iOS" in os for d in devices if d["name"].startswith("iPhone 17")))'
    exit
fi
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
available = [r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and "iOS-" in r["identifier"]]
print(max(available, key=lambda r: (r["version"] == "26.2", tuple(map(int, r["version"].split(".")))))["identifier"])')
echo "Testing iPhone 15 Pro with $runtime" >&2
xcrun simctl create "Swiftgram 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$runtime"
