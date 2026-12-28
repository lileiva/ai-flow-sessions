import Foundation
import Testing
@testable import SessionCore

@Suite struct TranscriptStatsTests {
    @Test func readsModelEffortAndContextFromLastReply() {
        let jsonl = """
        {"type":"assistant","effort":"low","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":1,"cache_read_input_tokens":10,"cache_creation_input_tokens":5,"output_tokens":9}}}
        {"type":"user","message":{"content":"hola"}}
        {"type":"assistant","effort":"high","message":{"model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_read_input_tokens":99532,"cache_creation_input_tokens":767,"output_tokens":348}}}
        """
        let s = Transcript.stats(fromJSONL: jsonl)
        #expect(s.model == "claude-opus-5-5")
        #expect(s.effort == "high")
        #expect(s.contextTokens == 100_301)
    }

    @Test func ignoresSubagentAndSyntheticReplies() {
        let jsonl = """
        {"type":"assistant","effort":"high","message":{"model":"claude-opus-5-5","usage":{"input_tokens":100}}}
        {"type":"assistant","isSidechain":true,"effort":"low","message":{"model":"claude-haiku-5-5","usage":{"input_tokens":5}}}
        {"type":"assistant","message":{"model":"<synthetic>","usage":{"input_tokens":0}}}
        """
        let s = Transcript.stats(fromJSONL: jsonl)
        #expect(s.model == "claude-opus-5-5")
        #expect(s.contextTokens == 100)
    }

    @Test func compactionResetsTheContext() {
        let jsonl = """
        {"type":"assistant","effort":"high","message":{"model":"claude-opus-5-5","usage":{"input_tokens":247000}}}
        {"type":"system","subtype":"compact_boundary","compactMetadata":{"preTokens":247654,"postTokens":35008}}
        """
        #expect(Transcript.stats(fromJSONL: jsonl).contextTokens == 35008)
    }

    @Test func picksUpTheLatestRenameFromClaude() {
        let jsonl = """
        {"type":"custom-title","customTitle":"Viejo","sessionId":"a"}
        {"type":"custom-title","customTitle":"Checkout v2","sessionId":"a"}
        """
        #expect(Transcript.stats(fromJSONL: jsonl).customTitle == "Checkout v2")
    }
}

@Suite struct ContextWindowTests {
    @Test func usesTheWindowConfiguredForTheModel() {
        let settings = ["claude-opus-5-5": 1_000_000]
        #expect(ContextWindow.size(model: "claude-opus-5-5", configured: settings, used: 10) == 1_000_000)
    }

    @Test func claude5AndLaterDefaultTo1M_evenWhenSettingsDontKnowTheModelYet() {
        let settings = ["claude-opus-5-5": 1_000_000]
        for model in ["claude-opus-5-6", "claude-haiku-5-5", "claude-fable-5", "claude-sonnet-6"] {
            #expect(ContextWindow.size(model: model, configured: settings, used: 198_155) == 1_000_000)
        }
        #expect(ContextWindow.size(model: "claude-opus-5-6", configured: ["claude-opus-5-6": 400_000], used: 10) == 400_000)
    }

    @Test func olderModelsDefaultTo200kUnlessThe1mVariantOrUsageSaysOtherwise() {
        for model in ["claude-haiku-4-5", "claude-sonnet-4-5-20250929", "claude-3-5-sonnet-20241022", "gpt-x"] {
            #expect(ContextWindow.size(model: model, configured: [:], used: 10) == 200_000)
        }
        #expect(ContextWindow.size(model: "claude-sonnet-4-5[1m]", configured: [:], used: 10) == 1_000_000)
        #expect(ContextWindow.size(model: "claude-sonnet-4-5", configured: [:], used: 300_000) == 1_000_000)
    }

    @Test func percentIsRoundedAndCapped() {
        #expect(ContextWindow.percent(used: 100_301, window: 1_000_000) == 10)
        #expect(ContextWindow.percent(used: 199_000, window: 200_000) == 100)
        #expect(ContextWindow.percent(used: 5_000_000, window: 1_000_000) == 100)
    }

    @Test func readsAutoCompactWindowsFromClaudeSettings() {
        let json = #"{"model":"opus","modelSettings":{"claude-opus-5-5":{"autoCompactWindow":1000000},"x":{}}}"#
        #expect(ContextWindow.configured(fromSettings: Data(json.utf8)) == ["claude-opus-5-5": 1_000_000])
    }
}

@Suite struct LabelTests {
    @Test func modelIdsBecomeShortNames() {
        #expect(ModelName.display("claude-opus-5-5") == "Opus 5.5")
        #expect(ModelName.display("claude-sonnet-4-5-20250929") == "Sonnet 4.5")
        #expect(ModelName.display("claude-fable-5[1m]") == "Fable 5")
        #expect(ModelName.display("gpt-x") == "gpt-x")
    }

    @Test func pathShowsTheParentFolderToo() {
        let home = "/Users/ana"
        #expect(PathLabel.short("/Users/ana/playground/claude-terminal", home: home) == "playground/claude-terminal")
        #expect(PathLabel.short("/Users/ana/web", home: home) == "~/web")
        #expect(PathLabel.short("/Users/ana", home: home) == "~")
        #expect(PathLabel.short("/tmp", home: home) == "/tmp")
        #expect(PathLabel.short("/", home: home) == "/")
    }
}

@Suite struct SessionNamesTests {
    @Test func renamesPersistAndBlankClears() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("names-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var names = SessionNames(url: url)
        names.set("  API pagos ", for: "s1")
        #expect(SessionNames(url: url).name(for: "s1") == "API pagos")
        names.set("   ", for: "s1")
        #expect(SessionNames(url: url).name(for: "s1") == nil)
    }
}
