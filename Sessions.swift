import AppKit
import SwiftUI

struct SessionHome: Hashable {
    let client: Client
    let directory: URL
    let label: String

    static func local(profiles: [Profile]) -> [Self] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return Client.allCases.flatMap { client in
            let standard = home.appendingPathComponent(client == .codex ? ".codex" : ".claude")
            var homes = [Self(client: client, directory: standard, label: "Default store")]
            if let path = ProcessInfo.processInfo.environment[client.configKey], path.hasPrefix("/") {
                homes.append(Self(client: client, directory: URL(fileURLWithPath: path), label: "Configured store"))
            }
            homes += profiles.filter { $0.client == client }.map {
                Self(client: client, directory: $0.directory, label: "Profile " + $0.id.uuidString.prefix(8))
            }
            return homes
        }
    }

    var stores: [String] { client == .codex ? ["sessions", "archived_sessions"] : ["projects"] }
}

struct LocalSession: Identifiable {
    let uuid: UUID
    let home: SessionHome
    let file: URL
    let workspace: URL
    let title: String?
    let updated: Date
    let ambiguous: Bool

    var id: URL { file }

    // Only the canonical workspace and exact provider session ID enter the command.
    func resumeScript(executable: URL) -> String {
        let arguments = home.client == .codex ? ["resume", uuid.uuidString.lowercased()] : ["--resume", uuid.uuidString.lowercased()]
        let command = ([executable.path] + arguments).map(Self.quote).joined(separator: " ")
        return """
        #!/bin/sh
        /bin/rm -f -- "$0"
        cd -- \(Self.quote(workspace.path)) || exit 1
        export \(home.client.configKey)=\(Self.quote(home.directory.path))
        exec \(command)

        """
    }

    private static func quote(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @MainActor func resume() throws {
        guard !ambiguous else { throw DesktopFailure("More than one transcript has this session ID in the same store.") }
        guard let current = SessionDiscovery.read(file, in: home, includeTitle: false),
              current.uuid == uuid, current.workspace == workspace else {
            throw DesktopFailure("This session changed on disk. Refresh Sessions and try again.")
        }
        var isDirectory: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: workspace.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw DesktopFailure("This session’s workspace is unavailable.")
        }
        let name = home.client.rawValue
        let userHome = fm.homeDirectoryForCurrentUser
        var binaries = [userHome.appendingPathComponent(".local/bin/\(name)"),
                        URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"),
                        URL(fileURLWithPath: "/usr/local/bin/\(name)")]
        if home.client == .codex,
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: home.client.bundleID) {
            binaries.append(app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
        }
        guard let executable = binaries.first(where: { fm.isExecutableFile(atPath: $0.path) }),
              let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw DesktopFailure("Install the \(home.client == .codex ? "Codex" : "Claude Code") CLI to continue in Terminal.")
        }
        let script = fm.temporaryDirectory.appendingPathComponent("Switchin-\(UUID().uuidString).command")
        let fd = open(script.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o700)
        guard fd >= 0 else { throw DesktopFailure("Couldn’t prepare the Terminal command.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: Data(resumeScript(executable: executable).utf8))
            try handle.close()
        } catch {
            try? fm.removeItem(at: script)
            throw error
        }
        NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                try? FileManager.default.removeItem(at: script)
                DispatchQueue.main.async { NSAlert(error: error).runModal() }
            }
        }
    }
}

enum SessionDiscovery {
    private static let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]

    struct Result {
        var sessions: [LocalSession] = []
        var unreadableStores = 0
    }

    private struct Key: Hashable {
        let client: Client
        let uuid: UUID
    }

    private static func canonical(_ url: URL) -> URL {
        guard let path = realpath(url.path, nil) else { return url.standardizedFileURL }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path))
    }

    static func scan(homes: [SessionHome], includeTitles: Bool) -> Result {
        var result = Result()
        var visited = Set<URL>()
        for home in homes {
            for name in home.stores {
                if Task.isCancelled { return Result() }
                let store = canonical(home.directory.appendingPathComponent(name))
                guard visited.insert(store).inserted else { continue }
                if let storeSessions = scanStore(store, home: home, includeTitles: includeTitles) {
                    result.sessions += storeSessions
                } else {
                    result.unreadableStores += 1
                }
            }
        }
        let copies = Dictionary(grouping: result.sessions) { Key(client: $0.home.client, uuid: $0.uuid) }
        result.sessions = result.sessions.map { session in
            let candidates = copies[Key(client: session.home.client, uuid: session.uuid)] ?? []
            let ambiguous = candidates.contains { other in
                other.file != session.file && session.home.stores.contains { name in
                    let otherStore = canonical(session.home.directory.appendingPathComponent(name)).path
                    return other.file.path.hasPrefix(otherStore + "/")
                }
            }
            return LocalSession(uuid: session.uuid, home: session.home, file: session.file,
                                workspace: session.workspace, title: session.title, updated: session.updated,
                                ambiguous: ambiguous)
        }.sorted { ($0.updated, $0.file.path) > ($1.updated, $1.file.path) }
        return result
    }

    private static func scanStore(_ store: URL, home: SessionHome, includeTitles: Bool) -> [LocalSession]? {
        let fm = FileManager.default
        do {
            guard try store.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { return nil }
        } catch let error as NSError {
            return error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) ? [] : nil
        }
        let titles = home.client == .codex && includeTitles ? codexTitles(home: home, store: store) : [:]
        var failed = false
        guard let files = fm.enumerator(at: store, includingPropertiesForKeys: Array(fileKeys),
                                        options: [.skipsHiddenFiles], errorHandler: { _, _ in failed = true; return true })
        else { return nil }
        var sessions: [LocalSession] = []
        for case let file as URL in files {
            if Task.isCancelled { break }
            let depth = files.level
            if home.client == .claude && depth >= 2 { files.skipDescendants() }
            guard home.client == .codex || depth == 2, file.pathExtension == "jsonl",
                  let session = read(file, in: home, includeTitle: includeTitles, codexTitles: titles) else { continue }
            sessions.append(session)
        }
        // Keep readable sessions even if a nested directory was inaccessible.
        return failed && sessions.isEmpty ? nil : sessions
    }

    private struct Header: Decodable {
        struct Metadata: Decodable {
            let id: UUID
            let cwd: String
        }
        let type: String?
        let payload: Metadata?
        let sessionId: UUID?
        let cwd: String?
        let isSidechain: Bool?
    }

    private struct ClaudePrompt: Decodable {
        struct Content: Decodable {
            struct Block: Decodable { let type: String; let text: String? }
            let content: String?

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                content = (try? values.decode(String.self, forKey: .content))
                    ?? (try? values.decode([Block].self, forKey: .content))?.first { $0.type == "text" }?.text
            }

            private enum CodingKeys: String, CodingKey { case content }
        }

        let message: Content
    }

    private struct CodexTitle: Decodable {
        let id: UUID
        let thread_name: String
    }

    private static func codexTitles(home: SessionHome, store: URL) -> [UUID:String] {
        var titles: [UUID:String] = [:]
        let indexes = [store.deletingLastPathComponent(), home.directory]
        for folder in indexes {
            guard let data = prefix(of: folder.appendingPathComponent("session_index.jsonl"), count: 2 * 1_024 * 1_024) else { continue }
            for line in data.split(separator: 10) {
                if let entry = try? JSONDecoder().decode(CodexTitle.self, from: Data(line)) {
                    titles[entry.id] = entry.thread_name
                }
            }
        }
        return titles
    }

    static func read(_ file: URL, in home: SessionHome, includeTitle: Bool,
                     codexTitles: [UUID:String] = [:]) -> LocalSession? {
        guard let info = try? file.resourceValues(forKeys: fileKeys),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let data = prefix(of: file, count: home.client == .codex ? 512 * 1_024 : 256 * 1_024) else { return nil }
        let name = file.deletingPathExtension().lastPathComponent
        guard let id = UUID(uuidString: String(name.suffix(36))) else { return nil }
        let lines = data.split(separator: 10)
        let decoder = JSONDecoder()
        let cwd: String
        var title: String?
        if home.client == .codex {
            guard name.hasPrefix("rollout-"), let line = lines.first,
                  let header = try? decoder.decode(Header.self, from: Data(line)),
                  header.type == "session_meta", let meta = header.payload, meta.id == id else { return nil }
            cwd = meta.cwd
            title = codexTitles[id]
        } else {
            guard name.count == 36 else { return nil }
            var workspace: String?
            for line in lines.prefix(80) {
                guard let header = try? decoder.decode(Header.self, from: Data(line)),
                      header.sessionId == id, header.isSidechain != true,
                      let path = header.cwd, path.hasPrefix("/") else { continue }
                if workspace == nil { workspace = path }
                if !includeTitle || header.type == "user" {
                    if includeTitle { title = (try? decoder.decode(ClaudePrompt.self, from: Data(line)))?.message.content }
                    break
                }
            }
            guard let workspace else { return nil }
            cwd = workspace
        }
        guard cwd.hasPrefix("/"), !cwd.contains("\0") else { return nil }
        let label = title?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return LocalSession(uuid: id, home: home, file: canonical(file),
                            workspace: canonical(URL(fileURLWithPath: cwd)),
                            title: label.flatMap { $0.isEmpty ? nil : String($0.prefix(140)) },
                            updated: info.contentModificationDate ?? .distantPast, ambiguous: false)
    }

    private static func prefix(of file: URL, count: Int) -> Data? {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        return try? handle.read(upToCount: count)
    }
}

struct SessionsView: View {
    let profiles: [Profile]
    @AppStorage("discoverSessions") private var discover = true
    @AppStorage("showSessionTitles") private var showTitles = true
    @State private var result: SessionDiscovery.Result?
    @State private var refreshID = UUID()
    @State private var error: String?

    private struct Scan: Equatable {
        let profiles: [UUID]
        let titles: Bool
        let enabled: Bool
        let refresh: UUID
    }

    private var projects: [(key: URL, value: [LocalSession])] {
        let groups = Dictionary(grouping: result?.sessions ?? [], by: \.workspace)
        return groups.sorted { lhs, rhs in
            let left = lhs.value.first?.updated ?? .distantPast
            let right = rhs.value.first?.updated ?? .distantPast
            return left == right ? lhs.key.path < rhs.key.path : left > right
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !discover {
                Text("Local session discovery is off. You can turn it on in Settings.")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Projects").font(.headline)
                    Spacer()
                    Button { refreshID = UUID() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Refresh sessions")
                        .help("Refresh sessions")
                }
                if let result {
                    if result.sessions.isEmpty {
                        Text("No local Codex or Claude Code sessions found.").foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                ForEach(projects, id: \.key) { project in
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(project.key.lastPathComponent.isEmpty ? "/" : project.key.lastPathComponent)
                                            .font(.headline)
                                        Text(project.key.path).font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle).help(project.key.path)
                                        ForEach(project.value) { session in row(session) }
                                    }
                                }
                            }.padding(.trailing, 6)
                        }.frame(height: 350)
                    }
                    if result.unreadableStores > 0 {
                        Text("Some local session folders could not be read.").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView("Finding local sessions…").controlSize(.small)
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task(id: Scan(profiles: profiles.map(\.id), titles: showTitles, enabled: discover, refresh: refreshID)) {
            result = nil
            error = nil
            guard discover else { return }
            let homes = SessionHome.local(profiles: profiles)
            let titles = showTitles
            repeat {
                let scan = Task.detached(priority: .utility) { SessionDiscovery.scan(homes: homes, includeTitles: titles) }
                let reading = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard !Task.isCancelled else { return }
                result = reading
                try? await Task.sleep(for: .seconds(30))
            } while !Task.isCancelled
        }
    }

    private func row(_ session: LocalSession) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text((showTitles ? session.title : nil) ?? "Session " + session.uuid.uuidString.prefix(8))
                    .font(.callout.weight(.medium)).lineLimit(2)
                Text("\(session.home.client == .codex ? "Codex" : "Claude Code") · \(session.home.label) · \(session.updated.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Continue") {
                do { try session.resume(); error = nil }
                catch { self.error = error.localizedDescription }
            }
            .disabled(session.ambiguous)
            .help(session.ambiguous ? "More than one transcript has this ID in the same store" : "Continue this session in Terminal")
        }
        .padding(8)
        .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }
}
