#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-all}" in
    all) modes=(advanced hexV31 emberon2) ;;
    advanced|hexV31|emberon2) modes=("$1") ;;
    *) echo "Usage: $0 [advanced|hexV31|emberon2]" >&2; exit 2 ;;
esac
derived="${TINYCAST_BENCH_BUILD:-$PWD/build/cleanup-benchmark}"
nice -n 15 xcodebuild -quiet -jobs 2 -scheme Tinycast -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES SWIFT_OPTIMIZATION_LEVEL=-O build

products="$derived/Build/Products/Debug"
host="$products/Tinycast Dev.app/Contents"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
bench="$work/Bench.app/Contents"
mkdir -p "$bench/MacOS"
cat > "$bench/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.local.hexcleanupbench</string>
<key>CFBundleExecutable</key><string>benchmark</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
for folder in Helpers Frameworks Resources; do ln -s "$host/$folder" "$bench/$folder"; done
arch="$(uname -m)"
objects="$derived/Build/Intermediates.noindex/Tinycast.build/Debug/Tinycast.build/Objects-normal/$arch"
runtime="$bench/MacOS/libCleanupBenchmark.dylib"
xcrun clang -dynamiclib -arch "$arch" -mmacosx-version-min=26.0 -isysroot "$(xcrun --show-sdk-path)" \
    -filelist "$objects/Tinycast Dev.LinkFileList" -L"$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx" \
    -install_name @executable_path/libCleanupBenchmark.dylib -o "$runtime"
xcrun swiftc -O -target "$arch-apple-macos26.0" -parse-as-library -swift-version 6 \
    -I "$products" "$runtime" Tests/dictation-cleanup-benchmark.swift -o "$bench/MacOS/benchmark"
for mode in "${modes[@]}"; do
    echo "$mode"
    nice -n 15 "$bench/MacOS/benchmark" "$mode"
done
