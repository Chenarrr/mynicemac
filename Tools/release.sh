#!/bin/bash
# Packages build/stage/Nex.app as a notarized, stapled DMG plus a SHA-256 file.
#
#   ./build.sh && Tools/release.sh 0.23.5
#
# Notarization needs a Developer ID build and a notarytool keychain profile:
#   xcrun notarytool store-credentials nex-notary --apple-id … --team-id … --password <app-specific>
# Override the profile name with NOTARY_PROFILE. Without a Developer ID signature
# the DMG is still produced, but unnotarized (and says so).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: Tools/release.sh <version>}"
APP="build/stage/Nex.app"
OUT="build/release"
DMG="$OUT/Nex-$VERSION.dmg"
PROFILE="${NOTARY_PROFILE:-nex-notary}"

[[ -d "$APP" ]] || { echo "✗ $APP missing — run ./build.sh first" >&2; exit 1; }
mkdir -p "$OUT"
rm -f "$DMG"

echo "▸ Building $DMG"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP" "$STAGING/Nex.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Nex" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

if codesign -dv "$APP" 2>&1 | grep -q 'Authority=Developer ID Application'; then
    IDENTITY="$(codesign -dv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application.*\)$/\1/p' | head -1)"
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
    echo "▸ Notarizing (profile: $PROFILE)"
    xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    spctl -a -t open --context context:primary-signature -vv "$DMG"
else
    echo "⚠ Not signed with Developer ID — DMG is NOT notarized; Gatekeeper will warn." >&2
fi

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "✓ $DMG"
cat "$DMG.sha256"
