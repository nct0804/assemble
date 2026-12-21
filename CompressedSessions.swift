import AppKit

struct CodexThread {
    let id: UUID
    let cwd: String
    let name: String?
    let preview: String?
}

// Codex compresses old rollouts with zstd, which macOS can't decode, so Codex's own local server reads them.
enum CompressedSessions {
    typealias Request = (String, [String:Any]) throws -> [String:Any]

    // The Sessions tab rescans every 30 seconds, so an unchanged store must not start Codex again.
    final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [URL: (files: Set<String>, threads: [CodexThread])] = [:]

        func threads(home: URL, files: Set<String>, load: (URL) throws -> [CodexThread]) rethrows -> [CodexThread] {
            if let entry = lock.withLock({ entries[home] }), entry.files == files { return entry.threads }
            let threads = try load(home)
            lock.withLock { entries[home] = (files, threads) }
            return threads
        }
    }
    static let cache = Cache()

    static func threads(home: URL) throws -> [CodexThread] {
        try withServer(home) { try threads($0) }
    }

    static func messages(for session: LocalSession) throws -> [(role: String, text: String)] {
        try withServer(session.home.directory) { try messages(thread: session.uuid, $0) }
    }

    // The server lists only sessions the user worked in directly unless asked for other sources.
    static func threads(_ request: Request) throws -> [CodexThread] {
        var threads: [CodexThread] = []
        for archived in [false, true] {
            var cursor: String?
            repeat {
                var params: [String:Any] = ["limit": 100, "archived": archived]
                params["cursor"] = cursor
                let reply = try request("thread/list", params)
                threads += try rows(reply).compactMap { row in
                    guard let id = (row["id"] as? String).flatMap(UUID.init(uuidString:)),
                          let cwd = row["cwd"] as? String else { return nil }
                    return CodexThread(id: id, cwd: cwd, name: row["name"] as? String, preview: row["preview"] as? String)
                }
                cursor = reply["nextCursor"] as? String
            } while cursor != nil
        }
        return threads
    }

    // The first turn holds the initial request. thread/read would return every turn and can exceed the reply limit.
    static func messages(thread: UUID, _ request: Request) throws -> [(role: String, text: String)] {
        func page(_ direction: String, _ limit: Int) throws -> [[String:Any]] {
            try rows(request("thread/turns/list", ["threadId": thread.uuidString.lowercased(), "limit": limit,
                                                   "sortDirection": direction, "itemsView": "summary"]))
        }
        func messages(_ turns: [[String:Any]]) -> [(role: String, text: String)] {
            turns.flatMap { $0["items"] as? [[String:Any]] ?? [] }.compactMap { item in
                switch item["type"] as? String {
                case "userMessage": return SessionDiscovery.message("user", item["content"])
                case "agentMessage": return SessionDiscovery.message("assistant", item["text"])
                default: return nil
                }
            }
        }
        let first = try page("asc", 1)
        let latest = try Array(page("desc", 12).reversed())
        let known = Set(latest.compactMap { $0["id"] as? String })
        guard let start = first.first, !known.contains(start["id"] as? String ?? "") else { return messages(latest) }
        var opening = messages(first)
        if let last = opening.indices.last { opening[last].text = HandoffPrompt.markingGap(after: opening[last].text) }
        return opening + messages(latest)
    }

    private static func rows(_ reply: [String:Any]) throws -> [[String:Any]] {
        guard let rows = reply["data"] as? [[String:Any]] else { throw DesktopFailure("Unexpected Codex response.") }
        return rows
    }

    private static func withServer<T>(_ home: URL, _ body: (Request) throws -> T) throws -> T {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID) else {
            throw DesktopFailure("Install Codex Desktop to read older Codex sessions.")
        }
        let server = CodexServer(root: home, app: app)
        defer { server.stop() }
        try server.start(timeout: 30)
        return try body { try server.request($0, params: $1) }
    }
}
