import Foundation

enum CompressedTests {
    // A Codex home whose compressed rollouts hold arbitrary bytes: only the server can read the real ones.
    private struct Fixture {
        let home: SessionHome
        let work: URL

        init(at root: URL) throws {
            home = SessionHome(client: .codex, directory: root.appendingPathComponent("codex"), label: "Test")
            work = root.appendingPathComponent("work")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: home.directory, withIntermediateDirectories: true)
        }

        @discardableResult
        func compressed(_ id: UUID, folder: String = "sessions/one", updated: Date = Date()) throws -> URL {
            try write(Data([0x28, 0xB5, 0x2F, 0xFD]), to: "\(folder)/rollout-2026-01-01T00-00-00-\(id.uuidString.lowercased()).jsonl.zst",
                      updated: updated)
        }

        @discardableResult
        func live(_ id: UUID) throws -> URL {
            let header: [String:Any] = ["type":"session_meta", "payload":["id":id.uuidString, "cwd":work.path]]
            return try write(JSONSerialization.data(withJSONObject: header) + Data([10]),
                             to: "sessions/two/rollout-2026-01-01T00-00-00-\(id.uuidString.lowercased()).jsonl")
        }

        @discardableResult
        func write(_ data: Data, to path: String, updated: Date = Date()) throws -> URL {
            let file = home.directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
            try FileManager.default.setAttributes([.modificationDate:updated], ofItemAtPath: file.path)
            return file
        }

        func thread(_ id: UUID, name: String? = nil, preview: String? = "Fix it", cwd: String? = nil) -> CodexThread {
            CodexThread(id: id, cwd: cwd ?? work.path, name: name, preview: preview)
        }

        func scan(titles: Bool = true, _ threads: @escaping () throws -> [CodexThread]) -> SessionDiscovery.Result {
            SessionDiscovery.scan(homes: [home], includeTitles: titles, threads: { _ in try threads() })
        }
    }

    private struct Offline: Error {}

    // precondition cannot evaluate a condition that throws.
    private static func check(_ condition: @autoclosure () throws -> Bool, _ message: String = "", line: UInt = #line) rethrows {
        let passed = try condition()
        precondition(passed, message, line: line)
    }

    static func run(at root: URL) throws {
        try listsWhatCodexLists(at: root.appendingPathComponent("listed"))
        try prefersOneFilePerSession(at: root.appendingPathComponent("copies"))
        try survivesAndCachesLookups(at: root.appendingPathComponent("lookup"))
        try readsServerReplies()
        try handsOffAndValidates(at: root.appendingPathComponent("handoff"))
        print("Compressed Codex listing, caching, server replies, handoff, activity and validation passed")
    }

    private static func listsWhatCodexLists(at root: URL) throws {
        let fixture = try Fixture(at: root)
        let named = UUID(), indexed = UUID(), unlisted = UUID(), relative = UUID(), nul = UUID(), linked = UUID()
        let updated = Date(timeIntervalSince1970: 1_700_000_000), task = UUID()
        let file = try fixture.compressed(named, updated: updated)
        try fixture.compressed(indexed, folder: "archived_sessions", updated: updated.addingTimeInterval(-60))
        for id in [unlisted, relative, nul] { try fixture.compressed(id) }
        let target = try fixture.write(Data([1]), to: "elsewhere")
        try FileManager.default.createSymbolicLink(
            at: file.deletingLastPathComponent().appendingPathComponent("rollout-2026-\(linked).jsonl.zst"), withDestinationURL: target)
        try fixture.write(JSONSerialization.data(withJSONObject: ["id":indexed.uuidString, "thread_name":"Indexed title"]),
                          to: "session_index.jsonl")
        let threads = [fixture.thread(named, name: "  Server\n name ", preview: "Start\n\n" + TaskStore.marker(task)),
                       fixture.thread(indexed, name: "Ignored"), fixture.thread(relative, cwd: "work"),
                       fixture.thread(nul, cwd: "/a\0b"), fixture.thread(linked), fixture.thread(UUID())]

        var asked: [URL] = []
        let result = SessionDiscovery.scan(homes: [fixture.home], includeTitles: true, threads: { asked.append($0); return threads })
        precondition(asked == [fixture.home.directory])
        precondition(result.sessions.map(\.uuid) == [named, indexed], "listed sessions, latest first")
        precondition(result.sessions.map(\.title) == ["Server name", "Indexed title"])
        precondition(!result.compressedUnreadable && result.unreadableStores == 0)
        let session = result.sessions[0]
        precondition(session.compressed && !session.ambiguous && session.updated == updated && session.handoffTask == task)
        precondition(session.file.lastPathComponent == file.lastPathComponent)
        precondition(session.workspace.path == fixture.work.path)
        precondition(result.sessions[1].handoffTask == nil)

        let hidden = fixture.scan(titles: false) { threads }.sessions
        precondition(hidden.map(\.uuid) == [named, indexed] && hidden.allSatisfy { $0.title == nil })
    }

    private static func prefersOneFilePerSession(at root: URL) throws {
        let fixture = try Fixture(at: root)
        let id = UUID()
        try fixture.live(id)
        var calls = 0
        let plain = fixture.scan { calls += 1; return [] }
        precondition(calls == 0 && plain.sessions.map(\.uuid) == [id] && !plain.sessions[0].compressed)

        try fixture.compressed(id)
        let both = fixture.scan { [fixture.thread(id)] }.sessions
        precondition(both.count == 1 && !both[0].compressed && !both[0].ambiguous)

        let twice = UUID()
        try fixture.compressed(twice, updated: Date(timeIntervalSince1970: 100))
        let newest = try fixture.compressed(twice, folder: "archived_sessions", updated: Date(timeIntervalSince1970: 200))
        let copies = fixture.scan { [fixture.thread(twice)] }.sessions.filter { $0.uuid == twice }
        precondition(copies.count == 1 && !copies[0].ambiguous && copies[0].updated == Date(timeIntervalSince1970: 200))
        precondition(copies[0].file.path.hasSuffix("archived_sessions/" + newest.lastPathComponent))
    }

    private static func survivesAndCachesLookups(at root: URL) throws {
        let fixture = try Fixture(at: root)
        let id = UUID(), current = UUID(), later = UUID()
        try fixture.compressed(id)
        try fixture.live(current)
        var calls = 0
        let failed = fixture.scan { calls += 1; throw Offline() }
        precondition(failed.compressedUnreadable && failed.sessions.map(\.uuid) == [current] && failed.unreadableStores == 0)

        let listed = { calls += 1; return [fixture.thread(id), fixture.thread(later)] }
        let first = fixture.scan(listed)
        precondition(calls == 2 && !first.compressedUnreadable && Set(first.sessions.map(\.uuid)) == [current, id],
                     "a failure is not cached")
        let cached = fixture.scan(listed)
        precondition(calls == 2 && Set(cached.sessions.map(\.uuid)) == [current, id])
        try fixture.compressed(later)
        let refreshed = fixture.scan(listed)
        precondition(calls == 3 && Set(refreshed.sessions.map(\.uuid)) == [current, id, later])
    }

    private static func turn(_ id: String, _ user: String, _ answer: String) -> [String:Any] {
        ["id":id, "items":[["type":"userMessage", "content":[["type":"text", "text":user]]],
                           ["type":"reasoning", "text":"hidden"],
                           ["type":"agentMessage", "text":answer]]]
    }

    // Answers thread/turns/list the way the server does.
    private static func server(_ turns: [[String:Any]]) -> CompressedSessions.Request {
        { method, params in
            precondition(method == "thread/turns/list" && params["itemsView"] as? String == "summary")
            let limit = params["limit"] as! Int
            let ascending = params["sortDirection"] as? String == "asc"
            return ["data":Array((ascending ? turns : turns.reversed()).prefix(limit))]
        }
    }

    private static func readsServerReplies() throws {
        let one = UUID(), two = UUID(), three = UUID(), id = UUID()
        var requests: [String] = []
        let threads = try CompressedSessions.threads { method, params in
            precondition(method == "thread/list" && params["limit"] as? Int == 100)
            let archived = params["archived"] as! Bool, cursor = params["cursor"] as? String
            requests.append("\(archived) \(cursor ?? "-")")
            let row: (UUID) -> [String:Any] = { ["id":$0.uuidString.lowercased(), "cwd":"/w", "name":NSNull(), "preview":"Hi"] }
            if archived { return ["data":[row(three)], "nextCursor":NSNull()] }
            if cursor == nil { return ["data":[row(one), ["id":"not-a-uuid", "cwd":"/w"]], "nextCursor":"next"] }
            return ["data":[row(two)]]
        }
        precondition(requests == ["false -", "false next", "true -"])
        precondition(threads.map(\.id) == [one, two, three])
        precondition(threads[0].cwd == "/w" && threads[0].name == nil && threads[0].preview == "Hi")
        check((try? CompressedSessions.threads { _, _ in [:] }) == nil, "an unexpected reply is a failure")

        let turns = (1...3).map { turn("\($0)", "ask \($0)", "answer \($0)") }
        let messages = try CompressedSessions.messages(thread: id, server(turns))
        precondition(messages.map(\.text) == ["ask 1", "answer 1", "ask 2", "answer 2", "ask 3", "answer 3"],
                     "the first turn is not counted twice")
        precondition(messages.map(\.role) == ["user", "assistant", "user", "assistant", "user", "assistant"])
        _ = try CompressedSessions.messages(thread: id) { _, params in
            precondition(params["threadId"] as? String == id.uuidString.lowercased())
            return ["data":[]]
        }
    }

    private static func handsOffAndValidates(at root: URL) throws {
        let fixture = try Fixture(at: root)
        let id = UUID()
        let file = try fixture.compressed(id)
        let session = fixture.scan { [fixture.thread(id)] }.sessions[0]

        var turns = [turn("1", "<system-reminder>noise</system-reminder>Initial goal", "Early answer")]
        turns += (2...20).map { turn("\($0)", "ask \($0)", "answer \($0)") }
        let link = try SessionDiscovery.handoffLink(for: session, to: .claude) {
            try CompressedSessions.messages(thread: $0.uuid, server(turns))
        }
        let prompt = URLComponents(url: link, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "q" }!.value!
        let parsed = HandoffPrompt(parsing: prompt)!
        precondition(parsed.request == "Initial goal")
        precondition(parsed.messages.map(\.text) == ["Early answer\n\n[…]"] + (9...20).flatMap { ["ask \($0)", "answer \($0)"] },
                     "Turns that were not read are marked.")

        precondition(SessionActivity.read(session, claudeDefault: root, now: Date(), codexAlive: { true }) == .idle)

        try session.validateForContinuation()
        try FileManager.default.removeItem(at: file)
        check((try? session.validateForContinuation()) == nil, "a vanished rollout fails")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: fixture.work)
        check((try? session.validateForContinuation()) == nil, "a replaced rollout fails")
        check((try? SessionDiscovery.handoffLink(for: session, to: .claude) { _ in [("user", "x")] }) == nil)
    }
}
