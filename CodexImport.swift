import Foundation

// What a handoff passes on, before it becomes a prompt or an imported conversation.
struct HandoffContent {
    let folder: URL
    let title: String?
    let request: String?
    let messages: [(role: String, text: String)]
    let worktreeRemoved: Bool
    let branch: String?
    // The agent the conversation comes from.
    var source: Client = .claude
}

// Codex's own importer turns a Claude Code transcript into a Codex conversation. Passed this way, the excerpts are
// earlier turns rather than one long message, so the agent waits for the user instead of acting on them at once.
// Switchin’ writes a transcript of the excerpts to a private folder and asks Codex to import only that file.
enum CodexImport {
    static let endMark = "<EXTERNAL SESSION IMPORTED>"
    static let summaryHeading = "[Summary Claude wrote when it compacted the conversation. It may be outdated, and later messages take precedence.]"
    private static let notePrefix = "[Contextcrew imported excerpts of "
    // Conversations imported before the app was renamed from Assemble still begin with its old name.
    private static let knownNotePrefixes = [notePrefix, "[Assemble imported excerpts of "]

    static func transcript(_ handoff: HandoffContent, task: UUID?, id: UUID) throws -> Data {
        try records(handoff, task: task, id: id).reduce(into: Data()) {
            $0 += try JSONSerialization.data(withJSONObject: $1) + Data([10])
        }
    }

    // The excerpts in Claude Code’s transcript format.
    static func records(_ handoff: HandoffContent, task: UUID?, id: UUID, date: Date = Date()) -> [[String:Any]] {
        let parts = HandoffPrompt.excerpts(request: handoff.request, messages: handoff.messages, task: task,
                                           worktreeRemoved: handoff.worktreeRemoved, branch: handoff.branch)
        let title = handoff.title.map(name).flatMap { $0.isEmpty ? nil : $0 }, agent = handoff.source.agentName
        let note = notePrefix + (title.map { "the \(agent) session “\($0)”" } ?? "a \(agent) session")
            + ". Tool calls and their output were not imported, and […] marks text or messages that were left out."
            + " Before acting on files, inspect the current files and existing edits."
            + (handoff.worktreeRemoved ? " " + HandoffPrompt.movedNote(branch: handoff.branch) : "") + "]"
        let opening = ([note] + [parts.request, task.map(TaskStore.reference)].compactMap { $0 }).joined(separator: "\n\n")
        let said = [("user", opening)] + parts.messages.map { message in
            message.role == "summary" ? ("user", summaryHeading + "\n\n" + message.text) : (message.role, message.text)
        }
        let session = id.uuidString.lowercased(), stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var records: [[String:Any]] = said.enumerated().map { index, message in
            ["type": message.0, "sessionId": session, "uuid": UUID().uuidString.lowercased(), "cwd": handoff.folder.path,
             // Codex orders the turns by time.
             "timestamp": stamp.string(from: date.addingTimeInterval(Double(index) / 1_000 - 1)),
             "message": ["role": message.0, "content": message.1]]
        }
        records.append(["type": "custom-title", "customTitle": Self.title(handoff), "sessionId": session])
        return records
    }

    static func title(_ handoff: HandoffContent) -> String {
        let first = [handoff.title, handoff.request, handoff.messages.first { $0.role == "user" }?.text]
            .compactMap { $0.map(name) }.first { !$0.isEmpty }
        return String((first ?? "Handoff").prefix(60)) + " (from \(handoff.source.title))"
    }

    // A conversation handed back and forth is named after its last source only.
    private static func name(_ title: String) -> String {
        var name = oneLine(title)
        while let ending = Client.allCases.map({ " (from \($0.title))" }).first(where: name.hasSuffix) { name.removeLast(ending.count) }
        return name
    }

    private static func oneLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // The request in the first message of an imported conversation, or nil for any other message.
    static func request(in text: String) -> String? {
        guard knownNotePrefixes.contains(where: text.hasPrefix) else { return nil }
        let paragraphs = text.components(separatedBy: "\n\n")
        guard paragraphs[0].hasSuffix("]") else { return nil }
        return HandoffPrompt.withoutMarkers(paragraphs.dropFirst().joined(separator: "\n\n"))
    }

    static func received(_ message: (role: String, text: String)) -> (role: String, text: String) {
        guard message.role == "user", message.text.hasPrefix(summaryHeading + "\n\n") else { return message }
        return ("summary", String(message.text.dropFirst(summaryHeading.count + 2)))
    }

    // Codex may report the file by its resolved path, so the unique file name identifies it.
    static func sessionsItem(_ detected: [String:Any], file: URL) -> [String:Any]? {
        for item in detected["items"] as? [[String:Any]] ?? [] where item["itemType"] as? String == "SESSIONS" {
            guard var details = item["details"] as? [String:Any] else { continue }
            let ours = (details["sessions"] as? [[String:Any]] ?? []).filter { isFile($0["path"], file) }
            guard !ours.isEmpty else { continue }
            details["sessions"] = ours
            var only = item
            only["details"] = details
            return only
        }
        return nil
    }

    static func thread(_ message: [String:Any], importID: String, file: URL) -> UUID? {
        guard message["method"] as? String == "externalAgentConfig/import/completed",
              let params = message["params"] as? [String:Any], params["importId"] as? String == importID else { return nil }
        let successes = (params["itemTypeResults"] as? [[String:Any]] ?? []).flatMap { $0["successes"] as? [[String:Any]] ?? [] }
        return successes.first { isFile($0["source"], file) }.flatMap { ($0["target"] as? String).flatMap(UUID.init(uuidString:)) }
    }

    private static func isFile(_ path: Any?, _ file: URL) -> Bool {
        (path as? String).map { URL(fileURLWithPath: $0).lastPathComponent == file.lastPathComponent } ?? false
    }

    // Imports into the Codex folder Codex Desktop reads and returns the new conversation.
    static func run(_ handoff: HandoffContent, task: UUID?, app: URL,
                    codexHome: URL = SessionHome.standard(for: .codex)) throws -> UUID {
        let manager = FileManager.default, id = UUID()
        // The importer reads Claude transcripts from its home folder, so it gets one that holds only this file.
        let home = manager.temporaryDirectory.appendingPathComponent("Contextcrew import " + id.uuidString)
        try manager.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: home) }
        let file = home.appendingPathComponent(".claude/projects/handoff/\(id.uuidString.lowercased()).jsonl")
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try transcript(handoff, task: task, id: id).write(to: file)

        let server = CodexServer(root: codexHome, app: app, home: home)
        defer { server.stop() }
        try server.start(timeout: 30)
        let failure = DesktopFailure("Codex couldn’t import this conversation.")
        guard let item = sessionsItem(try server.request("externalAgentConfig/detect", params: ["includeHome": true]), file: file),
              let importID = try server.request("externalAgentConfig/import", params: ["migrationItems": [item]])["importId"] as? String
        else { throw failure }
        while true {
            let message = try server.notification("externalAgentConfig/import/completed")
            guard (message["params"] as? [String:Any])?["importId"] as? String == importID else { continue }
            guard let thread = thread(message, importID: importID, file: file) else { throw failure }
            // Without a name, Codex Desktop shows the note at the start of the first message.
            _ = try? server.request("thread/name/set", params: ["threadId": thread.uuidString.lowercased(), "name": title(handoff)])
            return thread
        }
    }
}
