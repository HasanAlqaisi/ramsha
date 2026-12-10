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

  echo ""
  echo "Ramsha is uninstalled. Files you received are still in Downloads."
  echo "If Ramsha still shows in System Settings > General > Login Items, remove it there."
}

main "$@"
