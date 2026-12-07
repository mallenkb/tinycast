#!/bin/bash
set -euo pipefail

revision=db11cbe26a9dab8fa2aa15af8bd40fcccc312a0c
digest=b28886786b4d68fd25dee695dbb8ed1498ebcf558b87b4922335beaa84ada00b
runtime="$TARGET_TEMP_DIR/tstt-$revision"
mkdir -p "$runtime" "$DERIVED_FILE_DIR"
if [[ ! -d "$runtime/source" ]]; then
    staging=$(mktemp -d "$runtime/fetch.XXXXXX")
    trap 'rm -rf "$staging"' EXIT
    curl -fsSL --retry 3 "https://codeload.github.com/spelabs-ai/tstt/tar.gz/$revision" -o "$staging/source.tar.gz"
    echo "$digest  $staging/source.tar.gz" | shasum -a 256 -c -
    mkdir "$staging/source"
    tar -xzf "$staging/source.tar.gz" --strip-components=1 -C "$staging/source"
    mv "$staging/source" "$runtime/source"
fi

slices=()
for arch in $ARCHS; do
    build="$runtime/$arch"
    mkdir -p "$build"
    ln -sfn "$runtime/source/src" "$build/src"
    make -C "$build" -f "$runtime/source/Makefile" -j 2 ARCH="$arch" \
        CC="xcrun clang -arch $arch -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" build/libtstt.a
    slices+=("$build/build/libtstt.a")
done
xcrun lipo -create "${slices[@]}" -output "$DERIVED_FILE_DIR/libtstt.a"
cp "$runtime/source/src/tstt.h" "$DERIVED_FILE_DIR/tstt.h"
