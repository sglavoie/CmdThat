#!/usr/bin/env sh

# Regenerate the README animation (docs/images/demo.svg) from Sources/ReadmeDemo, or with
# --check fail when the committed file no longer matches what the generator draws.
# The generator runs a scripted session through CmdThatCore's state machines and draws
# every frame in vector, so a change to the panels' logic shows up here.

set -eu

cd "$(dirname "$0")/.."
image=docs/images/demo.svg
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

swift build -q --product ReadmeDemo
"$(swift build --show-bin-path)/ReadmeDemo" "$work/demo.svg"

if [ "${1:-}" = "--check" ]; then
	if ! cmp -s "$work/demo.svg" "$image"; then
		echo "$image is stale: run 'just readme-media' and commit the result." >&2
		exit 1
	fi
	echo "$image is current."
else
	mkdir -p "$(dirname "$image")"
	cp "$work/demo.svg" "$image"
	echo "Wrote $image ($(wc -c < "$image" | tr -d ' ') bytes)."
fi
