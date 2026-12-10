#!/usr/bin/env bash
# Rebuilds the app icon from Resources/Ramsha.icon (an Icon Composer file; open it in Icon Composer to edit).
# Writes Resources/Assets.car (the layered Liquid Glass icon macOS 26 uses) and Resources/Ramsha.icns
# (the flat fallback for macOS 13-15 and the Share extension). Needs Xcode 26 or later.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
xcrun actool "$ROOT_DIR/Resources/Ramsha.icon" --compile "$OUT" --platform macosx \
  --minimum-deployment-target 13.0 --app-icon Ramsha --output-partial-info-plist "$OUT/partial.plist" >/dev/null
cp "$OUT/Assets.car" "$OUT/Ramsha.icns" "$ROOT_DIR/Resources/"
echo "Updated Resources/Assets.car and Resources/Ramsha.icns"
