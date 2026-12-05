#!/usr/bin/env bash
# Builds build/CmdThat.app and signs it.
#
# macOS ties Accessibility and Screen Recording grants to the app's code signature, so every
# build must be signed with the same certificate or the permissions reset. By default this uses
# the first "Apple Development" identity in the keychain; override with SIGN_IDENTITY.
#
# Environment:
#   CONFIG          release (default) or debug
#   VERSION         X.Y.Z written to the bundle's version keys (default: Info.plist's own)
#   UNIVERSAL=1     build for arm64 and x86_64 in one binary (releases)
#   SIGN_IDENTITY   the codesigning identity's SHA-1 or name
#   SIGN_TIMESTAMP=1  a secure timestamp, which notarization needs
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/CmdThat.app"

args=(-c "$CONFIG" --product CmdThat)
[[ "${UNIVERSAL:-0}" == 1 ]] && args+=(--arch arm64 --arch x86_64)
swift build "${args[@]}"
BIN="$(swift build "${args[@]}" --show-bin-path)/CmdThat"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CmdThat"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
    [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION is not X.Y.Z: '$VERSION'" >&2; exit 1; }
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi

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
