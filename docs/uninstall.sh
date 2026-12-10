#!/bin/bash
# Removes Ramsha and everything it added:
#   curl -fsSL https://hasanalqaisi.github.io/ramsha/uninstall.sh | bash
#
# Quits Ramsha, removes the app, its Share menu item, Finder Quick Actions and Open at Login item,
# and deletes its settings, saved devices and this Mac's Ramsha certificate. Files you received stay in Downloads.

main() {
  set -uo pipefail
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

  echo "Quitting Ramsha..."
  pkill -x Ramsha 2>/dev/null || true
  sleep 1

  # Wherever it was installed.
  local apps=()
  for candidate in "$HOME/Applications/Ramsha.app" "/Applications/Ramsha.app"; do
    [[ -d "$candidate" ]] && apps+=("$candidate")
  done
  for app in "${apps[@]+"${apps[@]}"}"; do
    echo "Removing $app..."
    pluginkit -r "$app/Contents/PlugIns/RamshaShare.appex" 2>/dev/null || true
    "$lsregister" -u "$app" 2>/dev/null || true
    rm -rf "$app" 2>/dev/null || echo "  Couldn't remove $app. Drag it to the Trash yourself."
  done

  echo "Removing the Finder Quick Actions..."
  rm -rf "$HOME/Library/Services/Send to Network.workflow" "$HOME/Library/Services/Send to My Phone.workflow"
  /System/Library/CoreServices/pbs -update 2>/dev/null || true

  echo "Removing settings and saved devices..."
  defaults delete app.tryramsha.ramsha 2>/dev/null || true
  rm -f "$HOME/Library/Preferences/app.tryramsha.ramsha.plist"
  rm -rf "$HOME/Library/Application Support/Ramsha" \
         "$HOME/Library/Caches/app.tryramsha.ramsha" \
         "$HOME/Library/HTTPStorages/app.tryramsha.ramsha" \
         "$HOME/Library/Saved Application State/app.tryramsha.ramsha.savedState"

  # On macOS 13/14, importing the local TLS identity leaves a "Ramsha" identity in the login keychain.
  # Match exact label "Ramsha" and delete by hash so other certs (e.g. "Ramsha Code Signing") aren't touched.
  local login_kc="$HOME/Library/Keychains/login.keychain-db"
  local hashes
  hashes="$(security find-certificate -a -c "Ramsha" -Z "$login_kc" 2>/dev/null | awk '
    /^SHA-1 hash:/ { sha = $3 }
    /"labl"<blob>="Ramsha"$/ { if (sha != "") print sha; sha = "" }
  ' || true)"
  for sha in $hashes; do
    security delete-identity -Z "$sha" "$login_kc" 2>/dev/null \
      || security delete-certificate -Z "$sha" "$login_kc" 2>/dev/null || true
  done

  echo ""
  echo "Ramsha is uninstalled. Files you received are still in Downloads."
  echo "If Ramsha still shows in System Settings > General > Login Items, remove it there."
}

main "$@"
