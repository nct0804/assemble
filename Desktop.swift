import AppKit

extension Client {
    var bundleID: String {
        self == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop"
    }
    var dataKey: String {
        self == .codex ? "CODEX_ELECTRON_USER_DATA_PATH" : "CLAUDE_USER_DATA_DIR"
    }
}

struct DesktopFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// The default Codex home is the only workspace. Saved homes are used solely
// for browser sign-in, identity checks and usage. Never copy Desktop state.
struct CodexIdentity: Hashable {
    let email: String
    let workspace: String

    init(email: String, workspace: String) {
        self.email = email.lowercased()
        self.workspace = workspace
    }

    static func read(home: URL, app: URL) throws -> Self? {
        let server = CodexServer(root: home, app: app)
        defer { server.stop() }
        try server.start(timeout: 10)
        return try server.identity(home: home).identity
    }
}

struct CodexSwitch {
    static var standard: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }
    let home: URL
    let target: URL
    let backup: URL
    let expected: CodexIdentity
    let outgoing: CodexIdentity?
    let identify: (URL) throws -> CodexIdentity?

    static func login(at directory: URL) throws -> Data? {
        let file = directory.appendingPathComponent("auth.json")
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw DesktopFailure("Refusing a linked Codex account folder.")
        }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw DesktopFailure("Couldn’t open the Codex sign-in safely.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, info.st_size > 0, info.st_size < 1_048_576,
              let data = try handle.readToEnd(), data.count == info.st_size else {
            throw DesktopFailure("Invalid Codex sign-in file.")
        }
        return data
    }

    static func workspaceID(_ data: Data) throws -> String {
        struct Login: Decodable {
            struct Tokens: Decodable { let account_id: String }
            let tokens: Tokens
        }
        guard let id = (try? JSONDecoder().decode(Login.self, from: data))?.tokens.account_id,
              !id.isEmpty else { throw DesktopFailure("Use a file-based ChatGPT sign-in to switch accounts.") }
        return id
    }

    // The end of the paid period, as of the last time Codex renewed this sign-in. Reads one date from the ID token.
    static func paidUntil(_ data: Data) -> Date? {
        struct Login: Decodable {
            struct Tokens: Decodable { let id_token: String }
            let tokens: Tokens
        }
        struct Claims: Decodable {
            struct Account: Decodable { let chatgpt_subscription_active_until: String? }
            let account: Account
            enum CodingKeys: String, CodingKey { case account = "https://api.openai.com/auth" }
        }
        guard let token = (try? JSONDecoder().decode(Login.self, from: data))?.tokens.id_token else { return nil }
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        guard let claims = Data(base64Encoded: body).flatMap({ try? JSONDecoder().decode(Claims.self, from: $0) }),
              let date = claims.account.chatgpt_subscription_active_until else { return nil }
        return ISO8601DateFormatter().date(from: date)
    }

    // Stage with owner-only permissions on the same volume. Never truncate a
    // working login or overwrite a concurrent refresh observed before rename.
    private func replace(_ previous: Data?, with data: Data, in directory: URL) throws {
        let file = directory.appendingPathComponent("auth.json")
        let temporary = directory.appendingPathComponent(".contextcrew-" + UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DesktopFailure("Couldn’t stage the Codex sign-in.") }
        defer { unlink(temporary.path) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        guard try Self.login(at: directory) == previous, rename(temporary.path, file.path) == 0 else {
            throw DesktopFailure("Codex sign-in changed during switching. Refresh and retry.")
        }
    }

    func preflight() throws {
        guard let login = try Self.login(at: target), try Self.workspaceID(login) == expected.workspace,
              try identify(target) == expected else {
            throw DesktopFailure("Couldn’t confirm the requested account. Refresh or sign in again.")
        }
    }

    // Called after Desktop exits. Register the backup before changing the
    // active file so the original remains selectable even after a crash.
    func install(register: () throws -> Void) throws {
        guard home != target, home != backup, target != backup,
              try identify(home) == outgoing else {
            throw DesktopFailure("The active Codex account changed. Refresh and retry.")
        }
        let original = try Self.login(at: home)
        if let outgoing, let original {
            guard try Self.workspaceID(original) == outgoing.workspace else {
                throw DesktopFailure("Couldn’t verify the previous Codex workspace.")
            }
            try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            let saved = try Self.login(at: backup)
            if let saved {
                guard try Self.workspaceID(saved) == outgoing.workspace, try identify(backup) == outgoing else {
                    throw DesktopFailure("The saved account changed. Refresh and retry.")
                }
            }
            try replace(saved, with: original, in: backup)
            try register()
        } else if original != nil || outgoing != nil {
            throw DesktopFailure("Couldn’t safely save the existing Codex sign-in.")
        }
        guard let next = try Self.login(at: target), try Self.workspaceID(next) == expected.workspace else {
            throw DesktopFailure("The selected sign-in is unavailable.")
        }
        try replace(original, with: next, in: home)
        do {
            guard try identify(home) == expected, try Self.login(at: home) == next else {
                throw DesktopFailure("Account verification failed.")
            }
        } catch {
            do {
                if let original {
                    try replace(next, with: original, in: home)
                } else {
                    guard try Self.login(at: home) == next, unlink(home.appendingPathComponent("auth.json").path) == 0
                    else { throw DesktopFailure("Sign-in changed.") }
                }
            } catch {
                throw DesktopFailure("Couldn’t restore the previous sign-in safely. Verify Codex before continuing.")
            }
            throw DesktopFailure("Couldn’t verify the switch. Restored the previous sign-in.")
        }
    }
}

// Claude Desktop indexes local Code sessions per account and organization.
// Share the transcript store only. Never copy a complete session record:
// it can include tool permissions, connectors and remote-control state.
struct ClaudeWorkspace {
    static var standard: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }
    let projects: URL
    let profile: URL?

    func validate() throws {
        let fm = FileManager.default
        if let profile {
            guard try profile.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
                throw DesktopFailure("Refusing a linked Claude account folder.")
            }
            let local = profile.appendingPathComponent("projects")
            if let link = try? fm.destinationOfSymbolicLink(atPath: local.path) {
                guard link == projects.path else { throw DesktopFailure("Unexpected Claude projects link.") }
            } else if fm.fileExists(atPath: local.path) {
                guard try fm.contentsOfDirectory(atPath: local.path).isEmpty else {
                    throw DesktopFailure("This Claude account has private local projects. They were left intact.")
                }
            }
        }
        guard (try? fm.destinationOfSymbolicLink(atPath: projects.path)) == nil else {
            throw DesktopFailure("Refusing an unexpected shared projects link.")
        }
    }

    func prepare() throws {
        try validate()
        guard let profile else { return }
        let fm = FileManager.default
        let local = profile.appendingPathComponent("projects")
        try fm.createDirectory(at: projects, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if (try? fm.destinationOfSymbolicLink(atPath: local.path)) == projects.path { return }
        if fm.fileExists(atPath: local.path) && rmdir(local.path) != 0 {
            throw DesktopFailure("Claude created a private project. Switching stopped to protect it.")
        }
        try fm.createSymbolicLink(atPath: local.path, withDestinationPath: projects.path)
    }

    struct Index {
        let desktop: URL
        let scope: String

        func sessionMetadata() -> [(id: UUID, workspace: String, origin: String, title: String)] {
            guard let directory = try? folder(create: false),
                  let entries = try? ClaudeWorkspace.entries(in: directory) else { return [] }
            return entries.compactMap { entry in
                guard let id = UUID(uuidString: entry.cliSessionId) else { return nil }
                return (id, entry.cwd, entry.originCwd, entry.title)
            }
        }

        func containsOpenSession(localID: String, cliID: UUID, workspace: URL) -> Bool {
            guard ClaudeNavigation.isLocalSessionID(localID),
                  let directory = try? folder(create: false),
                  let entry = ClaudeWorkspace.entry(at: directory.appendingPathComponent(localID + ".json")) else { return false }
            return matches(entry, cliID: cliID, workspace: workspace)
        }

        func continuationID(cliID: UUID, workspace: URL) throws -> String? {
            guard let directory = try folder(create: false) else { return nil }
            let entries = try ClaudeWorkspace.entries(in: directory).filter {
                !$0.isArchived && matches($0, cliID: cliID, workspace: workspace)
            }
            return entries.count == 1 ? entries.first?.sessionId : nil
        }

        private func matches(_ entry: Entry, cliID: UUID, workspace: URL) -> Bool {
            guard UUID(uuidString: entry.cliSessionId) == cliID else { return false }
            let paths = [entry.cwd, entry.originCwd].map {
                URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path
            }
            let path = workspace.resolvingSymlinksInPath().standardizedFileURL.path
            if paths.contains(path) { return true }
            // Desktop can recreate a worktree under a new name while keeping the CLI session ID.
            guard let worktree = path.range(of: "/.claude/worktrees/", options: .backwards) else { return false }
            return paths[1] == String(path[..<worktree.lowerBound])
        }

        func folder(create: Bool) throws -> URL? {
            let ids = scope.components(separatedBy: ".")
            guard ids.count == 2, ids.allSatisfy({ UUID(uuidString: $0) != nil }),
                  Usage.claude(at: desktop).scope == scope else {
                throw DesktopFailure("Claude account or organization changed. Refresh and retry.")
            }
            let fm = FileManager.default
            var folder = desktop
            for part in ["", "claude-code-sessions"] + ids {
                if !part.isEmpty { folder.appendPathComponent(part) }
                guard (try? fm.destinationOfSymbolicLink(atPath: folder.path)) == nil else {
                    throw DesktopFailure("Refusing a linked Claude session folder.")
                }
                if !fm.fileExists(atPath: folder.path) {
                    guard create else { return nil }
                    try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                }
            }
            return folder
        }
    }

    private struct Entry: Codable {
        let sessionId: String
        let cliSessionId: String
        let cwd: String
        let originCwd: String
        let createdAt: Int64
        let lastActivityAt: Int64
        let title: String
        let isArchived: Bool
        let model: String
        let recordKind: String?
    }

    private static func entry(at file: URL) -> Entry? {
        guard file.pathExtension == "json",
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink == false,
              let bytes = try? Data(contentsOf: file),
              let item = try? JSONDecoder().decode(Entry.self, from: bytes),
              file.deletingPathExtension().lastPathComponent == item.sessionId,
              ClaudeNavigation.isLocalSessionID(item.sessionId),
              UUID(uuidString: item.cliSessionId) != nil,
              item.cwd.hasPrefix("/"), item.originCwd.hasPrefix("/"),
              item.recordKind == nil || item.recordKind == "ccd" else { return nil }
        return item
    }

    private static func entries(in folder: URL) throws -> [Entry] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return files.compactMap(Self.entry(at:))
    }

    @discardableResult
    func seed(_ destination: Index, from sources: [Index]) throws -> Int {
        let fm = FileManager.default
        guard !sources.isEmpty, fm.fileExists(atPath: projects.path) else { return 0 }
        try validate()
        let folders = try fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        var transcripts = Set<String>()
        for folder in folders {
            let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink == false else { continue }
            for name in try fm.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".jsonl") {
                transcripts.insert(String(name.dropLast(6)))
            }
        }
        guard let output = try destination.folder(create: true) else { return 0 }
        var known = Set(try Self.entries(in: output).map(\.cliSessionId))
        var count = 0
        for source in sources {
            guard let input = try source.folder(create: false), input != output else { continue }
            for entry in try Self.entries(in: input) where transcripts.contains(entry.cliSessionId) {
                let file = output.appendingPathComponent(entry.sessionId + ".json")
                guard !fm.fileExists(atPath: file.path), known.insert(entry.cliSessionId).inserted else { continue }
                try JSONEncoder().encode(entry).write(to: file, options: .withoutOverwriting)
                count += 1
            }
        }
        return count
    }
}

// Browser links are addressed to the Claude app, not to a profile folder.
// Only the pending sign-in may be running when the browser returns.
struct ClaudeLogin {
    let target: DesktopTarget
    let accounts: [DesktopAccount]
    let preferredID: String?
    var running: () -> [NSRunningApplication] = {
        NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
            .filter { !$0.isTerminated }
    }

    func previousAccount(in apps: [NSRunningApplication]) throws -> DesktopAccount? {
        var matches: [DesktopAccount] = []
        for app in apps where !app.isTerminated {
            if let account = accounts.first(where: { DesktopTarget.owns(app, client: .claude, data: $0.folder) }) {
                matches.append(account)
                continue
            }
            // Older versions left the unsigned login window open after cancellation.
            let profiles = target.directory.deletingLastPathComponent()
            let folders = try FileManager.default.contentsOfDirectory(at: profiles, includingPropertiesForKeys: nil)
            let unfinished = folders.contains { folder in
                guard UUID(uuidString: folder.lastPathComponent) != nil,
                      (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return false }
                let data = folder.appendingPathComponent("DesktopData")
                return (try? data.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false &&
                    DesktopTarget.owns(app, client: .claude, data: data) && Usage.claude(at: data).scope == nil
            }
            guard unfinished || app.isTerminated else {
                throw DesktopFailure("Close the unrecognized Claude window before adding an account.")
            }
        }
        return matches.first { $0.id == preferredID } ?? matches.first
    }

    func exclusive(_ app: NSRunningApplication) -> Bool {
        let live = running()
        return !app.isTerminated && live.count == 1 && live.first == app
    }

    @MainActor func launch(replacing apps: [NSRunningApplication]) async throws -> NSRunningApplication {
        try await withCheckedThrowingContinuation { continuation in
            target.open(replacing: apps, beforeLaunch: {
                guard running().isEmpty else {
                    throw DesktopFailure("Claude reopened before sign-in. Close it and retry.")
                }
            }) { continuation.resume(with: $0) }
        }
    }

    @MainActor func restore(_ previous: DesktopAccount?, closing login: NSRunningApplication?) async throws {
        if let login, !login.isTerminated {
            guard target.owns(login), login.terminate() || login.isTerminated else {
                throw DesktopFailure("Close the Claude sign-in window before retrying.")
            }
            let deadline = ContinuousClock.now + .seconds(10)
            while !login.isTerminated {
                guard ContinuousClock.now < deadline else { throw DesktopFailure("Claude is still closing.") }
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        guard let previous, running().isEmpty else { return }
        let profile = previous.profile.map { DesktopTarget(client: .claude, directory: $0.directory) }
        let _: NSRunningApplication = try await withCheckedThrowingContinuation { continuation in
            DesktopTarget.activate(client: .claude, data: previous.folder, environment: profile?.environment) {
                continuation.resume(with: $0)
            }
        }
    }
}

struct DesktopTarget {
    let client: Client
    let directory: URL
    var data: URL { directory.appendingPathComponent("DesktopData") }

    var environment: [String:String] {
        [client.configKey: directory.path, client.dataKey: data.path]
    }

    // Verify the live process has files open under this exact profile. A bundle ID
    // alone may identify several accounts. Never read file contents or CLI tokens.
    func owns(_ app: NSRunningApplication) -> Bool {
        Self.owns(app, client: client, data: data)
    }

    static func owns(_ app: NSRunningApplication, client: Client, data: URL) -> Bool {
        guard app.bundleIdentifier == client.bundleID, !app.isTerminated else { return false }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-a", "-p", String(app.processIdentifier), "-Fn"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // Foundation abbreviates /private/tmp to /tmp, whereas lsof prints physical paths.
        guard let physical = realpath(data.path, nil) else { return false }
        defer { free(physical) }
        let prefix = "n" + String(cString: physical) + "/"
        return String(decoding: output, as: UTF8.self).split(separator: "\n").contains {
            $0.hasPrefix(prefix)
        }
    }

    func open(replacing: [NSRunningApplication] = [],
              beforeLaunch: (() throws -> Void)? = nil,
              completion: @escaping (Result<NSRunningApplication, Error>) -> Void) {
        do {
            for folder in [directory, data] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
                else { throw DesktopFailure("Refusing a linked profile folder.") }
            }
        } catch { completion(.failure(error)); return }
        Self.activate(client: client, data: data, environment: environment,
                      replacing: replacing, beforeLaunch: beforeLaunch,
                      completion: completion)
    }

    static func activate(client: Client, data: URL, environment: [String:String]? = nil,
                         replacing: [NSRunningApplication] = [],
                         beforeLaunch: (() throws -> Void)? = nil,
                         forceRestart: Bool = false,
                         confirmRestart: Bool = false,
                         completion: @escaping (Result<NSRunningApplication, Error>) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client.bundleID)
        else { completion(.failure(DesktopFailure("Install the desktop app first."))); return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID)
        DispatchQueue.global(qos: .userInitiated).async {
            let existing = !forceRestart ? running.first { owns($0, client: client, data: data) } : nil
            Task { @MainActor in
                let exiting = replacing.filter { $0.bundleIdentifier == client.bundleID && $0 != existing }
                if confirmRestart && exiting.contains(where: { !$0.isTerminated }) {
                    let alert = NSAlert()
                    alert.messageText = "Switching accounts will restart \(client.title)"
                    alert.informativeText = "Finish or stop any running work in \(client.title) before switching."
                    alert.addButton(withTitle: "Cancel")
                    alert.addButton(withTitle: "Switch account")
                    guard alert.runModal() == .alertSecondButtonReturn else {
                        completion(.failure(CancellationError()))
                        return
                    }
                }
                for app in exiting where !app.isTerminated {
                    guard app.terminate() || app.isTerminated else {
                        completion(.failure(DesktopFailure("Couldn’t quit \(client.title). Your sign-in is unchanged.")))
                        return
                    }
                }
                let deadline = ContinuousClock.now + .seconds(10)
                while exiting.contains(where: { !$0.isTerminated }) {
                    guard ContinuousClock.now < deadline else {
                        completion(.failure(DesktopFailure("\(client.title) is still open. Finish quitting it and retry.")))
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if let existing, !existing.isTerminated {
                    existing.activate(options: [.activateAllWindows])
                    completion(.success(existing))
                    return
                }
                if forceRestart && environment == nil &&
                    NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID).contains(where: { !$0.isTerminated }) {
                    completion(.failure(DesktopFailure("Desktop reopened during switching. Your sign-in is unchanged.")))
                    return
                }
                do {
                    if let beforeLaunch {
                        try await Task.detached(priority: .userInitiated) { try beforeLaunch() }.value
                    }
                }
                catch { completion(.failure(error)); return }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.createsNewApplicationInstance = environment != nil
                if let environment {
                    config.environment = environment
                    config.arguments = ["--user-data-dir=" + data.path]
                }
                NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                    guard let app, !running.contains(app) else {
                        DispatchQueue.main.async {
                            if forceRestart && client == .codex {
                                completion(.failure(DesktopFailure("Account switched. Open Codex manually to finish.")))
                            } else {
                                completion(.failure(error ?? DesktopFailure("Couldn’t open Desktop.")))
                            }
                        }
                        return
                    }
                    DispatchQueue.global(qos: .userInitiated).async {
                        for _ in 0..<24 {
                            if owns(app, client: client, data: data) {
                                DispatchQueue.main.async { completion(.success(app)) }
                                return
                            }
                            if app.isTerminated { break }
                            Thread.sleep(forTimeInterval: 0.4)
                        }
                        DispatchQueue.main.async {
                            completion(.failure(DesktopFailure("Could not verify the desktop data folder. Do not sign in until the profile is verified.")))
                        }
                    }
                }
            }
        }
    }
}
