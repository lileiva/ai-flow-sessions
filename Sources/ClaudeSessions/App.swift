import AppKit
import ServiceManagement
import SwiftUI
import SessionCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Captured from SwiftUI so a Dock click can bring the window back after it was closed.
    static var openMainWindow: (() -> Void)?
    /// Set by the updater: it already asked, and the app must close for the swap.
    static var quitWithoutAsking = false
    /// Set by the main view: closes the terminal selected in the sidebar; false if there is none.
    @MainActor static var closeSelectedTerminal: (() -> Bool)?
    /// The sessions window, recorded by the view inside it.
    @MainActor static weak var mainWindow: NSWindow?
    private var keyMonitor: Any?

    /// Runs before SwiftUI builds the window, so a broken saved layout is never restored.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let d = UserDefaults.standard
        if let frames = d.stringArray(forKey: SplitState.defaultsKey), SplitState.isBroken(frames) {
            d.removeObject(forKey: SplitState.defaultsKey)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A bare SwiftPM executable starts as a background process; make it a real Dock app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Notifier.setUp()
        MainActor.assumeIsolated { Updater.shared.start() }
        // ⌘W with the sidebar focused would reach the menu and close the window. A focused
        // terminal handles ⌘W itself; anywhere else in the main window it closes the selected one.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, event.charactersIgnoringModifiers == "w" else { return event }
            let window = event.window
            let handled = MainActor.assumeIsolated {
                guard let window, window === Self.mainWindow,
                      !(window.firstResponder is DropTerminalView) else { return false }
                return Self.closeSelectedTerminal?() == true
            }
            return handled ? nil : event
        }
    }

    /// Closing the window keeps the app (and the terminals inside it) running, like Mail or Slack.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Self.openMainWindow?() }
        return true
    }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.quitWithoutAsking {
            TerminalHost.shared.saveNow()
            TerminalHost.shared.isTerminating = true
            return .terminateNow
        }
        let host = TerminalHost.shared
        let busy = host.allPersistent ? 0 : host.busyCount
        let alert = NSAlert()
        alert.messageText = "¿Seguro que quieres cerrar AI Flow Sessions?"
        alert.informativeText = host.allPersistent && !host.terminals.isEmpty
            ? "Las terminales seguirán corriendo en segundo plano y volverán al abrir la app."
            : busy == 0
            ? "Dejarás de ver el estado de tus sesiones."
            : (busy == 1 ? "Hay 1 terminal trabajando dentro de la app y se cerrará."
                         : "Hay \(busy) terminales trabajando dentro de la app y se cerrarán.")
              + " Al volver a abrir la app podrás retomar las sesiones de Claude."
        alert.addButton(withTitle: "Cerrar")
        alert.addButton(withTitle: "Cancelar")
        // Keep "Cancelar" safe: Esc cancels, Enter closes.
        alert.buttons[1].keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        TerminalHost.shared.saveNow()
        TerminalHost.shared.isTerminating = true
        return .terminateNow
    }
}

@main
struct ClaudeSessionsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = SessionsModel()
    @ObservedObject private var host = TerminalHost.shared

    var body: some Scene {
        Window("AI Flow Sessions", id: "main") {
            MainView(model: model, host: host)
                .frame(minWidth: 720, minHeight: 420)
                .onChange(of: model.needsYouCount, initial: true) { _, n in
                    NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
                }
        }
        .defaultSize(width: 980, height: 600)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Buscar actualizaciones…") { Task { await Updater.shared.check(manual: true) } }
                    .disabled(!Updater.shared.isSupported)
            }
        }

        Settings { SettingsView() }
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            ThemeSettings().tabItem { Label("Terminal", systemImage: "paintpalette") }
        }
    }
}

struct GeneralSettings: View {
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error: String?
    @AppStorage(SessionsModel.notifyOnFinishKey) private var notifyOnFinish = true
    @AppStorage(TmuxHost.defaultsKey) private var useTmux = true

    var body: some View {
        Form {
            Toggle("Abrir AI Flow Sessions al iniciar sesión", isOn: $openAtLogin)
                .disabled(!Notifier.isBundled)
                .onChange(of: openAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            if !Notifier.isBundled {
                Text("Disponible al instalar la app con `make install`.").font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Toggle("Mantener las terminales vivas al cerrar o actualizar la app", isOn: $useTmux)
                .disabled(TmuxHost.path == nil)
            Text(TmuxHost.path == nil
                 ? "Necesita tmux: instálalo con `brew install tmux` y vuelve a abrir la app."
                 : "Usa tmux por debajo. Aplica a las terminales nuevas; Claude sigue trabajando aunque cierres la app.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Avisar cuando una sesión termine", isOn: $notifyOnFinish)
            Text("Si estás en otra app y Claude trabajó más de \(Int(FinishNotice.minimumWork)) s. Los avisos de permiso siguen activos.")
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Versión", value: Updater.shared.currentVersion)
        }
        .padding(20)
        .frame(width: 420)
    }
}

struct MainView: View {
    @ObservedObject var model: SessionsModel
    @ObservedObject var host: TerminalHost
    @ObservedObject private var updater = Updater.shared
    /// ⌘-click several rows to see their terminals side by side.
    @State private var selection: Set<String> = []
    @State private var pinned = false
    @State private var showSearch = false
    @Environment(\.openWindow) private var openWindow

    /// Every row in the order shown, section by section (⌘1–9 count down this list).
    private var items: [ListItem] { groups.flatMap(\.items) }

    /// Sections by the folder holding each project, rows alphabetical by the name shown;
    /// terminals without a Claude session get their own section at the end.
    private var groups: [SidebarGroup] {
        let all = SessionList.items(sessions: SessionOrdering.byName(model.sessions) { model.info(for: $0).title },
                                    hosted: host.refs, registry: model.registry)
        let home = NSHomeDirectory()
        let byKey = Dictionary(grouping: all.filter { $0.session != nil }) {
            SessionGroups.key(cwd: $0.session!.cwd, home: home)
        }
        var result = SessionGroups.sortedKeys(byKey.keys).map { SidebarGroup(id: $0, title: $0, items: byKey[$0]!) }
        let shells = all.filter { $0.session == nil }
        if !shells.isEmpty { result.append(SidebarGroup(id: SidebarGroup.shellsId, title: "Terminales", items: shells)) }
        return result
    }

    @AppStorage("collapsedGroups") private var collapsedRaw = ""

    private func isExpanded(_ id: String) -> Binding<Bool> {
        Binding {
            !collapsedRaw.split(separator: "\n").contains(Substring(id))
        } set: { open in
            var set = Set(collapsedRaw.split(separator: "\n").map(String.init))
            if open { set.remove(id) } else { set.insert(id) }
            collapsedRaw = set.sorted().joined(separator: "\n")
        }
    }
    /// Selected rows in list order.
    private var selectedItems: [ListItem] { items.filter { selection.contains($0.id) } }
    /// The single selected row, when only one is selected.
    private var selected: ListItem? { selection.count == 1 ? selectedItems.first : nil }

    private func select(_ id: String) { selection = [id] }

    private func item(id: String) -> ListItem? { items.first { $0.id == id } }

    private var restoreBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(host.pendingRestore.count == 1
                 ? "Tenías 1 sesión abierta en la app"
                 : "Tenías \(host.pendingRestore.count) sesiones abiertas en la app")
                .font(.callout.weight(.semibold))
            HStack {
                Button("Retomar") { if let t = host.restoreAll() { select("host:" + t.id) } }
                    .buttonStyle(.borderedProminent)
                Button("Descartar") { host.discardRestore() }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .padding(8)
    }

    private func updateBanner(_ release: LatestRelease) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hay una versión nueva (\(release.version))").font(.callout.weight(.semibold))
            Button(updater.installing ? "Actualizando…" : "Actualizar") { updater.confirmInstall() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(updater.installing)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .padding(8)
    }

    /// Looking at a session counts as "read", like opening an email.
    private func markSelectedSeen() {
        guard NSApp.isActive else { return }
        for s in selectedItems.compactMap(\.session) where s.status == .waiting && !s.seen {
            model.markSeen(s.id)
        }
    }

    /// ⌘J: the next session that needs you, top to bottom.
    private func selectNextNeedingYou() {
        if let next = items.first(where: { $0.session?.needsYou == true && !selection.contains($0.id) })
            ?? items.first(where: { $0.session?.needsYou == true }) {
            select(next.id)
        }
    }

    private func openHere(_ s: Session) {
        select("host:" + host.start(cwd: s.cwd, command: model.registry.openCommand(sessionId: s.id)).id)
    }

    var body: some View {
        // Bounded columns: the sidebar can no longer be dragged over the whole window.
        let split = NavigationSplitView { sidebar } detail: {
            detail.navigationSplitViewColumnWidth(min: SplitState.minDetailWidth, ideal: 680)
        }
            .toolbar { toolbarContent }
            .background { shortcuts }
            .background(WindowReader { AppDelegate.mainWindow = $0 })
        return withLifecycle(withEvents(split))
    }

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(groups) { group in
                Section(isExpanded: isExpanded(group.id)) {
                    ForEach(group.items) { item in row(for: item).tag(item.id) }
                } header: {
                    Text(group.title)
                }
            }
        }
        // Native double-click/right-click handling; a TapGesture(count: 2) on rows
        // makes List wait for a second click and swallows/delays selection.
        .contextMenu(forSelectionType: String.self) { ids in
            if let item = externalItem(ids), let s = item.session {
                if let tty = item.tabTty { Button("Ir a la pestaña") { TerminalJumper.jump(to: tty) } }
                Button("Abrir aquí") { openHere(s) }
            }
            if ids.count == 1, let s = ids.first.flatMap(item(id:))?.session {
                Button("Renombrar…") { rename(s) }
            }
            if ids.count == 1, let item = ids.first.flatMap(item(id:)), item.jobId != nil {
                Button("Detener sesión") { stopBackground(item) }
            }
        } primaryAction: { ids in
            guard let item = externalItem(ids), let s = item.session else { return }
            if let tty = item.tabTty { TerminalJumper.jump(to: tty) } else { openHere(s) }
        }
        .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                if let release = updater.available { updateBanner(release) }
                if !host.pendingRestore.isEmpty { restoreBanner }
            }
        }
        .overlay {
            if items.isEmpty {
                Text("No hay sesiones.\nCrea una con ＋ o abre `claude` en iTerm.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func row(for item: ListItem) -> some View {
        let t = item.hostedId.flatMap(host.terminal(id:))
        if let s = item.session {
            SessionRow(session: s, info: model.info(for: s), now: model.now, isHosted: t != nil,
                       isBackground: item.jobId != nil, git: model.git[s.cwd],
                       onAnswer: item.isParked ? nil : t.map { t in { allow in t.answerPermission(allow: allow) } })
        } else if t != nil {
            ShellRow()
        }
    }

    private func externalItem(_ ids: Set<String>) -> ListItem? {
        ids.first.flatMap(item(id:)).flatMap { $0.hostedId == nil ? $0 : nil }
    }

    @ViewBuilder private var detail: some View {
        if selection.count > 1 {
            MultiPane(items: Array(selectedItems.prefix(4)), host: host, now: model.now,
                      info: model.info(for:), rename: rename) { s in openHere(s) }
        } else if let item = selected, let t = item.hostedId.flatMap(host.terminal(id:)) {
            VStack(spacing: 0) {
                HostedHeader(session: item.session, info: item.session.map(model.info(for:)), now: model.now,
                             onAnswer: item.isParked ? nil : { allow in t.answerPermission(allow: allow) },
                             onCompact: item.isParked ? nil : { t.runCommand("/compact") },
                             onRename: item.session.map { s in { rename(s) } })
                Divider()
                TerminalContainer(terminal: t).id(t.id)
            }
        } else if let item = selected, let s = item.session {
            SessionDetail(session: s, tabTty: item.tabTty, isBackground: item.jobId != nil, info: model.info(for: s), now: model.now,
                          history: model.history(for: s, limit: 10), rename: { rename(s) },
                          stop: item.jobId == nil ? nil : { stopBackground(item) }) { openHere(s) }
        } else {
            Text("Elige una sesión o crea una con ＋").foregroundStyle(.secondary)
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem {
            Button {
                select("host:" + host.newShell(in: selectedItems.first?.session?.cwd).id)
            } label: { Image(systemName: "plus") }
            .help("Nueva terminal (⌘T), en la carpeta de la sesión seleccionada")
            .keyboardShortcut("t", modifiers: .command)
        }
        ToolbarItem {
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                .help("Buscar en todas las conversaciones (⌘F)")
                .keyboardShortcut("f", modifiers: .command)
        }
        ToolbarItem {
            Toggle(isOn: $pinned) { Image(systemName: pinned ? "pin.fill" : "pin") }
                .help("Mantener la ventana encima de las demás")
        }
    }

    private func withEvents(_ content: some View) -> some View {
        content
            .onChange(of: pinned) { _, on in
                NSApp.windows.forEach { $0.level = on ? .floating : .normal }
            }
            .onChange(of: items.map(\.id), initial: true) { _, ids in
                selection = selection.filter(ids.contains)
                if selection.isEmpty, let first = ids.first { select(first) }
            }
            .onChange(of: selection) { _, _ in markSelectedSeen() }
            .onChange(of: model.sessions) { _, _ in markSelectedSeen() }
            .onChange(of: items) { _, _ in host.saveNow() }
            // `claude agents` started in a terminal doesn't change the list; check every 10 s.
            .onChange(of: model.now) { _, now in
                if Int(now.timeIntervalSince1970) % 10 == 0 { host.saveNow() }
            }
    }

    private func withLifecycle(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .selectSession)) { note in
                guard let id = note.object as? String,
                      let item = items.first(where: { $0.session?.id == id }) else { return }
                select(item.id)
            }
            .onReceive(NotificationCenter.default.publisher(for: .closeTerminal)) { note in
                guard let id = note.object as? String else { return }
                closeTerminal(id: id)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                markSelectedSeen()
            }
            .onAppear {
                AppDelegate.openMainWindow = { openWindow(id: "main") }
                AppDelegate.closeSelectedTerminal = { [self] in
                    if let item = selected, item.hostedId == nil, item.jobId != nil {
                        stopBackground(item)
                        return true
                    }
                    guard let hostedId = selected?.hostedId else { return false }
                    closeTerminal(id: hostedId)
                    return true
                }
                host.workInProgress = { [model, host] in
                    SessionList.items(sessions: model.sessions, hosted: host.refs, registry: model.registry).compactMap { item in
                        guard let t = item.hostedId.flatMap(host.terminal(id:)),
                              let reason = CloseGuard.warning(status: item.jobId == nil ? item.session?.status : nil,
                                                              runningCommands: t.runningCommands) else { return nil }
                        return (item.session.map { model.info(for: $0).title } ?? t.projectName, reason)
                    }
                }
                // Reads the model each time: a captured `items` would be frozen at this moment.
                host.snapshotRestorable = { [model, host] in
                    Self.restorableNow(items: SessionList.items(sessions: model.sessions, hosted: host.refs, registry: model.registry), host: host)
                }
            }
            .sheet(isPresented: $showSearch) {
                SearchView { r in
                    select("host:" + host.start(cwd: r.cwd, command: model.registry.openCommand(sessionId: r.id)).id)
                }
            }
    }
}

extension MainView {
    /// ⌘W: closes right away unless Claude (or another command) is in the middle of something.
    func closeTerminal(id: String) {
        guard let t = host.terminal(id: id) else { return }
        let rowId = "host:" + id
        // A background session keeps running in Claude's daemon when its terminal closes.
        let status = item(id: rowId).flatMap { $0.jobId == nil ? $0.session?.status : nil }
        if let warning = CloseGuard.warning(status: status, runningCommands: t.runningCommands) {
            let alert = NSAlert()
            alert.messageText = "¿Cerrar la terminal de \(item(id: rowId)?.session.map { model.info(for: $0).title } ?? t.projectName)?"
            alert.informativeText = warning + " Si la cierras se detendrá."
            alert.addButton(withTitle: "Cerrar")
            alert.addButton(withTitle: "Cancelar")
            alert.buttons[1].keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        // Keep the user near where they were: next row, or the previous one at the end.
        let ids = items.map(\.id)
        if let i = ids.firstIndex(of: rowId) {
            let rest = ids.filter { $0 != rowId }
            selection.remove(rowId)
            if selection.isEmpty, !rest.isEmpty { select(rest[min(i, rest.count - 1)]) }
        }
        if let closed = item(id: rowId), closed.jobId == nil, let s = closed.session { model.forget(s.id) }
        host.close(t)
    }

    /// Ends a background session (a fork). Asks first only when it would interrupt something.
    func stopBackground(_ item: ListItem) {
        guard let job = item.jobId, let s = item.session else { return }
        let title = model.info(for: s).title
        if s.status != .waiting {
            let alert = NSAlert()
            alert.messageText = "¿Detener \(title)?"
            alert.informativeText = "Claude está en medio de una tarea y se detendrá. La conversación se conserva."
            alert.addButton(withTitle: "Detener")
            alert.addButton(withTitle: "Cancelar")
            alert.buttons[1].keyEquivalent = "\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task {
            if await BackgroundAgent.stop(job) { model.forget(s.id); return }
            let alert = NSAlert()
            alert.messageText = "No pude detener \(title)"
            alert.informativeText = "Prueba en una terminal: claude stop \(job)"
            alert.runModal()
        }
    }

    /// Sessions plus terminals showing Claude's agent view, which has no session of its own.
    static func restorableNow(items: [ListItem], host: TerminalHost) -> [Restorable] {
        var commands: [String: String] = [:], cwds: [String: String] = [:]
        for item in items where item.session == nil {
            guard let id = item.hostedId, let t = host.terminal(id: id) else { continue }
            cwds[id] = t.cwd
            commands[id] = t.agentViewCommand
        }
        return SessionList.restorable(items, commands: commands, cwds: cwds, tmuxBacked: host.tmuxBacked)
    }

    /// Asks for a new name; an empty one goes back to Claude's /rename title or the folder.
    func rename(_ s: Session) {
        let info = model.info(for: s)
        let alert = NSAlert()
        alert.messageText = "Renombrar sesión"
        alert.informativeText = "Déjalo vacío para volver a \(info.path)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = info.hasCustomTitle ? info.title : ""
        field.placeholderString = info.path
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.rename(s.id, to: field.stringValue)
    }

    /// Invisible buttons that only exist to own keyboard shortcuts.
    @ViewBuilder var shortcuts: some View {
        ZStack {
            Button("") { selectNextNeedingYou() }.keyboardShortcut("j", modifiers: .command)
            ForEach(1..<10) { n in
                Button("") { if items.indices.contains(n - 1) { select(items[n - 1].id) } }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

/// Up to 4 selected sessions side by side: 2 in columns, 3–4 in a 2×2 grid.
struct MultiPane: View {
    let items: [ListItem]
    let host: TerminalHost
    let now: Date
    let info: (Session) -> SessionInfo
    let rename: (Session) -> Void
    let openHere: (Session) -> Void

    var body: some View {
        let rows = items.count <= 2 ? [items] : [Array(items.prefix(2)), Array(items.dropFirst(2))]
        VSplitView {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HSplitView {
                    ForEach(row) { item in pane(item).frame(minWidth: 240, minHeight: 160) }
                }
            }
        }
    }

    @ViewBuilder private func pane(_ item: ListItem) -> some View {
        if let t = item.hostedId.flatMap(host.terminal(id:)) {
            VStack(spacing: 0) {
                HostedHeader(session: item.session, info: item.session.map(info), now: now,
                             onAnswer: item.isParked ? nil : { allow in t.answerPermission(allow: allow) },
                             onCompact: item.isParked ? nil : { t.runCommand("/compact") },
                             onRename: item.session.map { s in { rename(s) } })
                Divider()
                TerminalContainer(terminal: t, autoFocus: false).id(t.id)
            }
        } else if let s = item.session {
            // iTerm/Terminal sessions can't be embedded; offer to bring them in.
            VStack(spacing: 10) {
                HostedHeader(session: s, info: info(s), now: now, onRename: { rename(s) })
                Spacer()
                Text(item.jobId == nil ? "Corre en iTerm/Terminal" : "Corre en segundo plano").foregroundStyle(.secondary)
                HStack {
                    if let tty = item.tabTty { Button("Ir a la pestaña") { TerminalJumper.jump(to: tty) } }
                    Button("Abrir aquí") { openHere(s) }
                }
                Spacer()
            }
        }
    }
}

/// Hosts the long-lived terminal NSView; SwiftUI only re-parents it, never recreates it.
struct TerminalContainer: NSViewRepresentable {
    let terminal: HostedTerminal
    /// In split view, keep keyboard focus where the user clicked instead of the last pane drawn.
    var autoFocus = true

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if terminal.view.superview !== container { attach(to: container) }
    }

    private func attach(to container: NSView) {
        let v = terminal.view
        v.removeFromSuperview()
        v.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            v.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            v.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            v.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        if autoFocus { DispatchQueue.main.async { v.window?.makeFirstResponder(v) } }
    }
}

struct HostedHeader: View {
    let session: Session?
    var info: SessionInfo? = nil
    let now: Date
    /// nil for sessions outside the app: we can't type into their terminal.
    var onAnswer: ((Bool) -> Void)? = nil
    var onCompact: (() -> Void)? = nil
    var onRename: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let s = session {
                StatusDot(status: s.status)
                Text(info?.title ?? s.projectName).font(.headline).lineLimit(1)
                    .help(info?.path ?? s.cwd)
                Text("\(s.status.label) · \(s.minutes(at: now)) min").foregroundStyle(.secondary).monospacedDigit()
                    .fixedSize()
                if let info { SessionMeta(info: info).fixedSize() }
                Text(s.summary ?? "").foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
                Spacer(minLength: 8)
                if s.status == .blocked, let onAnswer { PermissionButtons(onAnswer: onAnswer) }
                if let onCompact {
                    Button(action: onCompact) { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                        .help("Compactar la conversación (/compact). Libera contexto; disponible cuando Claude espera.")
                        .disabled(s.status != .waiting)
                }
                if let onRename {
                    Button(action: onRename) { Image(systemName: "pencil") }.help("Renombrar sesión")
                }
            } else {
                Text("Terminal").font(.headline)
                Text("ve a tu carpeta y escribe `claude`").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// "Opus 5.5 · high  ◔ 34%": model, effort and how full the context is.
struct SessionMeta: View {
    let info: SessionInfo

    var body: some View {
        HStack(spacing: 6) {
            if let model = info.model {
                Text(info.effort.map { "\(model) · \($0)" } ?? model)
            }
            if let p = info.contextPercent { ContextGauge(percent: p) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

struct ContextGauge: View {
    let percent: Int

    var body: some View {
        HStack(spacing: 3) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 2)
                Circle().trim(from: 0, to: CGFloat(percent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 10, height: 10)
            Text("\(percent)%").monospacedDigit().foregroundStyle(tint)
        }
        .help("Contexto usado: \(percent)%. Con ⤡ en el encabezado puedes compactar.")
    }

    private var tint: Color { contextTint(percent) }
}

/// Color of the context gauge as the window fills up.
func contextTint(_ percent: Int) -> Color {
    percent < 60 ? .secondary : percent < 80 ? .orange : .red
}

/// Every sidebar row has the same height, so the list doesn't shift as rows change.
enum RowLayout {
    static let height: CGFloat = 58
}

struct ShellRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "terminal").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Terminal").font(.system(.body, weight: .semibold))
                Text("escribe claude para empezar").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(height: RowLayout.height)
    }
}

struct PermissionButtons: View {
    let onAnswer: (Bool) -> Void
    var body: some View {
        HStack(spacing: 6) {
            Button("Permitir") { onAnswer(true) }.tint(.green)
            Button("Rechazar") { onAnswer(false) }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

struct SessionRow: View {
    let session: Session
    let info: SessionInfo
    let now: Date
    var isHosted = false
    var isBackground = false
    var git: GitStatus? = nil
    var onAnswer: ((Bool) -> Void)?

    /// Always three lines (name, summary, details) at a fixed height; a permission
    /// request swaps the details line for its buttons instead of adding a fourth.
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(status: session.status).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(info.title)
                        .font(.system(.body, weight: session.needsYou ? .bold : .regular))
                        .lineLimit(1)
                        .help(session.cwd)
                    if !isHosted {
                        Image(systemName: isBackground ? "arrow.triangle.branch" : "arrow.up.forward.square")
                            .font(.caption).foregroundStyle(.tertiary)
                            .help(isBackground ? "Corre en segundo plano (/fork)" : "Corre en iTerm/Terminal")
                    }
                    Spacer()
                    Text("\(session.minutes(at: now)) min")
                        .font(.caption.weight(.medium)).foregroundStyle(minutesColor).monospacedDigit()
                }
                Text(session.summary ?? session.status.placeholder)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(session.summary ?? "")
                if session.status == .blocked, let onAnswer {
                    PermissionButtons(onAnswer: onAnswer)
                } else {
                    details
                }
            }
        }
        .frame(height: RowLayout.height)
    }

    private var details: some View {
        HStack(spacing: 8) {
            SessionMeta(info: info).fixedSize()
            if let git {
                Label(git.label, systemImage: "arrow.triangle.branch").lineLimit(1)
            }
            if info.hasCustomTitle {
                Label(info.path, systemImage: "folder").lineLimit(1)
            }
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .labelStyle(CompactLabel())
    }

    /// Grey while fresh, orange after 5 min, red after 20 — only when it's waiting on you.
    private var minutesColor: Color {
        guard session.needsYou else { return .secondary }
        let m = session.minutes(at: now)
        return m < 5 ? .secondary : m < 20 ? .orange : .red
    }
}

struct SessionDetail: View {
    let session: Session
    /// nil when no iTerm/Terminal tab shows it, e.g. a fork.
    let tabTty: String?
    let isBackground: Bool
    let info: SessionInfo
    let now: Date
    let history: [Turn]
    let rename: () -> Void
    /// Only for background sessions; the others end in their own tab.
    let stop: (() -> Void)?
    let openHere: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                StatusDot(status: session.status)
                Text(info.title).font(.title2.weight(.semibold))
                Text("\(session.status.label) · \(session.minutes(at: now)) min")
                    .foregroundStyle(.secondary).monospacedDigit()
                SessionMeta(info: info)
                Spacer()
                Button(action: rename) { Image(systemName: "pencil") }.help("Renombrar sesión")
                if let stop {
                    Button(action: stop) { Label("Detener", systemImage: "stop.circle") }
                        .help("Termina esta sesión en segundo plano (⌘W). La conversación se conserva.")
                }
                if let tabTty {
                    Button {
                        TerminalJumper.jump(to: tabTty)
                    } label: {
                        Label("Ir a la pestaña", systemImage: "arrow.up.forward.app")
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                }
                Button(action: openHere) {
                    Label("Abrir aquí", systemImage: "rectangle.portrait.and.arrow.forward")
                }
                .help(isBackground
                      ? "Muestra esta sesión en segundo plano dentro de la app (claude attach)."
                      : "Retoma esta conversación dentro de la app (claude --resume). Ciérrala antes en iTerm.")
            }

            Text(session.summary ?? session.status.placeholder)
                .font(.title3)
                .textSelection(.enabled)

            Text(session.cwd).font(.caption).foregroundStyle(.tertiary).textSelection(.enabled)

            Divider()
            Text("Últimos mensajes").font(.headline)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(history.enumerated()), id: \.offset) { i, turn in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(turn.role == .user ? "Tú" : "Claude")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(turn.role == .user ? Color.accentColor : .secondary)
                                Text(turn.text).font(.callout).textSelection(.enabled)
                            }
                            .id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear { proxy.scrollTo(history.count - 1, anchor: .bottom) }
                .onChange(of: session.id) { _, _ in proxy.scrollTo(history.count - 1, anchor: .bottom) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct StatusDot: View {
    let status: SessionStatus
    var body: some View {
        Circle()
            .fill(status == .blocked ? Color.red : status == .waiting ? .yellow : .green)
            .frame(width: 9, height: 9)
    }
}

extension SessionStatus {
    var label: String {
        switch self {
        case .blocked: "bloqueada"
        case .waiting: "esperando"
        case .working: "trabajando"
        }
    }

    var placeholder: String { self == .working ? "Trabajando…" : "Generando resumen…" }
}

/// Icon and text closer together than the default Label, for dense caption lines.
struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// One collapsible sidebar section.
struct SidebarGroup: Identifiable {
    /// Can't collide with a folder label, which never starts with a control character.
    static let shellsId = "\u{1}terminals"
    let id: String
    let title: String
    let items: [ListItem]
}

/// Reports the NSWindow a SwiftUI view ends up in.
struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView { Reader(onWindow: onWindow) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Reader: NSView {
        let onWindow: (NSWindow?) -> Void
        init(onWindow: @escaping (NSWindow?) -> Void) { self.onWindow = onWindow; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
        override func viewDidMoveToWindow() { onWindow(window) }
    }
}
