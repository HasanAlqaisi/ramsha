#!/usr/bin/env bash
# For development: builds Ramsha from this checkout and installs it to ~/Applications.
# Users install a release with the one-line command instead (see docs/install.sh).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$HOME/Applications/Ramsha.app"

echo "1/3 Building Ramsha..."
"$ROOT_DIR/scripts/build-app.sh" --out "$ROOT_DIR/.build/app"

echo "2/3 Installing $APP_DIR..."
# Quit a running copy (it lives in the menu bar) before replacing it.
pkill -x Ramsha 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$APP_DIR"
ditto "$ROOT_DIR/.build/app/Ramsha.app" "$APP_DIR"

echo "3/3 Connecting Ramsha to macOS..."
"$APP_DIR/Contents/Resources/setup.sh"

# Start Ramsha in the menu bar.
open -g "$APP_DIR"

echo ""
echo "Done! Installed $APP_DIR"
echo ""
echo "Usage:"
echo "  1. Open LocalSend on your Android phone (same Wi-Fi, Encryption on)."
echo "  2. Click the Ramsha icon in the menu bar, or open Ramsha, and set up My Phone."
echo "  3. Finder: select files and press Control-Command-P to send straight to My Phone."
echo "  4. Anywhere: press Control-Command-V to send your clipboard (text, image or files)."
echo "  5. Share menu: choose 'Send to My Phone' (enable it in System Settings > General > Login Items & Extensions > Sharing if missing)."
echo "  6. Phone offline? Sends wait in the menu bar and go automatically when LocalSend opens on your phone."
echo "  7. Receive: send from LocalSend on your phone to this Mac; accept the prompt and files land in Downloads."
