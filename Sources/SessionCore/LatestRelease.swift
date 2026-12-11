import Foundation

/// The newest published version of the app, as GitHub's "latest release" API describes it.
public struct LatestRelease: Equatable, Sendable {
    public static let apiURL = URL(string: "https://api.github.com/repos/lileiva/ai-flow-sessions/releases/latest")!
    public static let assetName = "AI-Flow-Sessions.zip"

    public let version: String
    public let zipURL: URL
    public let notes: String

    /// Reads GitHub's release JSON. Nil when it is not a release or lacks the app zip.
    public static func parse(_ data: Data) -> LatestRelease? {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Release: Decodable { let tag_name: String; let body: String?; let assets: [Asset] }
        guard let r = try? JSONDecoder().decode(Release.self, from: data),
              let zip = r.assets.first(where: { $0.name == assetName }) else { return nil }
        let version = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        return LatestRelease(version: version, zipURL: zip.browser_download_url, notes: r.body ?? "")
    }

    /// The web page that redirects to the newest release's tag page. Unlike the API it has no
    /// 60-requests-an-hour limit per IP, which an office network can run out of.
    public static let webURL = URL(string: "https://github.com/lileiva/ai-flow-sessions/releases/latest")!

    /// Builds the release from where `webURL` redirects (".../releases/tag/v0.16"); no notes.
    public static func fromTagPage(_ url: URL) -> LatestRelease? {
        let parts = url.pathComponents
        guard parts.count >= 2, parts[parts.count - 2] == "tag" else { return nil }
        let tag = parts[parts.count - 1]
        let base = url.deletingLastPathComponent().deletingLastPathComponent()
        let zip = base.appendingPathComponent("download").appendingPathComponent(tag).appendingPathComponent(assetName)
        return LatestRelease(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, zipURL: zip, notes: "")
    }

    /// Compares dotted versions part by part as numbers ("0.10" is newer than "0.9");
    /// missing parts count as 0. A version that is not numeric is never newer.
    public static func isNewer(_ remote: String, than local: String) -> Bool {
        func parts(_ v: String) -> [Int]? {
            let p = v.split(separator: ".").map { Int($0) }
            return p.isEmpty || p.contains(nil) ? nil : p.compactMap { $0 }
        }
        guard let r = parts(remote), let l = parts(local) else { return false }
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0, b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }
}
