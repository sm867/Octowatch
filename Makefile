
APP_NAME := Octowatch
APP_BUNDLE := $(APP_NAME).app

# Command Line Tools alone ship no SwiftUIMacros plugin for the macOS 27 SDK; use 26.5 instead.
ifeq ($(shell xcode-select -p),/Library/Developer/CommandLineTools)
ifneq ($(wildcard /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk),)
export SDKROOT := /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
endif
endif

.PHONY: build release bundle run open install clean

## Development build
build:
	swift build

## Release build
release:
	$(MAKE) clean && $(MAKE) bundle

## Build .app bundle (release)
bundle:
	bash Scripts/bundle.sh

## Build bundle and launch the app
run: bundle
	open $(APP_BUNDLE)

## Open an existing bundle (no rebuild)
open:
	open $(APP_BUNDLE)

## Build release bundle and replace the copy in /Applications
install: bundle
	-osascript -e 'tell application "$(APP_NAME)" to quit' 2>/dev/null; sleep 1
	rm -rf /Applications/$(APP_BUNDLE)
	mv $(APP_BUNDLE) /Applications/$(APP_BUNDLE)
	open /Applications/$(APP_BUNDLE)

## Remove build artifacts and app bundle
clean:
	swift package clean
	rm -rf $(APP_BUNDLE)
