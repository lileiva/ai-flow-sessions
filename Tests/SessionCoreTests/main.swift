// Runs Swift Testing directly: SwiftPM under Command Line Tools (no Xcode) builds but never runs tests.
// Usage: make test
import Foundation
import Testing

exit(await Testing.__swiftPMEntryPoint())
