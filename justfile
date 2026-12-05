# List available recipes
default:
    @just --list

# Build the Swift package
build:
    swift build

# Run unit tests for the core logic
test:
    swift test

# Build, unit tests, and the README animation's freshness (what CI runs)
check: build test readme-media-check

# Build and sign build/CmdThat.app
app:
    scripts/build-app.sh

# Build, sign, copy to ~/Applications (needed for Open at Login), launch
install: app
    -pkill -x CmdThat
    rm -rf ~/Applications/CmdThat.app
    mkdir -p ~/Applications
    ditto build/CmdThat.app ~/Applications/CmdThat.app
    open ~/Applications/CmdThat.app

# Build, sign, launch from build/
run: app
    -pkill -x CmdThat
    open build/CmdThat.app

# Print the window model the switcher sees (needs Accessibility)
dump: build
    "$(swift build --show-bin-path)/CmdThat" --dump

# Tag the next release from main and follow it (patch, minor, major, or vX.Y.Z; --yes, --no-watch, --force)
release version *flags:
    scripts/release.sh {{ version }} {{ flags }}

# Re-draw the README animation (docs/images/demo.webp) from Sources/ReadmeDemo
readme-media:
    scripts/readme_media.sh

# Fail when docs/images/demo.webp no longer matches what Sources/ReadmeDemo draws
readme-media-check:
    scripts/readme_media.sh --check

# Remove build artifacts
clean:
    rm -rf .build build
