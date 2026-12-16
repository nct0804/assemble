import AppKit
import Darwin

// Whether the agent is in the middle of a turn. Unknown never blocks the user.
enum SessionActivity: Equatable, Sendable {
    case running, idle, unknown

    static func read(_ session: LocalSession) -> Self {
        read(session, claudeDefault: SessionHome.standard(for: .claude), now: Date(), codexAlive: codexProcessAlive)
    }

    // The defaults above are parameters here so tests only touch fixtures.
    static func read(_ session: LocalSession, claudeDefault: URL, now: Date,
                     codexAlive: () -> Bool) -> Self {
        // Codex only compresses finished sessions, and their bytes hold no readable turn.
        if session.compressed { return .idle }
        guard let transcript = openRegular(session.file) else { return .unknown }
        defer { try? transcript.handle.close() }
        switch session.home.client {
        case .claude: return claude(session, fallback: claudeDefault)
        case .codex: return codex(transcript, now: now, alive: codexAlive)
        }
    }

    // MARK: Claude Code

    private struct ClaudeProcess: Decodable {
        let sessionId: String
        let pid: Int32
        let status: String?
        let procStart: String?
    }

    // Claude Code writes <config dir>/sessions/<pid>.json while it is alive. "waiting" is a
    // prompt in the middle of a turn. "shell" means the turn is over and only a background
    // command is left, which may run forever, so it does not hold a continuation.
    // A dead or reused pid proves nothing about the turn.
    private static func claude(_ session: LocalSession, fallback: URL) -> Self {
        var idle = false, unrecognized = false
        var seen = Set<String>()
        for home in [session.home.directory, fallback] {
            let directory = home.appendingPathComponent("sessions")
            guard seen.insert(directory.resolvingSymlinksInPath().path).inserted,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { continue }
            for name in names where name.hasSuffix(".json") && Int32(name.dropLast(5)) != nil {
                guard let file = openRegular(directory.appendingPathComponent(name)), file.size <= 64 * 1_024,
                      let data = try? file.handle.read(upToCount: 64 * 1_024),
                      let record = try? JSONDecoder().decode(ClaudeProcess.self, from: data),
                      UUID(uuidString: record.sessionId) == session.uuid,
                      isSameProcess(record.pid, procStart: record.procStart) else { continue }
                switch record.status {
                case "busy", "waiting": return .running
                case "idle", "shell": idle = true
                default: unrecognized = true
                }
            }
        }
        return idle && !unrecognized ? .idle : .unknown
    }

    // procStart is the process start time in UTC, as `ps -o lstart` prints it. If the format
    // ever changes, a live pid is all we can check.
    private static func isSameProcess(_ pid: pid_t, procStart: String?) -> Bool {
        guard pid > 0 else { return false }
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0,
              Int32(info.kp_proc.p_stat) != SZOMB else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        let normalized = procStart?.split(separator: " ").joined(separator: " ")
        guard let normalized, let recorded = formatter.date(from: normalized) else { return true }
        return abs(recorded.timeIntervalSince1970 - TimeInterval(info.kp_proc.p_starttime.tv_sec)) <= 2
    }

    // MARK: Codex

    private struct CodexRecord: Decodable {
        struct Payload: Decodable { let type: String? }
        let type: String
        let payload: Payload?
    }

    // Staleness: a crash leaves a started turn with no end. Such a turn counts as running
    // only while some Codex process is alive and the rollout was written in the last 30
    // minutes (a live turn writes far more often); otherwise it is unknown.
    static let codexStaleAfter: TimeInterval = 30 * 60
    static let firstWindow = 64 * 1_024
    private static let windowLimit = 8 * 1_024 * 1_024

    private static func codex(_ file: OpenFile, now: Date, alive: () -> Bool) -> Self {
        var window = firstWindow
        while true {
            let offset = max(0, file.size - window)
            guard (try? file.handle.seek(toOffset: UInt64(offset))) != nil,
                  let data = try? file.handle.read(upToCount: min(window, file.size)) else { return .unknown }
            var lines = data.split(separator: 10)
            if offset > 0, !lines.isEmpty { lines.removeFirst() }
            for line in lines.reversed() {
                // Cheap byte check first; most records are conversation text we never decode.
                guard line.range(of: Data("\"event_msg\"".utf8)) != nil,
                      let record = try? JSONDecoder().decode(CodexRecord.self, from: Data(line)),
                      record.type == "event_msg" else { continue }
                switch record.payload?.type {
                case "task_complete", "turn_aborted": return .idle
                case "task_started":
                    return now.timeIntervalSince(file.modified) < codexStaleAfter && alive() ? .running : .unknown
                default: continue
                }
            }
            if offset == 0 || window >= windowLimit { return .unknown }
            window *= 4
        }
    }

    private static func codexProcessAlive() -> Bool {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0 else { return false }
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, 3, &processes, &size, nil, 0) == 0 else { return false }
        return processes.prefix(size / MemoryLayout<kinfo_proc>.stride).contains {
            var process = $0
            return withUnsafeBytes(of: &process.kp_proc.p_comm) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self).lowercased().hasPrefix("codex")
            }
        }
    }

    // MARK: Safe reads

    private struct OpenFile {
        let handle: FileHandle
        let size: Int
        let modified: Date
    }

    private static func openRegular(_ url: URL) -> OpenFile? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        return OpenFile(handle: handle, size: Int(info.st_size),
                        modified: Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)))
    }
}

// Holds a continuation while its source turn is running. Lives in MenuApp so a
// pending request survives closing the popover.
@MainActor final class ContinuationQueue: ObservableObject {
    struct Pending: Identifiable, Equatable {
        let id: URL
        let destination: Client?
        let requested: Date
    }

    @Published private(set) var pending: [URL:Pending] = [:]
    @Published private(set) var activity: [URL:SessionActivity] = [:]

    private let reader: @Sendable (LocalSession) -> SessionActivity
    private let now: () -> Date
    private let interval: Duration
    // Requests that can still be cancelled: everything whose action hasn't started.
    private var waiting: [URL:(token: UUID, task: Task<Void, Error>)] = [:]
    private var performing = false

    init(read: @escaping @Sendable (LocalSession) -> SessionActivity = { SessionActivity.read($0) },
         now: @escaping () -> Date = { Date() }, interval: Duration = .seconds(2)) {
        reader = read
        self.now = now
        self.interval = interval
    }

    func refresh(_ sessions: [LocalSession]) async {
        let reader = self.reader
        let read = await Task.detached(priority: .utility) {
            Dictionary(sessions.map { ($0.id, reader($0)) }, uniquingKeysWith: { first, _ in first })
        }.value
        guard !Task.isCancelled else { return }
        // A pending session may have left the list; keep what its own polling last saw.
        activity = read.merging(activity.filter { pending[$0.key] != nil }) { first, _ in first }
    }

    // Runs the action now, or once the running turn ends. Throws CancellationError if cancelled.
    func request(_ session: LocalSession, destination: Client?,
                 perform: @escaping @MainActor () async throws -> Void) async throws {
        let id = session.id, token = UUID()
        cancel(id)
        let task = Task { @MainActor in
            try await self.run(session, destination: destination, token: token, perform: perform)
        }
        waiting[id] = (token, task)
        defer { release(id, token) }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    func cancel(_ id: URL) {
        waiting.removeValue(forKey: id)?.task.cancel()
        pending[id] = nil
    }

    // Only the request that still owns the session may clear its entry.
    private func release(_ id: URL, _ token: UUID) {
        guard waiting[id]?.token == token else { return }
        waiting[id] = nil
        pending[id] = nil
    }

    private func run(_ session: LocalSession, destination: Client?, token: UUID,
                     perform: @MainActor () async throws -> Void) async throws {
        var held = await fresh(session) == .running
        while true {
            try Task.checkCancellation()
            if held {
                if pending[session.id] == nil {
                    pending[session.id] = Pending(id: session.id, destination: destination, requested: now())
                }
                try await turnEnd(session)
            }
            if !performing { break }
            // One action at a time. A turn may start again while we wait our place.
            while performing { try await Task.sleep(for: interval) }
            if !held { held = await fresh(session) == .running }
        }
        try Task.checkCancellation()
        performing = true
        defer { performing = false }
        release(session.id, token)
        try await perform()
    }

    // Two idle reads in a row, so the gap between two turns doesn't release the action.
    // Unknown is not evidence that the turn ended: give up instead of waiting forever.
    private func turnEnd(_ session: LocalSession) async throws {
        var idle = 0, unknown = 0
        while idle < 2 {
            try await Task.sleep(for: interval)
            let state = await fresh(session)
            try Task.checkCancellation()
            idle = state == .idle ? idle + 1 : 0
            unknown = state == .unknown ? unknown + 1 : 0
            if unknown >= 3 {
                throw DesktopFailure("Couldn’t confirm the running turn ended (its transcript or process is gone), so nothing was opened. Try again.")
            }
        }
    }

    private func fresh(_ session: LocalSession) async -> SessionActivity {
        let reader = self.reader
        let state = await Task.detached(priority: .userInitiated) { reader(session) }.value
        activity[session.id] = state
        return state
    }
}
