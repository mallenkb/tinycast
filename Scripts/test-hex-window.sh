#!/bin/bash
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 Tinycast.app cleanup-v3-directory" >&2
    exit 2
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
bundle="$work/Reader.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Frameworks"
cp "$1/Contents/Frameworks/TinycastHexCleanup.dylib" "$bundle/Frameworks/"
/usr/libexec/PlistBuddy -c 'Add CFBundleExecutable string reader' \
    -c 'Add CFBundleIdentifier string org.local.tinycast.window-test' \
    -c 'Add CFBundlePackageType string APPL' "$bundle/Info.plist" >/dev/null
nice -n 15 xcrun swiftc "$root/Tests/Fixtures/HexWindow/main.swift" -o "$work/fixture"
nice -n 15 xcrun swiftc -O -swift-version 6 -parse-as-library \
    "$root"/Tinycast/Features/Dictation/Service/HexCleanup/*.swift \
    "$root/Tests/Fixtures/HexWindow/verify.swift" -o "$bundle/MacOS/reader"
nice -n 15 "$bundle/MacOS/reader" "$work/fixture" "$2"
