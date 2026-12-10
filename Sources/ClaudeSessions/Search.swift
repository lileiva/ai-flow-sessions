import SwiftUI
import SessionCore

struct SearchResult: Identifiable {
    let id: String          // session id = transcript file name
    let cwd: String
    let date: Date
    let snippet: String?

    var projectName: String { PathLabel.short(cwd, home: NSHomeDirectory()) }
}

enum ConversationSearch {
    static let projectsDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects").path

    /// grep does the heavy lifting (transcripts can total GBs); we only parse the hits.
    static func search(_ query: String, limit: Int = 40) -> [SearchResult] {
        guard query.count >= 2,
              let out = run("/usr/bin/grep", ["-rlisF", "--include=*.jsonl", "--", query, projectsDir]) else { return [] }
        let fm = FileManager.default
        let files = out.split(separator: "\n").map(String.init)
            .compactMap { path -> (String, Date)? in
                guard let d = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date else { return nil }
                return (path, d)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)

        return files.compactMap { path, date in
            guard let cwd = headCwd(path) else { return nil }
            let snippet = Transcript.snippet(in: Transcript.lastTurns(path: path, limit: 10_000),
                                             matching: query, radius: 60)
            return SearchResult(id: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                                cwd: cwd, date: date, snippet: snippet)
        }
    }

    private static func headCwd(_ path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let head = String(decoding: h.readData(ofLength: 64_000), as: UTF8.self)
        return Transcript.cwd(fromJSONL: head)
    }
}

struct SearchView: View {
    let onOpen: (SearchResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var searching = false
    @State private var searched = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar en todas tus conversaciones con Claude", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .onSubmit(runSearch)
                if searching { ProgressView().controlSize(.small) }
            }
            Divider()
            if results.isEmpty {
                Text(searched && !searching ? "Sin resultados." : "Escribe y presiona Enter.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results) { r in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(r.projectName).font(.headline)
                                Text(r.date, style: .relative).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(r.snippet ?? "(coincidencia en mensajes más antiguos)")
                                .font(.callout).foregroundStyle(.secondary).lineLimit(3)
                        }
                        Spacer()
                        Button("Abrir aquí") { onOpen(r); dismiss() }
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 640, height: 460)
        .onExitCommand { dismiss() }
    }

    private func runSearch() {
        let q = query.trimmingCharacters(in: .whitespaces)
        searching = true
        Task.detached {
            let r = ConversationSearch.search(q)
            await MainActor.run { results = r; searching = false; searched = true }
        }
    }
}
