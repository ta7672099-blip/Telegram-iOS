#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
swiftc -warnings-as-errors -parse-as-library \
    Swiftgram/SGAppGroupIdentifier/Sources/*.swift \
    Swiftgram/SGSimpleSettings/Sources/PersonalAppearance.swift \
    submodules/TelegramUI/Sources/{ChatSnowfall,DeletionMarkers}.swift \
    submodules/SaveToCameraRoll/Sources/PhotoExportPolicy.swift \
    .github/iphone/PersonalTests.swift -o "$tmp/PersonalTests"
HOME="$tmp" XDG_CONFIG_HOME="$tmp" "$tmp/PersonalTests"
