import Foundation

enum ActivityTests {
    private final class States: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [URL:SessionActivity] = [:]
        private var reads: [URL:Int] = [:]
        subscript(_ id: URL) -> SessionActivity {
            get { lock.withLock { values[id] ?? .unknown } }
            set { lock.withLock { values[id] = newValue } }
        }
        func read(_ id: URL) -> SessionActivity {
            lock.withLock { reads[id, default: 0] += 1; return values[id] ?? .unknown }
        }
        func count(_ id: URL) -> Int { lock.withLock { reads[id] ?? 0 } }
    }

    @MainActor private final class Outcome {
        var done = false
        var error: Error?
    }

    @MainActor static func run(at root: URL) throws {
        try? FileManager.default.removeItem(at: root)
        try detection(at: root)
        try queue(at: root)
        print("Activity: Claude and Codex turn detection and the pending queue passed.")
    }

    private static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private static func session(_ client: Client, _ home: URL, name: String = UUID().uuidString) throws -> LocalSession {
        let file = home.appendingPathComponent("transcripts/\(name).jsonl")
        try write("{}\n", to: file)
        return LocalSession(uuid: UUID(uuidString: name)!, home: SessionHome(client: client, directory: home, label: "Test"),
                            file: file, workspace: home, title: nil, updated: Date(), ambiguous: false)
    }

    private static func detection(at root: URL) throws {
        let home = root.appendingPathComponent("home"), shared = root.appendingPathComponent("shared")
        func read(_ session: LocalSession, now: Date = Date(), alive: Bool = true) -> SessionActivity {
            SessionActivity.read(session, claudeDefault: shared, now: now, codexAlive: { alive })
        }

        // Claude: this test process stands in for a live agent.
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        precondition(sysctl(&query, 4, &info, &size, nil, 0) == 0)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        let started = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(info.kp_proc.p_starttime.tv_sec)))

        let claude = try session(.claude, home)
        func status(_ value: String, pid: Int32 = getpid(), procStart: String? = nil,
                    in directory: URL = home, file: Int = 1) throws {
            try write("""
                {"sessionId":"\(claude.uuid.uuidString.lowercased())","pid":\(pid),"status":"\(value)","procStart":"\(procStart ?? started)"}
                """, to: directory.appendingPathComponent("sessions/\(file).json"))
        }
        precondition(read(claude) == .unknown)
        for (value, expected) in [("busy", SessionActivity.running), ("waiting", .running), ("idle", .idle),
                                  ("shell", .idle), ("surprise", .unknown)] {
            try status(value)
            precondition(read(claude) == expected, value)
        }
        try status("busy", procStart: "Thu Jan 1 00:00:00 1970")
        precondition(read(claude) == .unknown, "reused pid")
        try status("busy", pid: Int32.max)
        precondition(read(claude) == .unknown, "dead pid")
        try status("idle")
        try status("busy", in: shared, file: 2)
        precondition(read(claude) == .running, "default directory")
        try FileManager.default.removeItem(at: shared)
        for broken in ["{", "[]", "{\"pid\":1}", String(repeating: "x", count: 70_000)] {
            try write(broken, to: home.appendingPathComponent("sessions/1.json"))
            precondition(read(claude) == .unknown)
        }
        try status("busy", in: shared)
        try FileManager.default.removeItem(at: home.appendingPathComponent("sessions/1.json"))
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("sessions/1.json"),
                                                   withDestinationURL: shared.appendingPathComponent("sessions/1.json"))
        try FileManager.default.moveItem(at: shared, to: root.appendingPathComponent("moved"))
        precondition(read(claude) == .unknown, "linked status file")
        try status("busy", file: 3)
        try FileManager.default.removeItem(at: claude.file)
        precondition(read(claude) == .unknown, "missing transcript")

        // Codex
        let codex = try session(.codex, home)
        func event(_ type: String) -> String { "{\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\"}}\n" }
        func rollout(_ text: String) throws { try write(text, to: codex.file) }
        precondition(read(codex) == .unknown)
        try rollout(event("task_started"))
        precondition(read(codex) == .running)
        precondition(read(codex, alive: false) == .unknown, "crashed")
        precondition(read(codex, now: Date().addingTimeInterval(SessionActivity.codexStaleAfter + 60)) == .unknown, "stale")
        try rollout(event("task_started") + event("task_complete"))
        precondition(read(codex) == .idle)
        try rollout(event("task_started") + event("turn_aborted") + "{\"type\":\"event_msg\",\"pay")
        precondition(read(codex) == .idle, "aborted, with a half-written line")
        try rollout(event("task_complete") + event("task_started"))
        precondition(read(codex) == .running)
        try rollout("not json\n\"event_msg\"\n{\"type\":\"response_item\",\"payload\":{\"type\":\"task_started\"}}\n")
        precondition(read(codex) == .unknown, "malformed")
        let filler = String(repeating: "{\"type\":\"response_item\"}\n", count: SessionActivity.firstWindow / 8)
        try rollout(event("task_started") + filler)
        precondition(read(codex) == .running, "start beyond the first window")
        try rollout(event("task_complete") + "{\"type\":\"response_item\",\"text\":\""
                    + String(repeating: "x", count: SessionActivity.firstWindow * 3) + "\"}\n")
        precondition(read(codex) == .idle, "one record larger than the first window")
    }

    @MainActor private static func queue(at root: URL) throws {
        let states = States()
        let stamp = Date(timeIntervalSince1970: 1_000)
        let queue = ContinuationQueue(read: { states.read($0.id) }, now: { stamp }, interval: .milliseconds(5))
        let a = try session(.codex, root), b = try session(.claude, root)
        var log: [String] = []

        func wait(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
            precondition(condition(), "timed out")
        }
        func polls(_ session: LocalSession, _ count: Int) {
            let target = states.count(session.id) + count
            wait { states.count(session.id) >= target }
        }
        func start(_ session: LocalSession, _ label: String, destination: Client? = nil,
                   action: @escaping @MainActor () async throws -> Void = {}) -> Outcome {
            let outcome = Outcome()
            Task { @MainActor in
                do {
                    try await queue.request(session, destination: destination) { log.append(label); try await action() }
                } catch { outcome.error = error }
                outcome.done = true
            }
            return outcome
        }

        for state in [SessionActivity.idle, .unknown] {
            states[a.id] = state
            let now = start(a, "now")
            wait { now.done }
            precondition(now.error == nil && queue.pending.isEmpty)
        }
        precondition(log == ["now", "now"])

        // Pending, survives refresh, ignores one idle gap, then runs by itself.
        log = []
        states[a.id] = .running
        let held = start(a, "held", destination: .claude)
        wait { queue.pending[a.id] != nil }
        precondition(queue.pending[a.id] == .init(id: a.id, destination: .claude, requested: stamp))
        var refreshed = false
        Task { @MainActor in await queue.refresh([b]); refreshed = true }
        wait { refreshed }
        precondition(queue.pending[a.id] != nil && queue.activity[b.id] == .unknown)
        states[a.id] = .idle
        polls(a, 1)
        states[a.id] = .running
        polls(a, 4)
        precondition(log.isEmpty && !held.done)
        states[a.id] = .idle
        wait { held.done }
        precondition(held.error == nil && log == ["held"] && queue.pending.isEmpty)
        refreshed = false
        Task { @MainActor in await queue.refresh([b]); refreshed = true }
        wait { refreshed }
        precondition(queue.activity[a.id] == nil, "stale key")

        // Cancel, then replace.
        log = []
        states[a.id] = .running
        let cancelled = start(a, "cancelled")
        wait { queue.pending[a.id] != nil }
        queue.cancel(a.id)
        wait { cancelled.done }
        precondition(cancelled.error is CancellationError && queue.pending.isEmpty)
        let first = start(a, "first")
        wait { queue.pending[a.id] != nil }
        let second = start(a, "second", destination: .codex)
        wait { first.done && queue.pending[a.id]?.destination == .codex }
        precondition(first.error is CancellationError)
        states[a.id] = .idle
        wait { second.done }
        precondition(second.error == nil && log == ["second"])

        // Evidence disappears: fail, don't run.
        log = []
        states[a.id] = .running
        let lost = start(a, "lost")
        wait { queue.pending[a.id] != nil }
        states[a.id] = .unknown
        wait { lost.done }
        precondition(lost.error is DesktopFailure && log.isEmpty && queue.pending.isEmpty)

        // Ready together: one after another, and a failure doesn't stop the next.
        states[a.id] = .running
        states[b.id] = .running
        var active = 0, most = 0
        func slow(fail: Bool) -> @MainActor () async throws -> Void {
            {
                active += 1
                most = max(most, active)
                try await Task.sleep(for: .milliseconds(30))
                active -= 1
                if fail { throw DesktopFailure("boom") }
            }
        }
        let failing = start(a, "a", action: slow(fail: true))
        let following = start(b, "b", action: slow(fail: false))
        wait { queue.pending.count == 2 }
        states[a.id] = .idle
        states[b.id] = .idle
        wait { failing.done && following.done }
        precondition(most == 1 && Set(log) == ["a", "b"] && queue.pending.isEmpty)
        precondition(failing.error?.localizedDescription == "boom" && following.error == nil)
    }
}
