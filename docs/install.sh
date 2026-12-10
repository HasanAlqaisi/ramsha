#!/bin/bash
# Installs the latest Ramsha:
#   curl -fsSL https://hasanalqaisi.github.io/ramsha/install.sh | bash
#
# Downloads Ramsha.zip from the latest GitHub release, checks it's signed with Ramsha's certificate,
# puts Ramsha.app in ~/Applications (so updates install without a password), connects it to Finder,
# the Share menu and Services, and starts it. Run it again any time to reinstall.
# Everything is inside main(), so nothing runs if the download of this script is cut short.

main() {
  set -euo pipefail

  local zip_url="${RAMSHA_ZIP_URL:-https://github.com/HasanAlqaisi/ramsha/releases/latest/download/Ramsha.zip}"
  # Ramsha's signing certificate. Releases signed with anything else are refused.
  local cert_sha1="0d20c44e7ca1373ded06396d9ba7cbd3173466e4"
  local dest="$HOME/Applications"
  local app="$dest/Ramsha.app"

  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Ramsha is a Mac app. Run this on a Mac." >&2; exit 1
  fi
  local major
  major="$(sw_vers -productVersion | cut -d. -f1)"
  if (( major < 13 )); then
    echo "Ramsha needs macOS 13 Ventura or later. This Mac has $(sw_vers -productVersion)." >&2; exit 1
  fi

  local tmp
  tmp="$(mktemp -d)"
  trap "rm -rf '$tmp'" EXIT

  echo "Downloading Ramsha..."
  curl -fL --progress-bar "$zip_url" -o "$tmp/Ramsha.zip"
  ditto -x -k "$tmp/Ramsha.zip" "$tmp"
  if [[ ! -d "$tmp/Ramsha.app" ]]; then
    echo "The download didn't contain Ramsha.app. Please try again." >&2; exit 1
  fi

  echo "Checking the signature..."
  if ! codesign --verify --deep --strict "$tmp/Ramsha.app" 2>/dev/null \
     || ! codesign -d -r- "$tmp/Ramsha.app" 2>&1 | grep -qi "H\"$cert_sha1\""; then
    echo "Ramsha.app isn't signed by Ramsha's certificate, so it wasn't installed." >&2; exit 1
  fi

  echo "Installing to $app..."
  pkill -x Ramsha 2>/dev/null || true
  mkdir -p "$dest"
  rm -rf "$app"
  ditto "$tmp/Ramsha.app" "$app"
  xattr -dr com.apple.quarantine "$app" 2>/dev/null || true

  "$app/Contents/Resources/setup.sh"
  open "$app"

  echo ""
  echo "Ramsha is installed and waiting in your menu bar."
  echo "Set up your phone in the window that opened. Updates arrive automatically."
  echo "To uninstall: curl -fsSL https://hasanalqaisi.github.io/ramsha/uninstall.sh | bash"
}

main "$@"
