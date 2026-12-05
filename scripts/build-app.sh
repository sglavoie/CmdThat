#!/usr/bin/env bash
# Builds build/CmdThat.app and signs it.
#
# macOS ties Accessibility and Screen Recording grants to the app's code signature, so every
# build must be signed with the same certificate or the permissions reset. By default this uses
# the first "Apple Development" identity in the keychain; override with SIGN_IDENTITY.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/CmdThat.app"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/CmdThat"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CmdThat"
cp Resources/Info.plist "$APP/Contents/Info.plist"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
if [[ -z "$IDENTITY" ]]; then
    echo "warning: no Apple Development identity found; signing ad hoc (permissions will reset on every build)" >&2
    IDENTITY="-"
fi

TIMESTAMP="--timestamp=none"
[[ "${SIGN_TIMESTAMP:-0}" == 1 ]] && TIMESTAMP="--timestamp"  # notarization needs a secure timestamp
codesign --force --options runtime $TIMESTAMP --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed with: $IDENTITY)"
