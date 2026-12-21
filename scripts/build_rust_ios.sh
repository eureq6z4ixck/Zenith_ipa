#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$ROOT_DIR/native/zenith_dsp"
OUT_DIR="$ROOT_DIR/Build"
XCFRAMEWORK_PATH="$OUT_DIR/ZenithDSP.xcframework"

echo "==> Building Zenith Rust DSP (zenith_dsp) for iOS device & simulator..."
rustup target add aarch64-apple-ios aarch64-apple-ios-sim

cargo build --manifest-path "$RUST_DIR/Cargo.toml" --release --target aarch64-apple-ios
cargo build --manifest-path "$RUST_DIR/Cargo.toml" --release --target aarch64-apple-ios-sim

rm -rf "$XCFRAMEWORK_PATH"
mkdir -p "$OUT_DIR"

xcodebuild -create-xcframework \
  -library "$RUST_DIR/target/aarch64-apple-ios/release/libzenith_dsp.a" \
  -headers "$RUST_DIR/include" \
  -library "$RUST_DIR/target/aarch64-apple-ios-sim/release/libzenith_dsp.a" \
  -headers "$RUST_DIR/include" \
  -output "$XCFRAMEWORK_PATH"

echo "==> Created $XCFRAMEWORK_PATH"
