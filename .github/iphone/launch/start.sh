#!/bin/bash
set -euo pipefail
# SpringBoard on fresh Intel VMs may still deny opening the app after bootstatus.
# Retry only launch-service failures. A running process must pass without retries.
for try in 1 2 3; do
    if xcrun simctl launch "$@"; then exit 0; fi
    sleep 15
done
exit 1
