#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:?Usage: package_unsigned_ipa.sh <path/to/Zenith.app> [output.ipa]}"
OUT_IPA="${2:-Zenith-iOS-unsigned.ipa}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: App bundle not found at $APP_PATH" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$WORK_DIR/Payload"
cp -R "$APP_PATH" "$WORK_DIR/Payload/Zenith.app"

# Strip any stale signature metadata for clean sideloading (AltStore/SideStore/ESign/LiveContainer)
rm -rf "$WORK_DIR/Payload/Zenith.app/_CodeSignature" \
       "$WORK_DIR/Payload/Zenith.app/embedded.mobileprovision"

# Optional pseudo-signing with ldid when installed (helps TrollStore / LiveContainer)
if command -v ldid >/dev/null 2>&1; then
  echo "==> Pseudo-signing with ldid..."
  ldid -S "$WORK_DIR/Payload/Zenith.app" || true
fi

OUT_ABS="$(cd "$(dirname "$OUT_IPA")" && pwd)/$(basename "$OUT_IPA")"
rm -f "$OUT_ABS"
(cd "$WORK_DIR" && zip -qry "$OUT_ABS" Payload)

echo "==> Packaged unsigned IPA: $OUT_ABS"
ls -lh "$OUT_ABS"
