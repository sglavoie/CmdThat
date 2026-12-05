#!/usr/bin/env bash
# Builds the release CmdThat.app: universal, signed with a Developer ID, notarized and stapled,
# then zipped for the GitHub release and the Homebrew cask.
#
# Usage: package-release.sh VERSION OUT_ZIP
#
# Environment:
#   NOTARY_PROFILE   a notarytool keychain profile (required)
#   NOTARY_KEYCHAIN  the keychain holding that profile (default: the login keychain)
#   SIGN_IDENTITY    the Developer ID Application identity (default: the first one found)
#
# Locally, store a profile once with
#   xcrun notarytool store-credentials cmdthat-notary --apple-id YOU --team-id TEAMID
# and run: NOTARY_PROFILE=cmdthat-notary scripts/package-release.sh 0.1.0 build/CmdThat.zip
# The release workflow stores one from an App Store Connect API key in a throwaway keychain.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 2 ]]; then
    echo "usage: package-release.sh VERSION OUT_ZIP" >&2
    exit 2
fi
VERSION=$1 OUT=$2
: "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || { echo "no Developer ID Application identity found" >&2; exit 1; }
keychain=()
[[ -n "${NOTARY_KEYCHAIN:-}" ]] && keychain=(--keychain "$NOTARY_KEYCHAIN")

VERSION="$VERSION" UNIVERSAL=1 SIGN_IDENTITY="$IDENTITY" SIGN_TIMESTAMP=1 scripts/build-app.sh
APP=build/CmdThat.app
lipo -info "$APP/Contents/MacOS/CmdThat"

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
ditto -c -k --keepParent "$APP" "$OUT"
xcrun notarytool submit "$OUT" --keychain-profile "$NOTARY_PROFILE" "${keychain[@]}" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose "$APP"
# Zip again, so the download carries the stapled ticket and opens offline.
rm -f "$OUT"
ditto -c -k --keepParent "$APP" "$OUT"
echo "Notarized $APP and packaged $OUT"
