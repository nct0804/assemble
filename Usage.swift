import AppKit

struct Limit: Codable, Equatable {
    let used: Int
    let reset: Date?

    // A display hint only. Estimates never expire a reading or trigger reminders.
    var estimatedReset: Date?
    let inactive: Bool

    init?(_ percent: Int?, reset: Date? = nil, inactive: Bool = false) {
        self.inactive = inactive
        guard let percent, (0...100).contains(percent) else { return nil }
        used = percent
        self.reset = reset
    }
}

// Poll file metadata so atomic replacements, missing folders and new profiles
// work without keeping file descriptors open. Never touch Claude's UI here.
struct ClaudeUsageMonitor {
    private struct Stamp: Equatable {
        let modified: Date?
        let inode: UInt64?
        let size: UInt64?

        init(_ file: URL) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            modified = attributes?[.modificationDate] as? Date
            inode = attributes?[.systemFileNumber] as? UInt64
            size = attributes?[.size] as? UInt64
        }
    }

    private var stamps: [URL: [Stamp]] = [:]

    mutating func changedFolders(_ folders: [URL]) -> [URL] {
        stamps = stamps.filter { folders.contains($0.key) }
        return folders.filter { folder in
            let current = ["config.json", "plan-usage-history.json"].map { Stamp(folder.appendingPathComponent($0)) }
            return stamps.updateValue(current, forKey: folder) != current
        }
    }
}

struct Usage: Equatable {
    var displayName: String?
    var freeStatus: ClaudeFreeStatus?
    var email: String?
    var plan: String?
    var short: Limit?
    var weekly: Limit?
    var sampled: Date?
    var scope: String?
    var signedOut = false
    var codexIdentity: CodexIdentity?
    // Codex only. Claude reports neither.
    var paidUntil: Date?
    var resetsLeft: Int?

    var isFreePlan: Bool { plan?.lowercased() == "free" }

    var planName: String? {
        guard let plan = plan?.lowercased(), plan != "unknown" else { return nil }
        if let name = ["prolite": "Pro Lite", "promax": "Pro Max"][plan] { return name }
        // Codex has internal names such as enterprise_cbp_usage_based.
        for family in ["business", "enterprise", "edu"] where plan.contains(family) { return family.capitalized }
        return plan.contains("_") ? nil : plan.capitalized
    }

    mutating func updateCodex(_ limits: [String:Any]) {
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String:Any] else { continue }
            let reset = (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))
            let limit = Limit(window["usedPercent"] as? Int, reset: reset)
            switch window["windowDurationMins"] as? Int {
            case 300: short = limit
            case 10080: weekly = limit
            default: continue
            }
        }
        sampled = Date()
    }

    static func claude(at folder: URL) -> Usage {
        struct Config: Decodable {
            let lastActiveOrgUuid: String
            let lastKnownAccountUuid: String
        }
        struct History: Decodable {
            struct Sample: Decodable {
                let t: Double
                let org: String
                let u: [String:Int]
            }
            let samples: [Sample]
        }
        let decoder = JSONDecoder()
        guard let config = try? decoder.decode(Config.self, from: Data(contentsOf: folder.appendingPathComponent("config.json")))
        else { return Usage() }
        var result = Usage(scope: config.lastKnownAccountUuid + "." + config.lastActiveOrgUuid)
        guard let history = try? decoder.decode(History.self, from: Data(contentsOf: folder.appendingPathComponent("plan-usage-history.json")))
        else { return result }
        let samples = history.samples.filter { $0.org == config.lastActiveOrgUuid && $0.t > 0 }
            .sorted { $0.t < $1.t }
        guard let sample = samples.last else { return result }
        result.sampled = Date(timeIntervalSince1970: sample.t / 1000)

        func window(_ key: String, duration: TimeInterval) -> Limit? {
            guard var limit = Limit(sample.u[key]), limit.used > 0 else { return Limit(sample.u[key]) }
            // Only infer a start from a tightly bracketed transition. Long gaps
            // and decreases can conceal a reset or several different windows.
            var next = sample
            for previous in samples.dropLast().reversed() {
                let gap = (next.t - previous.t) / 1000
                guard gap > 0, gap <= 30 * 60, let earlier = Limit(previous.u[key]),
                      let later = next.u[key], earlier.used <= later else { break }
                if earlier.used == 0 {
                    let start = Date(timeIntervalSince1970: previous.t / 1000 + gap / 2)
                    let estimate = start.addingTimeInterval(duration)
                    if estimate.timeIntervalSince1970 > sample.t / 1000 { limit.estimatedReset = estimate }
                    break
                }
                next = previous
            }
            return limit
        }
        result.short = window("fh", duration: UsageWindow.short.duration)
        result.weekly = window("sd", duration: UsageWindow.weekly.duration)
        return result
    }

    static func codex(root: URL, app: URL, skipLimitsFor active: CodexIdentity? = nil) -> Usage {
        var result = Usage()
        do {
            let server = CodexServer(root: root, app: app)
            defer { server.stop() }
            try server.start(timeout: 15)
            let reading = try server.identity(home: root)
            guard let identity = reading.identity else { return Usage(signedOut: true) }
            result.codexIdentity = identity
            result.email = identity.email
            result.plan = reading.plan
            result.paidUntil = reading.paidUntil
            if identity == active { return result }
            let usage = try server.request("account/rateLimits/read")
            if let limits = usage["rateLimits"] as? [String:Any] { result.updateCodex(limits) }
            result.resetsLeft = (usage["rateLimitResetCredits"] as? [String:Any])?["availableCount"] as? Int
        } catch { return result }
        return result
    }
}

enum UsageWindow: String, CaseIterable {
    case short, weekly

    var title: String { self == .short ? "Five-hour" : "Weekly" }
    var abbreviation: String { self == .short ? "5h" : "7d" }
    var duration: TimeInterval { self == .short ? 5 * 3600 : 7 * 86400 }

    func averageRemaining(in snapshots: [Usage], at now: Date) -> Double? {
        let readings = snapshots.compactMap { snapshot -> Int? in
            guard !snapshot.signedOut, let limit = self == .short ? snapshot.short : snapshot.weekly,
                  let expires = limit.reset ?? snapshot.sampled?.addingTimeInterval(duration), expires > now
            else { return nil }
            return 100 - limit.used
        }
        guard !readings.isEmpty else { return nil }
        return Double(readings.reduce(0, +)) / Double(readings.count)
    }
}

enum LowUsageReminder {
    static let threshold = 20

    static func isLow(_ remaining: Double) -> Bool {
        remaining <= Double(threshold)
    }
}

// One bundled app-server per operation. Only the server handles OAuth state,
// the loopback callback and credential storage in its own CODEX_HOME.
final class CodexServer {
    private let process: Process
    private let output = Pipe(), input = Pipe()
    private var buffer = Data()
    private var sequence = 0
    // Notifications that arrived while waiting for a reply.
    private var notifications: [[String:Any]] = []

    // A separate home folder limits what the server finds outside CODEX_HOME, such as Claude transcripts to import.
    init(root: URL, app: URL, home: URL? = nil, process: Process = Process()) {
        self.process = process
        process.executableURL = app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        process.arguments = ["app-server"]
        process.currentDirectoryURL = home ?? FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        for key in ["OPENAI_API_KEY","CODEX_API_KEY","CODEX_ACCESS_TOKEN","OPENAI_BASE_URL"] {
            env.removeValue(forKey: key)
        }
        env["CODEX_HOME"] = root.path
        if let home { env["HOME"] = home.path }
        env.removeValue(forKey: "CODEX_SQLITE_HOME")
        process.environment = env
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = input
    }

    func identity(home: URL) throws -> (identity: CodexIdentity?, plan: String?, paidUntil: Date?) {
        let payload = try request("account/read", params: ["refreshToken": false])
        if payload["account"] is NSNull { return (nil, nil, nil) }
        guard let account = payload["account"] as? [String:Any],
              let email = account["email"] as? String, !email.isEmpty,
              let data = try CodexSwitch.login(at: home) else {
            throw DesktopFailure("Codex couldn’t confirm a file-based ChatGPT account.")
        }
        let workspace = try CodexSwitch.workspaceID(data)
        let routing = payload["workspaceRouting"] as? [String:Any]
        let ids = [account["accountId"], account["accountID"], account["chatgptAccountId"],
                   routing?["chatgptAccountId"]].compactMap { $0 as? String }
        guard ids.allSatisfy({ $0 == workspace }) else {
            throw DesktopFailure("Codex returned a different workspace. Refresh and retry.")
        }
        return (CodexIdentity(email: email, workspace: workspace), account["planType"] as? String, CodexSwitch.paidUntil(data))
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    func start(timeout: TimeInterval) throws {
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
        _ = try request("initialize", params: ["clientInfo": ["name": "contextcrew", "version": "1"]])
        try send(["method": "initialized"])
    }

    private func send(_ message: [String:Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    private func receive() throws -> [String:Any] {
        while buffer.firstIndex(of: 10) == nil {
            let data = output.fileHandleForReading.availableData
            guard !data.isEmpty, buffer.count + data.count <= 4_194_304 else {
                throw DesktopFailure("Codex stopped responding. Try again.")
            }
            buffer.append(data)
        }
        let line = buffer.prefix { $0 != 10 }
        buffer.removeFirst(line.count + 1)
        guard let message = try JSONSerialization.jsonObject(with: line) as? [String:Any]
        else { throw DesktopFailure("Unexpected Codex response.") }
        return message
    }

    func request(_ method: String, params: [String:Any] = [:]) throws -> [String:Any] {
        sequence += 1
        try send(["id": sequence, "method": method, "params": params])
        while true {
            let message = try receive()
            if message["id"] == nil, message["method"] != nil, notifications.count < 100 { notifications.append(message) }
            guard message["id"] as? Int == sequence else { continue }
            guard let result = message["result"] as? [String:Any] else {
                throw DesktopFailure("Codex couldn’t complete the request. Check for another sign-in and retry.")
            }
            return result
        }
    }

    func notification(_ method: String) throws -> [String:Any] {
        if let index = notifications.firstIndex(where: { $0["method"] as? String == method }) {
            return notifications.remove(at: index)
        }
        while true {
            let message = try receive()
            if message["method"] as? String == method { return message }
        }
    }

    static func loginURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https",
              let host = url.host, ["auth.openai.com", "chatgpt.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        return url
    }

    static func completion(_ message: [String:Any], loginID: String) -> Bool? {
        guard message["method"] as? String == "account/login/completed",
              let params = message["params"] as? [String:Any],
              params["loginId"] as? String == loginID else { return nil }
        return params["success"] as? Bool ?? false
    }

    func signIn(open: (URL) -> Bool) throws {
        try start(timeout: 300)
        let current = try request("account/read", params: ["refreshToken": false])
        guard current["account"] is NSNull else {
            throw DesktopFailure("This Codex folder is already signed in. Existing sign-in preserved.")
        }
        let result = try request("account/login/start", params: ["type": "chatgpt"])
        guard result["type"] as? String == "chatgpt",
              let id = result["loginId"] as? String, !id.isEmpty,
              let address = result["authUrl"] as? String, let url = Self.loginURL(address) else {
            throw DesktopFailure("Codex did not return a trusted browser sign-in link.")
        }
        guard open(url) else {
            throw DesktopFailure("Couldn’t open the default browser.")
        }
        while true {
            guard let success = Self.completion(try receive(), loginID: id) else { continue }
            guard success else { throw DesktopFailure("Codex sign-in was cancelled or expired.") }
            return
        }
    }
}
