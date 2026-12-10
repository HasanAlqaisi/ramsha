#!/usr/bin/env bash
# Builds a Ramsha release: a universal, signed Ramsha.zip plus a new entry in the update feed.
#
#   scripts/release.sh [--notes "What changed"] [--local] [--publish]
#
#   (default)  Writes dist/Ramsha.zip and adds the release to docs/appcast.xml (the feed users' Ramsha checks).
#   --local    For testing updates on this Mac: dist/appcast.xml and dist/v<version>/Ramsha.zip, served from
#              http://localhost:8765. See RELEASING.md for how to point Ramsha at it.
#   --publish  Also tags v<version>, creates the GitHub release with Ramsha.zip, and pushes the feed.
#
# Bump VERSION first. --publish increments BUILD and commits it with the feed.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="HasanAlqaisi/ramsha"
NOTES=""
LOCAL=0
PUBLISH=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --notes) NOTES="$2"; shift ;;
    --local) LOCAL=1 ;;
    --publish) PUBLISH=1 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

cd "$ROOT_DIR"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="${RAMSHA_BUILD:-$(tr -d '[:space:]' < BUILD)}"
DIST="$ROOT_DIR/dist"

if [[ $PUBLISH == 1 ]]; then
  [[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes before publishing." >&2; exit 1; }
  git rev-parse "v$VERSION" >/dev/null 2>&1 && { echo "v$VERSION already exists. Bump VERSION." >&2; exit 1; }
fi

# Sparkle's command line tools (sign_update), matching the Sparkle version Ramsha is built with.
SPARKLE_VERSION="$(python3 -c 'import json; d=json.load(open("Package.resolved")); print(next(p["state"]["version"] for p in d["pins"] if p["identity"]=="sparkle"))')"
TOOLS="$ROOT_DIR/.build/sparkle-tools/$SPARKLE_VERSION"
if [[ ! -x "$TOOLS/bin/sign_update" ]]; then
  echo "Downloading Sparkle $SPARKLE_VERSION tools..."
  mkdir -p "$TOOLS"
  curl -fsSL "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" | tar -xJ -C "$TOOLS"
fi

echo "1/3 Building Ramsha $VERSION ($BUILD) for Apple Silicon and Intel..."
rm -rf "$DIST/build"
RAMSHA_BUILD="$BUILD" "$ROOT_DIR/scripts/build-app.sh" --universal --out "$DIST/build"
codesign -d -r- "$DIST/build/Ramsha.app" 2>&1 | grep -q 'certificate root' \
  || { echo "This build is ad-hoc signed. Releases must be signed with the Ramsha certificate (see RELEASING.md)." >&2; exit 1; }

echo "2/3 Packaging..."
if [[ $LOCAL == 1 ]]; then
  ZIP="$DIST/v$VERSION/Ramsha.zip"
  URL="http://localhost:8765/v$VERSION/Ramsha.zip"
  FEED="$DIST/appcast.xml"
  [[ -f "$FEED" ]] || cp docs/appcast.xml "$FEED"
else
  ZIP="$DIST/Ramsha.zip"
  URL="https://github.com/$REPO/releases/download/v$VERSION/Ramsha.zip"
  FEED="docs/appcast.xml"
fi
mkdir -p "$(dirname "$ZIP")"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$DIST/build/Ramsha.app" "$ZIP"
# Signs with the private key in your keychain (made once with generate_keys --account ramsha).
SIGNATURE="$("$TOOLS/bin/sign_update" --account ramsha "$ZIP")"

echo "3/3 Adding $VERSION to $FEED..."
python3 - "$FEED" "$VERSION" "$BUILD" "$URL" "$SIGNATURE" "$NOTES" <<'EOF'
import sys, html, email.utils
feed, version, build, url, signature, notes = sys.argv[1:]
text = open(feed).read()
lines = [l.strip("-• ").strip() for l in notes.splitlines() if l.strip()]
description = "<ul>" + "".join(f"<li>{html.escape(l)}</li>" for l in lines) + "</ul>" if lines else ""
item = f"""        <item>
            <title>Ramsha {version}</title>
            <pubDate>{email.utils.formatdate(localtime=True)}</pubDate>
            <sparkle:version>{build}</sparkle:version>
            <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
            <description><![CDATA[{description}]]></description>
            <enclosure url="{url}" type="application/octet-stream" {signature}/>
        </item>
"""
marker = "<!-- releases: newest first -->\n"
assert marker in text, "appcast.xml is missing its releases marker"
text = text.replace(marker, marker + item, 1)
open(feed, "w").write(text)
EOF

echo ""
echo "Built $ZIP"
if [[ $LOCAL == 1 ]]; then
  echo "Serve it:  (cd dist && python3 -m http.server 8765)"
  echo "Point Ramsha at it:  defaults write app.tryramsha.ramsha Ramsha.feedURL http://localhost:8765/appcast.xml"
  exit 0
fi

if [[ $PUBLISH == 1 ]]; then
  git tag "v$VERSION"
  git push origin "v$VERSION"
  gh release create "v$VERSION" "$ZIP" --repo "$REPO" --title "Ramsha $VERSION" --notes "${NOTES:-Ramsha $VERSION}"
  printf '%s\n' "$((BUILD + 1))" > BUILD
  git add BUILD docs/appcast.xml
  git commit -m "Release $VERSION"
  git push origin HEAD
  echo "Published v$VERSION. Users get it at their next daily check."
else
  echo "Not published. Check it, then reset docs/appcast.xml and run again with --publish."
fi
