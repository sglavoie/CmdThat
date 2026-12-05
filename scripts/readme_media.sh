#!/usr/bin/env sh

# Regenerate the README animation (docs/images/demo.webp) from Sources/ReadmeDemo, or with
# --check fail when the committed animation no longer matches what the generator draws.
# The generator runs a scripted session through CmdThatCore's state machines and writes every
# frame as an SVG still. Headless Chrome rasterizes them at 2x (so text uses the system font,
# as in the app) and img2webp packs them into a lossless animated WebP.
#
# Rasterizing differs between machines, so --check compares the stills, not the WebP: the
# SHA-256 of the stills and their durations is committed next to the image (demo.sha256), and
# the check needs only Swift.
#
# Needs Google Chrome (or CHROME=/path/to/chrome) and img2webp (brew install webp).

set -eu

cd "$(dirname "$0")/.."
image=docs/images/demo.webp
digest=docs/images/demo.sha256
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

swift build -q --product ReadmeDemo
"$(swift build --show-bin-path)/ReadmeDemo" "$work"
sum=$(cat "$work"/frame-*.svg "$work/durations.txt" | shasum -a 256 | cut -d' ' -f1)

if [ "${1:-}" = "--check" ]; then
	if [ ! -f "$image" ] || [ "$sum" != "$(cat "$digest" 2>/dev/null)" ]; then
		echo "$image is stale: run 'just readme-media' and commit the result." >&2
		exit 1
	fi
	echo "$image is current."
	exit 0
fi

chrome=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -x "$chrome" ] || { echo "Google Chrome not found: set CHROME=/path/to/chrome" >&2; exit 1; }
command -v img2webp >/dev/null || { echo "img2webp not found: brew install webp" >&2; exit 1; }

set --
i=0
while read -r ms; do
	frame=$(printf '%s/frame-%02d' "$work" "$i")
	"$chrome" --headless --disable-gpu --hide-scrollbars --default-background-color=00000000 \
		--force-device-scale-factor=2 --window-size=1024,700 \
		--screenshot="$frame.png" "file://$frame.svg" >/dev/null 2>&1
	[ -s "$frame.png" ] || { echo "Chrome did not render $frame.svg" >&2; exit 1; }
	set -- "$@" -d "$ms" "$frame.png"
	i=$((i + 1))
done < "$work/durations.txt"

mkdir -p "$(dirname "$image")"
img2webp -loop 0 -lossless -m 6 "$@" -o "$work/demo.webp" >/dev/null 2>&1
cp "$work/demo.webp" "$image"
echo "$sum" > "$digest"
echo "Wrote $image ($(wc -c < "$image" | tr -d ' ') bytes, $i frames)."
