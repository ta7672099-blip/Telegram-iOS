#!/bin/bash
set -euo pipefail
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
available = [r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and "iOS-" in r["identifier"]]
print(max(available, key=lambda r: (r["version"] == "26.2", tuple(map(int, r["version"].split(".")))))["identifier"])')
echo "Testing iPhone 15 Pro with $runtime" >&2
xcrun simctl create "Swiftgram 15 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro "$runtime"
