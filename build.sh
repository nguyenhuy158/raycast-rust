#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="target/Raycast Rust.app"
cargo build --release --locked
mkdir -p "$app/Contents/MacOS"
cp target/release/raycast-rust "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
