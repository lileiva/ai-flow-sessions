import AppKit
import SessionCore

/// Checks GitHub for a newer release and installs it in place: download the zip, check it is
/// this same app with a valid signature, then a small script swaps the bundle once we quit
/// and opens the new one. Files fetched with URLSession get no quarantine, so Gatekeeper
/// lets the unnotarized update run.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    @Published private(set) var available: LatestRelease?
    @Published private(set) var installing = false

    private var timer: Timer?
    private var notifiedVersion: String?

    /// AI_FLOW_SESSIONS_VERSION overrides the bundle version, to try an update by hand.
    var currentVersion: String {
        ProcessInfo.processInfo.environment["AI_FLOW_SESSIONS_VERSION"]
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// A `swift run` binary has no bundle to replace, so it never checks.
    var isSupported: Bool { Notifier.isBundled }

    func start() {
        guard isSupported, timer == nil else { return }
        Task { await check(manual: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await Updater.shared.check(manual: false) }
        }
    }

    func check(manual: Bool) async {
        // AI_FLOW_SESSIONS_FEED points at another release (e.g. a pre-release) to test an update.
        let feed = ProcessInfo.processInfo.environment["AI_FLOW_SESSIONS_FEED"].flatMap(URL.init(string:))
        var req = URLRequest(url: feed ?? LatestRelease.apiURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("ai-flow-sessions-updater", forHTTPHeaderField: "User-Agent")
        var latest = (try? await URLSession.shared.data(for: req)).flatMap { LatestRelease.parse($0.0) }
        if latest == nil, feed == nil { latest = await latestFromWeb() }
        guard let latest else {
            if manual { alert("No pude revisar si hay actualizaciones", "Revisa tu conexión e inténtalo de nuevo.") }
            return
        }
        guard LatestRelease.isNewer(latest.version, than: currentVersion) else {
            available = nil
            if manual { alert("Estás al día", "Tienes la última versión (\(currentVersion)).") }
            return
        }
        available = latest
        if notifiedVersion != latest.version && !manual {
            notifiedVersion = latest.version
            Notifier.post(title: "AI Flow Sessions \(latest.version) disponible",
                          body: "Ábrela y pulsa Actualizar para instalarla.", sessionId: "")
        }
        if manual { confirmInstall() }
    }

    /// Fallback when the API refuses (rate limit): follow the web redirect to the newest tag.
    private func latestFromWeb() async -> LatestRelease? {
        var req = URLRequest(url: LatestRelease.webURL)
        req.httpMethod = "HEAD"
        req.setValue("ai-flow-sessions-updater", forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200, let url = response.url else { return nil }
        return LatestRelease.fromTagPage(url)
    }

    func confirmInstall() {
        guard let release = available, !installing else { return }
        let a = NSAlert()
        a.messageText = "Actualizar a AI Flow Sessions \(release.version)"
        a.informativeText = (release.notes.isEmpty ? "" : String(release.notes.prefix(600)) + "\n\n")
            + "La app se cerrará y volverá a abrir sola. Las terminales abiertas se podrán retomar."
        a.addButton(withTitle: "Actualizar")
        a.addButton(withTitle: "Más tarde")
        guard a.runModal() == .alertFirstButtonReturn, confirmInterruptingWork() else { return }
        Task { await install(release) }
    }

    /// Updating quits the app, which stops what runs in its terminals. Claude idle is resumed
    /// afterwards, so only real work in progress asks; "Esperar" is the default.
    private func confirmInterruptingWork() -> Bool {
        guard !TerminalHost.shared.allPersistent,
              let busy = TerminalHost.shared.workInProgress?(),
              let warning = CloseGuard.updateWarning(busy: busy) else { return true }
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "Hay trabajo en curso"
        a.informativeText = warning + "\n\nPuedes esperar a que termine y actualizar después desde el aviso o el menú."
        a.addButton(withTitle: "Esperar")
        a.addButton(withTitle: "Actualizar igual")
        return a.runModal() == .alertSecondButtonReturn
    }

    private func install(_ release: LatestRelease) async {
        installing = true
        defer { installing = false }
        let appPath = Bundle.main.bundlePath
        let parent = (appPath as NSString).deletingLastPathComponent
        guard FileManager.default.isWritableFile(atPath: parent) else {
            return alert("No puedo actualizar en esta carpeta",
                         "Descarga la versión nueva desde GitHub e instálala con install.sh.")
        }
        do {
            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("ai-flow-sessions-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (download, _) = try await URLSession.shared.download(from: release.zipURL)
            let zip = work.appendingPathComponent(LatestRelease.assetName)
            try FileManager.default.moveItem(at: download, to: zip)
            let newApp = try await Task.detached { try Self.unpackAndCheck(zip: zip, into: work) }.value
            try launchSwap(newApp: newApp, oldApp: appPath, work: work)
        } catch {
            return alert("No se pudo actualizar", error.localizedDescription)
        }
        AppDelegate.quitWithoutAsking = true
        NSApp.terminate(nil)
    }

    struct UpdateError: LocalizedError {
        let errorDescription: String?
        init(_ m: String) { errorDescription = m }
    }

    /// Unzips and refuses anything that is not this app with an intact signature.
    nonisolated private static func unpackAndCheck(zip: URL, into dir: URL) throws -> URL {
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) != nil else {
            throw UpdateError("No pude descomprimir la actualización.")
        }
        let app = dir.appendingPathComponent("AI Flow Sessions/AI Flow Sessions.app")
        guard let id = Bundle(url: app)?.bundleIdentifier, id == Bundle.main.bundleIdentifier else {
            throw UpdateError("La descarga no contiene esta app.")
        }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) != nil else {
            throw UpdateError("La firma de la actualización no es válida.")
        }
        return app
    }

    /// The swap must happen after we exit, so a detached script waits for our pid first.
    /// It also refreshes the hook if it was installed from a release (~/.claude-sessions).
    private func launchSwap(newApp: URL, oldApp: String, work: URL) throws {
        let hook = newApp.deletingLastPathComponent().appendingPathComponent("claude-sessions-hook.sh").path
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        installed="$HOME/.claude-sessions/claude-sessions-hook.sh"
        [ -f "$installed" ] && cp "$1" "$installed" && chmod +x "$installed"
        # Keep the old app until the new one is in place, so a failed move never leaves none.
        if mv "$2" "$4/old.app"; then
          mv "$3" "$2" || mv "$4/old.app" "$2"
        fi
        xattr -dr com.apple.quarantine "$2" 2>/dev/null
        open "$2"
        rm -rf "$4"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script, "swap", hook, oldApp, newApp.path, work.path]
        try p.run()
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
