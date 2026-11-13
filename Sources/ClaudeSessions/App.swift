import AppKit
import SwiftUI
import SessionCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A bare SwiftPM executable starts as a background process; make it a real Dock app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ClaudeSessionsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = SessionsModel()
    @StateObject private var host = TerminalHost()

    var body: some Scene {
        Window("Claude Sessions", id: "main") {
            MainView(model: model, host: host)
                .frame(minWidth: 720, minHeight: 420)
                .onChange(of: model.needsYouCount, initial: true) { _, n in
                    NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
                }
        }
        .defaultSize(width: 860, height: 520)
    }
}

struct MainView: View {
    @ObservedObject var model: SessionsModel
    @ObservedObject var host: TerminalHost
    @State private var selection: String?
    @State private var pinned = false

    private var items: [ListItem] { SessionList.items(sessions: model.sessions, hosted: host.refs) }
    private var selected: ListItem? { selection.flatMap(item(id:)) }

    private func item(id: String) -> ListItem? { items.first { $0.id == id } }

    /// Looking at a session counts as "read", like opening an email.
    private func markSelectedSeen() {
        guard NSApp.isActive, let s = selected?.session, s.status == .waiting, !s.seen else { return }
        model.markSeen(s.id)
    }

    /// ⌘J: the top session that needs you (the list is already ordered by urgency).
    private func selectNextNeedingYou() {
        if let next = items.first(where: { $0.session?.needsYou == true && $0.id != selection })
            ?? items.first(where: { $0.session?.needsYou == true }) {
            selection = next.id
        }
    }

    private func openHere(_ s: Session) {
        selection = "host:" + host.start(cwd: s.cwd, resumeSessionId: s.id).id
    }

    var body: some View {
        NavigationSplitView {
            List(items, selection: $selection) { item in
                Group {
                    if let s = item.session {
                        let t = item.hostedId.flatMap(host.terminal(id:))
                        SessionRow(session: s, now: model.now, isHosted: t != nil,
                                   onAnswer: t.map { t in { allow in t.answerPermission(allow: allow) } })
                    } else if let t = item.hostedId.flatMap(host.terminal(id:)) {
                        ShellRow()
                    }
                }
                .tag(item.id)
            }
            // Native double-click/right-click handling; a TapGesture(count: 2) on rows
            // makes List wait for a second click and swallows/delays selection.
            .contextMenu(forSelectionType: String.self) { ids in
                if let item = ids.first.flatMap(item(id:)), item.hostedId == nil, let s = item.session {
                    Button("Ir a la pestaña") { TerminalJumper.jump(to: s.tty) }
                    Button("Abrir aquí") { openHere(s) }
                }
            } primaryAction: { ids in
                if let item = ids.first.flatMap(item(id:)), item.hostedId == nil, let s = item.session {
                    TerminalJumper.jump(to: s.tty)
                }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300)
            .overlay {
                if items.isEmpty {
                    Text("No hay sesiones.\nCrea una con ＋ o abre `claude` en iTerm.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
        } detail: {
            if let item = selected {
                if let t = item.hostedId.flatMap(host.terminal(id:)) {
                    VStack(spacing: 0) {
                        HostedHeader(session: item.session, now: model.now) { allow in
                            t.answerPermission(allow: allow)
                        }
                        Divider()
                        TerminalContainer(terminal: t).id(t.id)
                    }
                } else if let s = item.session {
                    SessionDetail(session: s, now: model.now, history: model.history(for: s, limit: 10)) {
                        openHere(s)
                    }
                }
            } else {
                Text("Elige una sesión o crea una con ＋").foregroundStyle(.secondary)
            }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    selection = "host:" + host.newShell().id
                } label: { Image(systemName: "plus") }
                .help("Nueva terminal (⌘T): ve a tu carpeta y escribe claude")
                .keyboardShortcut("t", modifiers: .command)
            }
            ToolbarItem {
                Toggle(isOn: $pinned) { Image(systemName: pinned ? "pin.fill" : "pin") }
                    .help("Mantener la ventana encima de las demás")
            }
        }
        .onChange(of: pinned) { _, on in
            NSApp.windows.forEach { $0.level = on ? .floating : .normal }
        }
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            if selection == nil || !ids.contains(selection!) { selection = ids.first }
        }
        .onChange(of: selection) { _, _ in markSelectedSeen() }
        .onChange(of: model.sessions) { _, _ in markSelectedSeen() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            markSelectedSeen()
        }
        .background { shortcuts }
    }
}

extension MainView {
    /// Invisible buttons that only exist to own keyboard shortcuts.
    @ViewBuilder var shortcuts: some View {
        ZStack {
            Button("") { selectNextNeedingYou() }.keyboardShortcut("j", modifiers: .command)
            ForEach(1..<10) { n in
                Button("") { if items.indices.contains(n - 1) { selection = items[n - 1].id } }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

/// Hosts the long-lived terminal NSView; SwiftUI only re-parents it, never recreates it.
struct TerminalContainer: NSViewRepresentable {
    let terminal: HostedTerminal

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
        DispatchQueue.main.async { v.window?.makeFirstResponder(v) }
    }
}

struct HostedHeader: View {
    let session: Session?
    let now: Date
    let onAnswer: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let s = session {
                StatusDot(status: s.status)
                Text(s.projectName).font(.headline)
                Text("\(s.status.label) · \(s.minutes(at: now)) min").foregroundStyle(.secondary).monospacedDigit()
                Text(s.summary ?? "").foregroundStyle(.secondary).lineLimit(1)
                if s.status == .blocked {
                    Spacer()
                    PermissionButtons(onAnswer: onAnswer)
                }
            } else {
                Text("Terminal").font(.headline)
                Text("ve a tu carpeta y escribe `claude`").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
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
        .padding(.vertical, 4)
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
    let now: Date
    var isHosted = false
    var onAnswer: ((Bool) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(status: session.status).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(session.projectName)
                        .font(.system(.body, weight: session.needsYou ? .bold : .regular))
                        .lineLimit(1)
                    if !isHosted {
                        Image(systemName: "arrow.up.forward.square").font(.caption).foregroundStyle(.tertiary)
                            .help("Corre en iTerm/Terminal")
                    }
                    Spacer()
                    Text("\(session.minutes(at: now)) min")
                        .font(.caption.weight(.medium)).foregroundStyle(minutesColor).monospacedDigit()
                }
                Text(session.summary ?? session.status.placeholder)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if session.status == .blocked, let onAnswer {
                    PermissionButtons(onAnswer: onAnswer).padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 4)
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
    let now: Date
    let history: [Turn]
    let openHere: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                StatusDot(status: session.status)
                Text(session.projectName).font(.title2.weight(.semibold))
                Text("\(session.status.label) · \(session.minutes(at: now)) min")
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button {
                    TerminalJumper.jump(to: session.tty)
                } label: {
                    Label("Ir a la pestaña", systemImage: "arrow.up.forward.app")
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(session.tty.isEmpty)
                Button(action: openHere) {
                    Label("Abrir aquí", systemImage: "rectangle.portrait.and.arrow.forward")
                }
                .help("Retoma esta conversación dentro de la app (claude --resume). Ciérrala antes en iTerm.")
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
