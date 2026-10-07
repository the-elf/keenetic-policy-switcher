#!/bin/bash
# Build the macOS app in Release and install it into /Applications,
# replacing any previous copy and restarting it.
#
# The app is a menu bar utility (LSUIElement): there is no Dock icon and no
# window, so "it worked" means the shield shows up in the menu bar.
set -euo pipefail

cd "$(dirname "$0")"

PROJECT="KeeneticPolicySwitcherMac.xcodeproj"
SCHEME="KeeneticPolicySwitcherMac"
DEST="/Applications"

echo "==> Building $SCHEME (Release)"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
  -destination 'platform=macOS' -configuration Release build

# Ask xcodebuild where it put the product rather than guessing a
# DerivedData path, which is hashed per checkout location.
settings=$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
  -destination 'platform=macOS' -configuration Release -showBuildSettings 2>/dev/null)
app_dir=$(awk -F' = ' '/ BUILT_PRODUCTS_DIR = /{print $2; exit}' <<<"$settings")
app_name=$(awk -F' = ' '/ FULL_PRODUCT_NAME = /{print $2; exit}' <<<"$settings")
app="$app_dir/$app_name"

[ -d "$app" ] || { echo "Build product not found at $app" >&2; exit 1; }

# Quit the running copy first: replacing a bundle under a live process
# leaves it running stale code, and the copy itself can fail.
if pgrep -x "$SCHEME" >/dev/null; then
  echo "==> Quitting the running copy"
  pkill -x "$SCHEME"
  for _ in $(seq 20); do
    pgrep -x "$SCHEME" >/dev/null || break
    sleep 0.25
  done
fi

echo "==> Installing to $DEST/$app_name"
rm -rf "${DEST:?}/$app_name"
cp -R "$app" "$DEST/"

echo "==> Launching"
open "$DEST/$app_name"

echo
echo "Installed: $DEST/$app_name"
codesign -dv "$DEST/$app_name" 2>&1 | grep -E 'Identifier=|TeamIdentifier=' || true
echo "Look for the shield icon in the menu bar (no Dock icon by design)."
