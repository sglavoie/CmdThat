.PHONY: build test app install run dump clean

build:
	swift build

test:
	swift test

app:
	scripts/build-app.sh

# Installs to ~/Applications (needed for Open at Login) and restarts it.
install: app
	-pkill -x CmdThat
	rm -rf ~/Applications/CmdThat.app
	mkdir -p ~/Applications
	ditto build/CmdThat.app ~/Applications/CmdThat.app
	open ~/Applications/CmdThat.app

run: app
	-pkill -x CmdThat
	open build/CmdThat.app

# Prints the window model (needs Accessibility for whatever runs it).
dump: build
	"$$(swift build --show-bin-path)/CmdThat" --dump

clean:
	rm -rf .build build
