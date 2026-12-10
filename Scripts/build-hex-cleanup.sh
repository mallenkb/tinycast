#!/bin/bash
set -euo pipefail
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
root="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
crate="$root/Scripts/hex-cleanup"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/build/hex-cleanup}"
export MACOSX_DEPLOYMENT_TARGET=26.0
mkdir -p "$CARGO_TARGET_DIR"
slices=()
for arch in ${ARCHS:-$(uname -m)}; do
    case "$arch" in
        arm64) triple=aarch64-apple-darwin ;;
        x86_64) triple=x86_64-apple-darwin ;;
        *) echo "Unsupported Hex cleanup architecture $arch" >&2; exit 1 ;;
    esac
    cargo build --quiet --locked --release -j 2 --manifest-path "$crate/Cargo.toml" --target "$triple"
    dir="$CARGO_TARGET_DIR/$triple/release"
    lib="$dir/TinycastHexCleanup.dylib"
    archive="$dir/libtinycast_hex_cleanup.a"
    if [[ ! -f "$lib" || "$archive" -nt "$lib" || "$crate/CoreMLBridge.swift" -nt "$lib" || "$0" -nt "$lib" ]]; then
        xcrun swiftc -O -swift-version 6 -target "$arch-apple-macos26.0" -emit-library "$crate/CoreMLBridge.swift" \
            -framework ApplicationServices -Xlinker -force_load -Xlinker "$archive" -Xlinker -install_name -Xlinker @rpath/TinycastHexCleanup.dylib -o "$lib"
    fi
    slices+=("$lib")
done
if [[ -n "${TARGET_BUILD_DIR:-}" ]]; then
    dest="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
    mkdir -p "$dest"
    stage="$(mktemp -d "$dest/.hex.XXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    xcrun lipo -create "${slices[@]}" -output "$stage/TinycastHexCleanup.dylib"
    if [[ "${CODE_SIGNING_ALLOWED:-NO}" == YES ]]; then
        codesign --force --options runtime --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$stage/TinycastHexCleanup.dylib"
    fi
    mv -f "$stage/TinycastHexCleanup.dylib" "$dest/TinycastHexCleanup.dylib"
fi
