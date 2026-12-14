#!/usr/bin/env bash
# Builds the Rust core for iOS and generates UniFFI Swift bindings.
# Usage: ./scripts/build-core.sh [--simulator]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_LIB="$ROOT/build/ios"
OUT_SWIFT="$ROOT/ios/LiquidGlass/Generated"

TARGET="aarch64-apple-ios"
PROFILE_DIR="release"
if [[ "${1:-}" == "--simulator" ]]; then
  TARGET="aarch64-apple-ios-sim"
  PROFILE_DIR="debug"
fi

rustup target add "$TARGET" >/dev/null

mkdir -p "$OUT_LIB" "$OUT_SWIFT"

cd "$ROOT/core"
if [[ "${1:-}" == "--simulator" ]]; then
  cargo build --target "$TARGET"
else
  cargo build --release --target "$TARGET"
fi

LIB="$ROOT/core/target/$TARGET/$PROFILE_DIR/libliquidcore.a"
test -f "$LIB"

cp "$LIB" "$OUT_LIB/libliquidcore.a"

cargo run --quiet --bin uniffi-bindgen -- \
  generate --library "$LIB" --language swift --out-dir "$OUT_SWIFT"

# SWIFT_INCLUDE_PATHS expects a directory with a `module.modulemap`.
if [[ -f "$OUT_SWIFT/LiquidCoreFFI.modulemap" ]]; then
  mv "$OUT_SWIFT/LiquidCoreFFI.modulemap" "$OUT_SWIFT/module.modulemap"
fi

echo "Core ready: $OUT_LIB/libliquidcore.a"
echo "Bindings:   $OUT_SWIFT"
