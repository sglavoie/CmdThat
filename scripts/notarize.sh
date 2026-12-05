#!/usr/bin/env bash
# Builds a Developer ID-signed, notarized, stapled build/CmdThat.app and build/CmdThat.zip.
#
# One-time setup (stores credentials in the keychain):
#   xcrun notarytool store-credentials cmdthat-notary --apple-id YOU --team-id TEAMID
# Then:
#   NOTARY_PROFILE=cmdthat-notary scripts/notarize.sh
set -euo pipefail
cd "$(dirname "$0")/.."

: "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || { echo "no Developer ID Application identity found" >&2; exit 1; }

SIGN_IDENTITY="$IDENTITY" SIGN_TIMESTAMP=1 scripts/build-app.sh
ditto -c -k --keepParent build/CmdThat.app build/CmdThat.zip
xcrun notarytool submit build/CmdThat.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple build/CmdThat.app
ditto -c -k --keepParent build/CmdThat.app build/CmdThat.zip
echo "Notarized build/CmdThat.app and build/CmdThat.zip"
