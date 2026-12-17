#!/bin/bash
set -euo pipefail
sudo xcode-select --switch /Applications/Xcode_26.6.app/Contents/Developer
stage="$RUNNER_TEMP/StorageProbe.app"
mkdir -p "$stage"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
target="$(uname -m)-apple-ios15.0-simulator"
swift=(xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target "$target" -parse-as-library)
"${swift[@]}" -module-name SwiftSignalKit -emit-module -emit-module-path "$RUNNER_TEMP/SwiftSignalKit.swiftmodule" \
    -emit-library -static -o "$RUNNER_TEMP/libSwiftSignalKit.a" \
    submodules/SSignalKit/SwiftSignalKit/Source/*.swift Swiftgram/SGSwiftSignalKit/Sources/*.swift
headers=submodules/BuildConfig/PublicHeaders
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target "$target" -I"$headers" -fobjc-arc -fmodules \
    '-DAPP_SG_CONFIG=""' '-DAPP_CONFIG_API_HASH=""' '-DAPP_SPECIFIC_URL_SCHEME="sgprobe"' \
    -DAPP_CONFIG_API_ID=0 -DAPP_CONFIG_IS_INTERNAL_BUILD=0 -DAPP_CONFIG_IS_APPSTORE_BUILD=0 \
    -DAPP_CONFIG_APPSTORE_ID=0 -DAPP_CONFIG_IS_ICLOUD_ENABLED=0 -DAPP_CONFIG_IS_SIRI_ENABLED=0 \
    -c submodules/BuildConfig/Sources/BuildConfig.m -o "$RUNNER_TEMP/BuildConfig.o"
python3 - "$stage" "$RUNNER_TEMP" <<'PY'
import plistlib, sys, pathlib
bundle = 'org.swiftgram.StorageProbe'
info = dict(CFBundleIdentifier=bundle, CFBundleName="StorageProbe", CFBundleExecutable="StorageProbe",
            CFBundleVersion="1", CFBundleShortVersionString="1.0", CFBundlePackageType="APPL",
            UILaunchScreen={}, MinimumOSVersion="15.0", UIDeviceFamily=[1])
pathlib.Path(sys.argv[1], 'Info.plist').write_bytes(plistlib.dumps(info))
pathlib.Path(sys.argv[2], 'probe.plist').write_bytes(plistlib.dumps({"application-identifier": 'SIMULATOR0.' + bundle}))
PY
"${swift[@]}" -I "$RUNNER_TEMP" -L "$RUNNER_TEMP" -lSwiftSignalKit -framework Security \
    -import-objc-header "$headers/BuildConfig/BuildConfig.h" "$RUNNER_TEMP/BuildConfig.o" \
    Swiftgram/SGAppGroupIdentifier/Sources/*.swift submodules/PasscodeCore/Sources/{Passcode,PasscodeCrypto}.swift \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$RUNNER_TEMP/probe.plist" \
    .github/iphone/launch/StorageProbe.swift -o "$stage/StorageProbe"
codesign --force --sign - "$stage"
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
print(next(d["udid"] for os,devices in json.load(sys.stdin)["devices"].items() if "iOS" in os for d in devices if d["name"].startswith("iPhone 17")))')
diagnostics() {
    xcrun simctl spawn "$device" log show --last 4m --style compact --predicate 'eventMessage CONTAINS[c] "StorageProbe"' 2>/dev/null | tail -20 || true
}
trap diagnostics ERR
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$stage"
data=$(xcrun simctl get_app_container "$device" org.swiftgram.StorageProbe data)
for step in first second; do
    bash .github/iphone/launch/start.sh "$device" org.swiftgram.StorageProbe --sg-no-app-group "${flag:---first}"
    file="$data/Documents/$step"
    for i in {1..150}; do
        if [[ -s "$file" ]]; then break; fi
        sleep 1
    done
    cat "$file"; echo
    grep -q '^PASS:' "$file"
    xcrun simctl terminate "$device" org.swiftgram.StorageProbe
    flag=--relaunch
done
