#!/bin/bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
revision=328e046a018610c4ac0354b1cc0d6fe2a9694f8e
ggml=1c9bc9943061adb75142f0b1385f779c76379539
runtime="$TARGET_TEMP_DIR/Nano-$revision-$ggml"
source="$runtime/source"
mkdir -p "$runtime" "$DERIVED_FILE_DIR"

fetch() {
    local repository=$1 commit=$2 digest=$3 destination=$4
    local archive="$runtime/$repository.tar.gz"
    curl -fsSL --retry 3 "https://codeload.github.com/CrispStrobe/$repository/tar.gz/$commit" -o "$archive"
    echo "$digest  $archive" | shasum -a 256 -c -
    tar -xzf "$archive" --strip-components=1 -C "$destination"
    rm "$archive"
}

if [[ ! -d "$source" ]]; then
    staging=$(mktemp -d "$runtime/fetch.XXXXXX")
    trap 'rm -rf "$staging"' EXIT
    fetch CrispASR "$revision" fc15d32714340df465a8e8c61f9fe82a4b16c15f4890a16d8218a638e5ec1a3d "$staging"
    fetch ggml "$ggml" fbac858f7c0b331a5bd07d699917df96f5398b5e914256fe9efd1dde0953a0de "$staging/ggml"
    mv "$staging" "$source"
fi

# The pinned ggml release predates Metal's replacement for fastMathEnabled.
metal="$source/ggml/src/ggml-metal/ggml-metal-device.m"
if grep -q 'options.fastMathEnabled = NO;' "$metal"; then
    sed -i '' 's/options.fastMathEnabled = NO;/options.mathMode = MTLMathModeSafe;/' "$metal"
fi

slices=()
for arch in $ARCHS; do
    build="$runtime/$arch"
    options=(-DGGML_NATIVE=OFF)
    if [[ "$arch" == arm64 ]]; then
        options+=(-DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16)
    fi
    cmake -S "$source" -B "$build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
        -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
        -DCRISPASR_BUILD_TESTS=OFF -DCRISPASR_BUILD_EXAMPLES=OFF -DCRISPASR_BUILD_SERVER=OFF \
        -DCRISPASR_NO_C2PA_NATIVE=ON -DCRISPASR_ALL_WARNINGS=OFF -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF \
        -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON "${options[@]}"
    cmake --build "$build" --target cohere_v2 -j 4
    xcrun libtool -static -no_warning_for_no_symbols -o "$build/libNano.a" \
        "$build"/src/lib{cohere_v2,crispasr-core,ctc-align}.a \
        "$build"/ggml/src/libggml*.a "$build"/ggml/src/ggml-*/libggml-*.a
    slices+=("$build/libNano.a")
done

lipo -create "${slices[@]}" -output "$DERIVED_FILE_DIR/libNano.a"
sed '/^#pragma once$/d' "$source/src/cohere_v2.h" > "$DERIVED_FILE_DIR/cohere_v2.h"
