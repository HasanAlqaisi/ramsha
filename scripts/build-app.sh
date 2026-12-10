#!/usr/bin/env bash
# Builds and signs Ramsha.app.
#
#   scripts/build-app.sh [--universal] [--out DIR]
#
#   --universal  Apple Silicon + Intel in one app (what releases ship). Default: this Mac's chip only.
#   --out DIR    Where Ramsha.app goes. Default: .build/app
#
# Version: the VERSION file (e.g. 1.2.0). Build number: the commit count, so every release is higher.
# Signing: the "Ramsha Code Signing" certificate in your keychain (made once; see RELEASING.md). Signing
# every build with the same certificate lets macOS remember Ramsha's permissions across updates.
# Without it the build is ad-hoc signed, which is fine for trying things out locally.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/.build/app"
UNIVERSAL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal) UNIVERSAL=1 ;;
    --out) OUT_DIR="$2"; shift ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

cd "$ROOT_DIR"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="${RAMSHA_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
IDENTITY="${RAMSHA_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk -F'"' '/"Ramsha Code Signing"/ {split($0, a, " "); print a[2]; exit}')"
fi
if [[ -z "$IDENTITY" ]]; then
  echo "    Note: no \"Ramsha Code Signing\" certificate found, so this build is ad-hoc signed."
  IDENTITY="-"
fi

echo "    Compiling Ramsha $VERSION ($BUILD)..."
if [[ $UNIVERSAL == 1 ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  ARCHS=(arm64 x86_64)
else
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  ARCHS=("$(uname -m)")
fi

APP="$OUT_DIR/Ramsha.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$BIN_DIR/Ramsha" "$APP/Contents/MacOS/Ramsha"
strip -x "$APP/Contents/MacOS/Ramsha"   # drop debug symbols; must happen before signing

cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"

cp Resources/Assets.car Resources/Ramsha.icns Resources/RamshaGlyph-*Template*.png \
   Resources/setup.sh "$APP/Contents/Resources/"
cp -R Resources/TourDemos "$APP/Contents/Resources/"
# Readex Pro (SIL OFL) for the tour titles; macOS loads it via ATSApplicationFontsPath.
cp -R Resources/Fonts "$APP/Contents/Resources/"

# Sparkle (automatic updates). Ramsha isn't sandboxed, so Sparkle's XPC helpers aren't needed.
SPARKLE="$(find .build/artifacts -path '*Sparkle.xcframework/macos-*/Sparkle.framework' -maxdepth 6 | head -1)"
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" \
       "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"

echo "    Building the Share extension..."
APPEX="$APP/Contents/PlugIns/RamshaShare.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp Extensions/Share/Info.plist "$APPEX/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APPEX/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APPEX/Contents/Info.plist"
cp Resources/Ramsha.icns "$APPEX/Contents/Resources/"
SLICES=()
for arch in "${ARCHS[@]}"; do
  swiftc -O -parse-as-library -module-name RamshaShare -target "$arch-apple-macos13.0" \
    -Xlinker -e -Xlinker _NSExtensionMain -framework AppKit \
    Extensions/Share/ShareViewController.swift -o "$OUT_DIR/RamshaShare-$arch"
  SLICES+=("$OUT_DIR/RamshaShare-$arch")
done
lipo -create "${SLICES[@]}" -output "$APPEX/Contents/MacOS/RamshaShare"
rm -f "${SLICES[@]}"

echo "    Signing..."
sign() { codesign --force --sign "$IDENTITY" --timestamp=none "$@" 2>&1 | grep -v "replacing existing signature" || true; }
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
sign "$FW/Autoupdate"
sign "$FW/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign --entitlements Extensions/Share/Share.entitlements "$APPEX"   # extensions must be sandboxed
sign "$APP"
codesign --verify --deep --strict "$APP"

echo "    Built $APP"
