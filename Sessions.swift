import AppKit
import SwiftUI

struct SessionHome: Hashable {
    let client: Client
    let directory: URL
    let label: String

    static func standard(for client: Client) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(client == .codex ? ".codex" : ".claude")
    }

    static func local(profiles: [Profile]) -> [Self] {
        return Client.allCases.flatMap { client in
            var homes = [Self(client: client, directory: standard(for: client), label: "Default store")]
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

    var project: URL {
        guard home.client == .claude,
              let range = workspace.path.range(of: "/.claude/worktrees/", options: .backwards),
              range.upperBound < workspace.path.endIndex else { return workspace }
        return URL(fileURLWithPath: String(workspace.path[..<range.lowerBound]))
    }

    var codexDesktopLink: URL? {
        guard home.client == .codex,
              home.directory.standardizedFileURL.path == SessionHome.standard(for: .codex).path else { return nil }
        return URL(string: "codex://threads/\(uuid.uuidString.lowercased())")
    }

    // Only the canonical workspace and exact provider session ID enter the command.
    func resumeScript(executable: URL) -> String {
        let arguments = home.client == .codex ? ["resume", uuid.uuidString.lowercased()] : ["--resume", uuid.uuidString.lowercased()]
        let command = ([executable.path] + arguments).map(Self.quote).joined(separator: " ")
        let config = home.directory.standardizedFileURL.path == SessionHome.standard(for: home.client).path
            ? "unset \(home.client.configKey)" : "export \(home.client.configKey)=\(Self.quote(home.directory.path))"
        return """
        #!/bin/sh
        /bin/rm -f -- "$0"
        cd -- \(Self.quote(workspace.path)) || exit 1
        \(config)
        exec \(command)

        """
    }

    private static func quote(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @MainActor func resume(openClaudeSession: @MainActor (LocalSession) async throws -> Bool) async throws {
        guard !ambiguous else { throw DesktopFailure("More than one transcript has this session ID in the same store.") }
        guard let current = SessionDiscovery.read(file, in: home, includeTitle: false),
              current.uuid == uuid, current.workspace == workspace else {
            throw DesktopFailure("This session changed on disk. Refresh Sessions and try again.")
        }
        if let link = codexDesktopLink,
           let desktop = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.open([link], withApplicationAt: desktop, configuration: configuration) { _, error in
                if let error { DispatchQueue.main.async { NSAlert(error: error).runModal() } }
            }
            return
        }
        if home.client == .claude, try await openClaudeSession(self) {
            return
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

    static func scan(homes: [SessionHome], includeTitles: Bool, claudeAccounts: [DesktopAccount] = []) -> Result {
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
        let desktopTitles = includeTitles ? claudeAccounts.flatMap { account -> [(id: UUID, workspace: String, title: String)] in
            guard let scope = Usage.claude(at: account.folder).scope else { return [] }
            return ClaudeWorkspace.Index(desktop: account.folder, scope: scope).sessionTitles()
        } : []
        let titlesByID = Dictionary(grouping: desktopTitles, by: \.id)
        let copies = Dictionary(grouping: result.sessions) { Key(client: $0.home.client, uuid: $0.uuid) }
        result.sessions = result.sessions.map { session in
            let candidates = copies[Key(client: session.home.client, uuid: session.uuid)] ?? []
            let ambiguous = candidates.contains { other in
                other.file != session.file && session.home.stores.contains { name in
                    let otherStore = canonical(session.home.directory.appendingPathComponent(name)).path
                    return other.file.path.hasPrefix(otherStore + "/")
                }
            }
            let desktopTitle = session.home.client == .claude ? titlesByID[session.uuid]?.lazy
                .filter { canonical(URL(fileURLWithPath: $0.workspace)) == session.workspace }
                .compactMap { claudePreview($0.title) }.first : nil
            return LocalSession(uuid: session.uuid, home: session.home, file: session.file,
                                workspace: session.workspace, title: desktopTitle ?? session.title, updated: session.updated,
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
            let generated: Bool

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                id = try values.decode(UUID.self, forKey: .id)
                cwd = try values.decode(String.self, forKey: .cwd)
                let threadSource = try? values.decode(String.self, forKey: .threadSource)
                let source = try? values.decode(String.self, forKey: .source)
                let sourceFields = try? values.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
                generated = ["subagent", "guardian_review"].contains(threadSource ?? "")
                    || source == "subagent" || sourceFields?.contains(.subagent) == true
            }

            private enum CodingKeys: String, CodingKey {
                case id, cwd, source
                case threadSource = "thread_source"
            }
            private enum SourceKeys: String, CodingKey { case subagent }
        }
        let type: String?
        let payload: Metadata?
        let sessionId: UUID?
        let cwd: String?
        let isSidechain: Bool?
    }

    private struct ClaudeDerivation: Decodable {
        struct Origin: Decodable { let via: String? }
        let sessions: [Origin]
    }

    private struct ClaudeTitle: Decodable {
        let customTitle: String
    }

    private static func claudePreview(_ text: String?) -> String? {
        guard let text else { return nil }
        let clean = text.replacingOccurrences(of: "(?s)<system-reminder>.*?</system-reminder>", with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty, !clean.hasPrefix("<system-reminder>") else { return nil }
        return String(clean.prefix(140))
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
                  header.type == "session_meta", let meta = header.payload, meta.id == id,
                  !meta.generated else { return nil }
            cwd = meta.cwd
            title = codexTitles[id]
        } else {
            guard name.count == 36 else { return nil }
            var workspace: String?
            var prompt: String?
            for line in lines.prefix(80) {
                guard let header = try? decoder.decode(Header.self, from: Data(line)),
                      header.sessionId == id, header.isSidechain != true else { continue }
                if header.type == "derived-from",
                   let origin = try? decoder.decode(ClaudeDerivation.self, from: Data(line)),
                   origin.sessions.contains(where: { $0.via == "subprocess" }) { return nil }
                if includeTitle, header.type == "custom-title" {
                    title = claudePreview((try? decoder.decode(ClaudeTitle.self, from: Data(line)))?.customTitle) ?? title
                }
                guard header.type == "user",
                      let path = header.cwd, path.hasPrefix("/") else { continue }
                if workspace == nil { workspace = path }
                if includeTitle, prompt == nil {
                    prompt = claudePreview((try? decoder.decode(ClaudePrompt.self, from: Data(line)))?.message.content)
                }
            }
            guard let workspace else { return nil }
            cwd = workspace
            title = title ?? prompt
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
    let claudeAccounts: [DesktopAccount]
    let openClaudeSession: @MainActor (LocalSession) async throws -> Bool
    @AppStorage("discoverSessions") private var discover = true
    @AppStorage("showSessionTitles") private var showTitles = true
    @State private var result: SessionDiscovery.Result?
    @State private var refreshID = UUID()
    @State private var error: String?
    @State private var opening: URL?
    @State private var search = ""
    @State private var agent: Client?
    @State private var expandedProject: URL?

    private struct Scan: Equatable {
        let profiles: [UUID]
        let titles: Bool
        let enabled: Bool
        let refresh: UUID
    }

    private var projects: [(key: URL, value: [LocalSession])] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let sessions = (result?.sessions ?? []).filter { session in
            guard agent == nil || session.home.client == agent else { return false }
            return query.isEmpty || session.workspace.path.localizedStandardContains(query)
                || (showTitles && session.title?.localizedStandardContains(query) == true)
                || session.uuid.uuidString.localizedStandardContains(query)
        }
        let groups = Dictionary(grouping: sessions, by: \.project)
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
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search sessions and projects", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel("Clear search")
                    }
                }
                .padding(8)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Picker("Agent", selection: $agent) {
                    Text("All agents").tag(nil as Client?)
                    Text("Codex").tag(Client.codex as Client?)
                    Text("Claude Code").tag(Client.claude as Client?)
                }.pickerStyle(.segmented).labelsHidden()
                if let result {
                    let matchingProjects = projects
                    if result.sessions.isEmpty {
                        Text("No local Codex or Claude Code sessions found.").foregroundStyle(.secondary)
                    } else if matchingProjects.isEmpty {
                        Text("No sessions match your search and agent filter.").foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                ForEach(matchingProjects, id: \.key) { project in
                                    DisclosureGroup(isExpanded: Binding(
                                        get: { expandedProject == project.key },
                                        set: { expanded in
                                            if expanded { expandedProject = project.key }
                                            else if expandedProject == project.key { expandedProject = nil }
                                        }
                                    )) {
                                        VStack(spacing: 5) {
                                            ForEach(project.value) { session in row(session) }
                                        }.padding(.top, 6)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 8) {
                                                Text(project.key.lastPathComponent.isEmpty ? "/" : project.key.lastPathComponent)
                                                    .font(.headline).lineLimit(1).truncationMode(.middle)
                                                Text("\(project.value.count)")
                                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                                    .accessibilityLabel("\(project.value.count) sessions")
                                            }
                                            Text(project.key.path).font(.caption).foregroundStyle(.secondary)
                                                .lineLimit(1).truncationMode(.middle).help(project.key.path)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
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
                let scan = Task.detached(priority: .utility) {
                    SessionDiscovery.scan(homes: homes, includeTitles: titles, claudeAccounts: claudeAccounts)
                }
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
                if session.workspace.path != session.project.path {
                    Text("Worktree · \(session.workspace.lastPathComponent)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).help(session.workspace.path)
                }
            }
            Spacer(minLength: 4)
            Button("Continue") {
                guard opening == nil else { return }
                opening = session.id
                Task {
                    defer { opening = nil }
                    do { try await session.resume(openClaudeSession: openClaudeSession); error = nil }
                    catch { self.error = error.localizedDescription }
                }
            }
            .disabled(session.ambiguous || opening != nil)
            .help(session.ambiguous ? "More than one transcript has this ID in the same store" : "Open this conversation with \(session.home.client.title)")
        }
        .padding(8)
        .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }
}
