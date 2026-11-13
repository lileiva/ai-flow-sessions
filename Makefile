F := /Library/Developer/CommandLineTools/Library/Developer/Frameworks
APP := build/Claude Sessions.app

test:
	swift build --product SessionCoreTests
	DYLD_FRAMEWORK_PATH=$(F) .build/debug/SessionCoreTests

run:
	swift build --product ClaudeSessions && .build/debug/ClaudeSessions

app:
	scripts/bundle.sh

install: app
	mkdir -p ~/Applications
	rm -rf ~/Applications/"Claude Sessions.app"
	cp -R "$(APP)" ~/Applications/
	@echo "Instalada en ~/Applications/Claude Sessions.app"

.PHONY: test run app install
