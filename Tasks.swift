import Foundation

struct SessionRef: Codable, Hashable {
    let client: Client
    let uuid: UUID
}

extension SessionRef {
    init(_ session: LocalSession) { self.init(client: session.home.client, uuid: session.uuid) }
}

// One user goal across several sessions. Holds identifiers only, never conversation text.
struct TaskRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let project: String
    // In the order they joined. The first one started the task.
    var sessions: [SessionRef]
    let created: Date
    var updated: Date

    // A handoff that was opened but never sent leaves its source session alone here.
    var isLinked: Bool { sessions.count > 1 }
    var original: SessionRef? { sessions.first }
}

@MainActor final class TaskStore: ObservableObject {
    nonisolated static var standardFile: URL { Storage.folder.appendingPathComponent("tasks.json") }
    nonisolated static let unsentLifetime: TimeInterval = 90 * 86_400
    nonisolated static let markerPrefix = "End of excerpts. " + referencePrefix
    nonisolated static let referencePrefix = "Contextcrew" + referenceText
    // Both kinds of marker contain it, under any name the app has had, so a transcript can be searched for all at once.
    nonisolated static let referenceText = " task reference: "
    // Short and at the start of a word, or a long unbroken text takes minutes to search.
    nonisolated static let anyName = #"\b\w{1,20}"#

    // Every stored task, including handoffs that are still unsent. Use task(for:) to show a link.
    @Published private(set) var tasks: [TaskRecord] = []
    // Set while tasks cannot be read or saved. Links still work until Contextcrew quits.
    @Published private(set) var problem: String?

    private struct Archive: Codable {
        static let version = 1
        var version = Self.version
        let tasks: [TaskRecord]
    }

    private struct Format: Decodable { let version: Int }

    private let file: URL
    private let now: () -> Date
    private var saved: Data?
    private var readable = true

    init(file: URL = TaskStore.standardFile, now: @escaping () -> Date = Date.init) {
        self.file = file
        self.now = now
        load()
    }

    // Closes the quoted excerpts in a handoff prompt, so the new session can be recognized on disk.
    nonisolated static func marker(_ id: UUID) -> String { markerPrefix + id.uuidString.lowercased() }

    // Ends the first message of a conversation imported into Codex, where more messages follow.
    nonisolated static func reference(_ id: UUID) -> String { referencePrefix + id.uuidString.lowercased() }

    nonisolated static func task(inMarker line: String) -> UUID? {
        let pattern = #"^(End of excerpts\. )?"# + anyName + referenceText + "[0-9a-f-]{36}$"
        guard line.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return UUID(uuidString: String(line.suffix(36)))
    }

    // Nil until a second session joins, so an unsent handoff never looks linked.
    func task(for session: LocalSession) -> TaskRecord? {
        tasks.first { $0.isLinked && $0.sessions.contains(SessionRef(session)) }
    }

    // The task’s sessions that are still on disk, most recently used first.
    func sessions(of task: TaskRecord, in sessions: [LocalSession]) -> [LocalSession] {
        sessions.filter { task.sessions.contains(SessionRef($0)) }
            .sorted { ($0.updated, $0.file.path) > ($1.updated, $1.file.path) }
    }

    // The task’s sessions that are still on disk, in the order they joined. Always includes this session.
    func chain(of session: LocalSession, in sessions: [LocalSession]) -> [LocalSession] {
        guard let task = task(for: session) else { return [session] }
        return task.sessions.compactMap { ref in
            ref == SessionRef(session) ? session : sessions.first { SessionRef($0) == ref }
        }
    }

    func latest(of task: TaskRecord, client: Client? = nil, in sessions: [LocalSession]) -> LocalSession? {
        self.sessions(of: task, in: sessions).first { client == nil || $0.home.client == client }
    }

    // Reuses the session's task or creates one before a handoff.
    func begin(from session: LocalSession) throws -> TaskRecord {
        guard !session.ambiguous else { throw DesktopFailure("More than one transcript has this session ID in the same store.") }
        reconcile(with: [session])
        load()
        let ref = SessionRef(session)
        var updated = tasks.filter {
            $0.isLinked || $0.sessions.contains(ref) || now().timeIntervalSince($0.updated) < Self.unsentLifetime
        }
        let index: Int
        if let existing = updated.firstIndex(where: { $0.sessions.contains(ref) }) {
            if updated[existing].isLinked { return updated[existing] }
            updated[existing].updated = now()
            index = existing
        } else {
            updated.append(TaskRecord(id: UUID(), project: session.project.path, sessions: [ref], created: now(), updated: now()))
            index = updated.count - 1
        }
        tasks = updated
        save()
        return updated[index]
    }

    // Associates sessions that started from a handoff with their task.
    func reconcile(with sessions: [LocalSession]) {
        var linked = Set(tasks.flatMap(\.sessions))
        let candidates = sessions.filter { $0.handoffTask != nil && !$0.ambiguous && !linked.contains(SessionRef($0)) }
        guard !candidates.isEmpty else { return }
        load()
        linked = Set(tasks.flatMap(\.sessions))
        var updated = tasks
        for session in candidates.sorted(by: { ($0.updated, $0.file.path) < ($1.updated, $1.file.path) }) {
            guard let index = updated.firstIndex(where: { $0.id == session.handoffTask }),
                  updated[index].project == session.project.path,
                  linked.insert(SessionRef(session)).inserted else { continue }
            updated[index].sessions.append(SessionRef(session))
            updated[index].updated = now()
        }
        guard updated != tasks else { return }
        tasks = updated
        save()
    }

    // Runs before every change, because another copy of Contextcrew may have written the file.
    private func load() {
        do {
            let data: Data?
            do { data = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { data = nil }
            if data != saved {
                let stored = try data.map(Self.decode) ?? []
                tasks = stored + tasks.filter { task in !stored.contains { $0.id == task.id } }
                saved = data
                problem = nil
            }
            readable = true
        } catch {
            readable = false
            report((error as? DesktopFailure)?.errorDescription
                   ?? "Couldn’t read linked sessions. The file was left unchanged, and new links last until Contextcrew quits.")
        }
    }

    private static func decode(_ data: Data) throws -> [TaskRecord] {
        let decoder = JSONDecoder()
        guard try decoder.decode(Format.self, from: data).version == Archive.version else {
            throw DesktopFailure("Linked sessions were saved by another version of Contextcrew. New links last until Contextcrew quits.")
        }
        return try decoder.decode(Archive.self, from: data).tasks
    }

    // Never replaces a file that could not be read.
    private func save() {
        guard readable else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(Archive(tasks: tasks))
            let fm = FileManager.default
            let folder = file.deletingLastPathComponent()
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            let temporary = folder.appendingPathComponent(".tasks-" + UUID().uuidString)
            let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw DesktopFailure("Couldn’t stage linked sessions.") }
            defer { unlink(temporary.path) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(temporary.path, file.path) == 0 else { throw DesktopFailure("Couldn’t save linked sessions.") }
            saved = data
            problem = nil
        } catch {
            report("Couldn’t save linked sessions. New links last until Contextcrew quits.")
        }
    }

    private func report(_ message: String) {
        if problem != message { problem = message }
    }
}
