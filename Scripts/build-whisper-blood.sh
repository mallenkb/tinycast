#!/bin/bash
set -euo pipefail

revision=9d2bb14a1a004902de43393d4eced2e2a5d3d0c3
version=0.0.22
root="$TARGET_TEMP_DIR/whisper-blood"
mkdir -p "$root" "$DERIVED_FILE_DIR"
stage=$(mktemp -d "$root/build.XXXXXX")
trap 'rm -rf "$stage"' EXIT

fetch() {
    if [[ ! -f "$root/$1" ]]; then
        curl -fsSL --retry 3 "$2" -o "$stage/$1"
        echo "$3  $stage/$1" | shasum -a 256 -c -
        mv "$stage/$1" "$root/$1"
    else
        echo "$3  $root/$1" | shasum -a 256 -c -
    fi
}

fetch "$revision.tar.gz" "https://codeload.github.com/Heman10x-NGU/whisper.blood/tar.gz/$revision" \
    f356a4b280cb388027f7c7f167f5c33ed00ef0594273520c749e91fb53251bc1
fetch "blood-$version.tar.gz" \
    "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-macos-arm64.tar.gz" \
    c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
export BLOOD_HOME="$stage/compiler"
mkdir "$BLOOD_HOME" "$stage/source"
tar -xzf "$root/blood-$version.tar.gz" -C "$BLOOD_HOME"
tar -xzf "$root/$revision.tar.gz" --strip-components=1 -C "$stage/source"
cd "$stage/source"
patch -p1 < "$SRCROOT/Scripts/whisper-blood-pcm.patch"
"$BLOOD_HOME/blood" build wb.main --release -o "$DERIVED_FILE_DIR/TinycastWhisper"
