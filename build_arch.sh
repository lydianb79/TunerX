#!/bin/bash
# Builds two separate, clearly labelled TunerX apps:
#   build/TunerX-arm64.app   – Apple Silicon (M-series)
#   build/TunerX-x86_64.app  – Intel
# plus a .zip of each for distribution.
#
# Ad-hoc signed by default. For a release, set:
#   SIGN_ID         Developer ID Application identity (name or SHA-1)
#   NOTARY_PROFILE  notarytool keychain profile; notarizes and staples each app,
#                   then makes a notarized .dmg of each (build_dmg.sh)
set -euo pipefail
SIGN_ID="${SIGN_ID:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [ "$SIGN_ID" = "-" ]; then
    if [ -n "$NOTARY_PROFILE" ]; then echo "ERROR: NOTARY_PROFILE needs SIGN_ID"; exit 1; fi
    TIMESTAMP="--timestamp=none"
else
    TIMESTAMP="--timestamp"   # notarization requires a secure timestamp
fi
cd "$(dirname "$0")"
OUT=build
mkdir -p "$OUT"

for ARCH in arm64 x86_64; do
    case "$ARCH" in
        arm64)  LABEL="Apple Silicon" ;;
        x86_64) LABEL="Intel" ;;
    esac
    echo "==> Building TunerX for $ARCH ($LABEL)"
    SCRATCH=".build-$ARCH"
    swift build -c release --arch "$ARCH" --scratch-path "$SCRATCH"
    BIN="$(swift build -c release --arch "$ARCH" --scratch-path "$SCRATCH" --show-bin-path)/TunerX"

    APP="$OUT/TunerX-$ARCH.app"
    rm -rf "$APP" "$OUT/TunerX-$ARCH.zip"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cp "$BIN" "$APP/Contents/MacOS/TunerX"
    cp Resources/Info.plist "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName TunerX ($LABEL)" "$APP/Contents/Info.plist"
    if [ -f Resources/AppIcon.icns ]; then
        cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    fi
    codesign --force --options runtime "$TIMESTAMP" --entitlements Resources/TunerX.entitlements --sign "$SIGN_ID" "$APP"
    codesign --verify --strict "$APP"

    GOT="$(lipo -archs "$APP/Contents/MacOS/TunerX")"
    if [ "$GOT" != "$ARCH" ]; then echo "ERROR: $APP contains '$GOT', expected '$ARCH'"; exit 1; fi
    ditto -c -k --keepParent "$APP" "$OUT/TunerX-$ARCH.zip"
    echo "    $APP  [$GOT]"
done

notarize() {   # submit, staple, then re-zip with the ticket included
    local app="$OUT/TunerX-$1.app" zip="$OUT/TunerX-$1.zip"
    xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait &&
    xcrun stapler staple "$app" &&   # fails if Apple rejected the submission
    spctl --assess --type execute --verbose "$app" &&
    rm "$zip" &&
    ditto -c -k --keepParent "$app" "$zip"
}
if [ -n "$NOTARY_PROFILE" ]; then
    echo "==> Notarizing both apps"
    notarize arm64 & P1=$!
    notarize x86_64 & P2=$!
    FAILED=0
    wait "$P1" || { echo "ERROR: notarizing arm64 failed"; FAILED=1; }
    wait "$P2" || { echo "ERROR: notarizing x86_64 failed"; FAILED=1; }
    [ "$FAILED" = 0 ] || exit 1
    SIGN_ID="$SIGN_ID" NOTARY_PROFILE="$NOTARY_PROFILE" ./build_dmg.sh
fi

echo
echo "Done:"
for ARCH in arm64 x86_64; do
    printf '  %-28s %s\n' "build/TunerX-$ARCH.app" "$(file -b "$OUT/TunerX-$ARCH.app/Contents/MacOS/TunerX")"
done
