#!/bin/bash
# Package a built Design Ruler.app into the branded DMG.
# Usage: scripts/create-dmg.sh <path/to/Design Ruler.app> <output.dmg>
# Shared by build-release.yml (Developer ID build) and ci.yml (ad-hoc test build).
set -euo pipefail

APP="$1"
DMG="$2"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
MNT="$WORK/mount"
trap 'hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$WORK"' EXIT

cdhash() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
# Recorded before create-dmg runs, so nothing it does to the input app changes what's expected
EXPECTED_CDHASH=$(cdhash "$APP")
test -n "$EXPECTED_CDHASH" || { echo "$APP isn't code signed" >&2; exit 1; }

# Stage only the .app (an export dir also holds plists and Packaging.log)
mkdir -p "$WORK/staging"
ditto "$APP" "$WORK/staging/Design Ruler.app"

# 1200x864 art for a 600x432 window: tag it 144 DPI so Finder draws it at 600x432pt.
# The window size includes the title bar (32pt on macOS 27, varies by version), so the content
# area is ~600x400 with the icons centered in it; the bottom of the art is bleed.
cp "$REPO_ROOT/scripts/assets/dmg-background.png" "$WORK/background.png"
sips -s dpiWidth 144 -s dpiHeight 144 "$WORK/background.png" >/dev/null

VOLICON=$(find "$WORK/staging/Design Ruler.app/Contents/Resources" -name "*.icns" | head -1)
if [ -z "$VOLICON" ]; then
  echo "No .icns in app bundle (missing AppIcon?)" >&2
  exit 1
fi

rm -f "$DMG"
# create-dmg exits 2 for cosmetic warnings; check for the output file instead
create-dmg \
  --volname "Design Ruler" \
  --volicon "$VOLICON" \
  --background "$WORK/background.png" \
  --window-pos 200 120 \
  --window-size 600 432 \
  --icon-size 128 \
  --icon "Design Ruler.app" 150 200 \
  --app-drop-link 450 200 \
  --hide-extension "Design Ruler.app" \
  --no-internet-enable \
  "$DMG" \
  "$WORK/staging/" || true
test -f "$DMG"

# The app in the DMG must be the one that came in, still validly signed: the release notarizes and
# ships whatever this produced. No --strict: it rejects the Finder info --hide-extension adds
mkdir "$MNT"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$MNT" "$DMG" >/dev/null
codesign --verify --deep "$MNT/Design Ruler.app"
if [ "$(cdhash "$MNT/Design Ruler.app")" != "$EXPECTED_CDHASH" ]; then
  echo "The app in $DMG isn't the one that was packaged" >&2
  exit 1
fi
hdiutil detach -quiet "$MNT"
echo "Created $DMG"
