#!/bin/bash
# Packs the already notarized apps in build/ into signed, notarized disk images:
#   build/TunerX-arm64.dmg, build/TunerX-x86_64.dmg
# The apps are not rebuilt. build_arch.sh runs this at the end of a notarized build.
#
#   SIGN_ID         Developer ID Application identity (name or SHA-1)
#   NOTARY_PROFILE  notarytool keychain profile
set -euo pipefail
: "${SIGN_ID:?set SIGN_ID to a Developer ID Application identity}"
: "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
cd "$(dirname "$0")"
OUT=build
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

make_dmg() {
    local name="TunerX-$1" app="$OUT/TunerX-$1.app" dmg="$OUT/TunerX-$1.dmg"
    xcrun stapler validate -q "$app" || { echo "ERROR: $app is not notarized; run build_arch.sh first"; return 1; }
    mkdir "$STAGE/$name" &&
    ditto "$app" "$STAGE/$name/$name.app" &&
    ln -s /Applications "$STAGE/$name/Applications" &&
    hdiutil create -quiet -volname "TunerX ($2)" -srcfolder "$STAGE/$name" -fs HFS+ -format UDZO -ov "$dmg" &&
    codesign --force --timestamp --sign "$SIGN_ID" "$dmg" &&
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait &&
    xcrun stapler staple "$dmg" &&   # fails if Apple rejected the submission
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
}

echo "==> Building and notarizing both DMGs"
make_dmg arm64 "Apple Silicon" & P1=$!
make_dmg x86_64 "Intel" & P2=$!
FAILED=0
wait "$P1" || { echo "ERROR: arm64 DMG failed"; FAILED=1; }
wait "$P2" || { echo "ERROR: x86_64 DMG failed"; FAILED=1; }
[ "$FAILED" = 0 ] || exit 1
echo "Done: $OUT/TunerX-arm64.dmg, $OUT/TunerX-x86_64.dmg"
