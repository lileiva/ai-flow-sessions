F := /Library/Developer/CommandLineTools/Library/Developer/Frameworks

test:
	swift build --product SessionCoreTests
	DYLD_FRAMEWORK_PATH=$(F) .build/debug/SessionCoreTests

run:
	swift build --product ClaudeSessions && .build/debug/ClaudeSessions

.PHONY: test run
