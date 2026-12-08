.PHONY: build test install uninstall clean

# Run the unit tests for the pure logic.
test:
	bash scripts/test.sh

# Build for this Mac only (fast).
build:
	ARCHS="$(shell uname -m)" bash scripts/build.sh dev

# Build and install into ~/Applications.
install: build
	-pkill -x ClearDesk
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(HOME)/Applications/ClearDesk.app"
	cp -R build/ClearDesk.app "$(HOME)/Applications/ClearDesk.app"
	open "$(HOME)/Applications/ClearDesk.app"

uninstall:
	bash uninstall.sh

clean:
	rm -rf build
