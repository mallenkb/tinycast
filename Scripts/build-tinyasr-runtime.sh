#!/bin/bash
set -euo pipefail
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
runtime="$TARGET_TEMP_DIR/tinyasr-$revision"
mkdir -p "$runtime" "$DERIVED_FILE_DIR"
if [[ ! -d "$runtime/source" ]]; then
    stage=$(mktemp -d "$runtime/fetch.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    # Skip the model packs and training data in the upstream repository.
    git init -q "$stage"
    git -C "$stage" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$stage" config remote.origin.promisor true
    git -C "$stage" config remote.origin.partialclonefilter blob:none
    git -C "$stage" fetch -q --no-tags --depth=1 --filter=blob:none origin "$revision"
    git -C "$stage" checkout -q "$revision" -- Cargo.toml src include LICENSE README.md
    mkdir "$stage/source"
    mv "$stage"/{Cargo.toml,src,include,LICENSE,README.md} "$stage/source/"
    mv "$stage/source" "$runtime/"
fi

export CARGO_TARGET_DIR="$runtime/target"
cargo build --quiet --offline --release --features c-api --target aarch64-apple-darwin \
    --manifest-path "$runtime/source/Cargo.toml"
cp "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/libtinyasr.a" "$DERIVED_FILE_DIR/"
cp "$runtime/source/include/tinyasr.h" "$DERIVED_FILE_DIR/"
