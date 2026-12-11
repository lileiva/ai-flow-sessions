import Foundation
import Testing
@testable import SessionCore

@Suite struct UpdateTests {
    let json = """
    {"tag_name":"v0.9","body":"Notas","assets":[
      {"name":"otro.txt","browser_download_url":"https://x/otro.txt"},
      {"name":"AI-Flow-Sessions.zip","browser_download_url":"https://x/AI-Flow-Sessions.zip"}]}
    """

    @Test func parsesLatestReleaseFromGitHub() throws {
        let r = try #require(LatestRelease.parse(Data(json.utf8)))
        #expect(r.version == "0.9")
        #expect(r.zipURL.absoluteString == "https://x/AI-Flow-Sessions.zip")
        #expect(r.notes == "Notas")
    }

    @Test func releaseWithoutTheZipIsIgnored() {
        let noZip = #"{"tag_name":"v1.0","assets":[]}"#
        #expect(LatestRelease.parse(Data(noZip.utf8)) == nil)
        #expect(LatestRelease.parse(Data("not json".utf8)) == nil)
    }

    @Test func comparesVersionsNumerically() {
        #expect(LatestRelease.isNewer("0.10", than: "0.9"))
        #expect(LatestRelease.isNewer("1.0", than: "0.99"))
        #expect(LatestRelease.isNewer("0.8.1", than: "0.8"))
        #expect(!LatestRelease.isNewer("0.8", than: "0.8"))
        #expect(!LatestRelease.isNewer("0.7", than: "0.8"))
        #expect(!LatestRelease.isNewer("basura", than: "0.8"))
    }
}

@Suite struct LatestReleaseFallbackTests {
    @Test func readsTheVersionFromTheLatestReleaseRedirect() {
        let r = LatestRelease.fromTagPage(URL(string: "https://github.com/lileiva/ai-flow-sessions/releases/tag/v0.16")!)
        #expect(r?.version == "0.16")
        #expect(r?.zipURL.absoluteString
                == "https://github.com/lileiva/ai-flow-sessions/releases/download/v0.16/AI-Flow-Sessions.zip")
        #expect(r?.notes == "")
    }

    @Test func notARedirectToATagIsNothing() {
        #expect(LatestRelease.fromTagPage(URL(string: "https://github.com/lileiva/ai-flow-sessions/releases")!) == nil)
        #expect(LatestRelease.fromTagPage(URL(string: "https://github.com/login")!) == nil)
    }
}
