import Foundation

// Claude Desktop opens any session Claude Code has stored. Claude Code can continue a conversation from a file, so
// Contextcrew gives it the excerpts as earlier turns and has it store them under a new ID. Naming the session is a
// command Claude Code runs itself, so no model is called and nothing is sent.
enum ClaudeImport {
    static func link(_ id: UUID) -> URL {
        URL(string: "claude://resume?session=" + id.uuidString.lowercased())!
    }

    // Claude finds earlier turns by following each message to the one before it.
    static func transcript(_ handoff: HandoffContent, task: UUID?, id: UUID) throws -> Data {
        var previous: Any = NSNull(), data = Data()
        for var record in CodexImport.records(handoff, task: task, id: id) {
            if let uuid = record["uuid"] {
                record["parentUuid"] = previous
                record["isSidechain"] = false
                previous = uuid
                if record["type"] as? String == "assistant", var message = record["message"] as? [String:Any] {
                    message["id"] = "msg_" + UUID().uuidString.lowercased()
                    message["type"] = "message"
                    message["model"] = "<synthetic>"
                    message["content"] = [["type": "text", "text": message["content"]]]
                    message["stop_reason"] = "end_turn"
                    message["usage"] = ["input_tokens": 0, "output_tokens": 0]
                    record["message"] = message
                }
            }
            data += try JSONSerialization.data(withJSONObject: record) + Data([10])
        }
        return data
    }

    // Returns the session Claude stored for this conversation.
    static func run(_ handoff: HandoffContent, task: UUID?, executable: URL,
                    store: URL = SessionHome.standard(for: .claude), timeout: TimeInterval = 20) throws -> UUID {
        let manager = FileManager.default, source = UUID(), id = UUID()
        let folder = manager.temporaryDirectory.appendingPathComponent("Contextcrew import " + source.uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent(source.uuidString.lowercased() + ".jsonl")
        try transcript(handoff, task: task, id: source).write(to: file)

        // Claude files a session under the folder it was started in.
        let stored = try launch(executable, ["--resume", file.path, "--fork-session", "--session-id", id.uuidString.lowercased(),
                                             "/rename " + CodexImport.title(handoff)], in: handoff.folder, timeout: timeout)
        guard stored, isStored(id, in: store) else { throw DesktopFailure("Claude couldn’t store this conversation.") }
        return id
    }

    // Runs one command that Claude Code handles itself. Returns whether it succeeded in time.
    static func launch(_ executable: URL, _ arguments: [String], in folder: URL, timeout: TimeInterval) throws -> Bool {
        let process = Process()
        process.executableURL = executable
        // Safe mode leaves out the user’s hooks, plugins and connectors, which these commands don’t need.
        process.arguments = ["-p", "--output-format", "json", "--safe-mode", "--strict-mcp-config"] + arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        let finished = ended.wait(timeout: .now() + timeout) == .success
        if !finished { kill(process.processIdentifier, SIGKILL) }
        return finished && process.terminationStatus == 0
    }

    private static func isStored(_ id: UUID, in store: URL) -> Bool {
        let projects = store.appendingPathComponent("projects"), name = id.uuidString.lowercased() + ".jsonl"
        return (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil))?
            .contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } ?? false
    }

    // Claude Desktop downloads its own Claude Code, so the user need not install one.
    static func executable(support: URL = FileManager.default.homeDirectoryForCurrentUser
                               .appendingPathComponent("Library/Application Support/Claude"),
                           home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           system: [URL] = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"].map { URL(fileURLWithPath: $0) }) -> URL? {
        func entries(_ folder: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
        }
        // Newer versions of Claude Desktop add a folder between the version and the app.
        let bundled = entries(support.appendingPathComponent("claude-code")).flatMap { [$0] + entries($0) }
            .map { $0.appendingPathComponent("claude.app/Contents/MacOS/claude") }
        return (bundled + [home.appendingPathComponent(".local/bin/claude")] + system)
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }?.standardizedFileURL
    }
}
