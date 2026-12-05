# List available recipes
default:
    @just --list

# Build the Swift package
build:
    swift build

# Run unit tests for the core logic
test:
    swift test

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

# Remove build artifacts
clean:
    rm -rf .build build
