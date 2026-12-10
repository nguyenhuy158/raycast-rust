#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="target/Raycast Rust.app"
bindings="target/swift-bindings"
mkdir -p "$bindings" "$app/Contents/MacOS"
cargo build --locked --release --lib
cargo run --quiet --locked --features bindings --bin uniffi-bindgen -- generate --library target/release/liblauncher_core.dylib --language swift --out-dir "$bindings"
swiftc -O -I "$bindings" -Xcc "-fmodule-map-file=$bindings/launcher_coreFFI.modulemap" "$bindings/launcher_core.swift" macos/*.swift target/release/liblauncher_core.a -o "$app/Contents/MacOS/raycast-rust"
mkdir -p "$app/Contents/Resources"
cp macos/AppIcon.icns "$app/Contents/Resources/"
cp data/emoji/LICENSE "$app/Contents/Resources/Unicode-Emoji-LICENSE"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
