import AppKit

struct Limit: Codable {
    let used: Int
    let reset: Date?

    let inactive: Bool

    init?(_ percent: Int?, reset: Date? = nil, inactive: Bool = false) {
        self.inactive = inactive
        guard let percent, (0...100).contains(percent) else { return nil }
        used = percent
        self.reset = reset
    }

    func countdown(at now: Date) -> String {
        guard let reset else { return "Reset unavailable" }
        let minutes = Int(ceil(reset.timeIntervalSince(now) / 60))
        if minutes <= 0 { return "Refresh due" }
        if minutes >= 1440 { return "\(minutes / 1440)d \(minutes / 60 % 24)h" }
        if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes)m"
    }
}

struct Usage {
    var email: String?
    var plan: String?
    var short: Limit?
    var weekly: Limit?
    var sampled: Date?
    var scope: String?
    var signedOut = false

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
        guard let history = try? decoder.decode(History.self, from: Data(contentsOf: folder.appendingPathComponent("plan-usage-history.json"))),
              let sample = history.samples.last(where: { $0.org == config.lastActiveOrgUuid })
        else { return result }
        result.sampled = Date(timeIntervalSince1970: sample.t / 1000)
        result.short = Limit(sample.u["fh"])
        result.weekly = Limit(sample.u["sd"])
        return result
    }

    // Use the app server shipped with this Desktop installation and the same
    // profile root used to launch it. Never fall back to another installation.
    static func codex(root: URL, app: URL) -> Usage {
        let process = Process()
        process.executableURL = app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        process.arguments = ["app-server"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        for key in ["OPENAI_API_KEY","CODEX_API_KEY","CODEX_ACCESS_TOKEN","OPENAI_BASE_URL"] {
            env.removeValue(forKey: key)
        }
        env["CODEX_HOME"] = root.path
        process.environment = env
        let output = Pipe(), input = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = input
        var result = Usage()
        do {
            try process.run()
            defer { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                if process.isRunning { process.terminate() }
            }
            let requests = [
                #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"switchin","version":"1"}}}"#,
                #"{"id":2,"method":"account/read","params":{"refreshToken":false}}"#,
                #"{"id":3,"method":"account/rateLimits/read","params":{}}"#
            ]
            var buffer = Data()
            for (index, request) in requests.enumerated() {
                try input.fileHandleForWriting.write(contentsOf: Data((request + "\n").utf8))
                while true {
                    if let newline = buffer.firstIndex(of: 10) {
                        let line = buffer.prefix(upTo: newline)
                        buffer.removeSubrange(...newline)
                        guard let message = try JSONSerialization.jsonObject(with: line) as? [String:Any],
                              message["id"] as? Int == index + 1 else { continue }
                        guard let payload = message["result"] as? [String:Any] else { return result }
                        if index == 1 {
                            if payload["account"] is NSNull { return Usage(signedOut: true) }
                            guard let account = payload["account"] as? [String:Any] else { return result }
                            result.email = account["email"] as? String
                            result.plan = account["planType"] as? String
                        }
                        if let limits = payload["rateLimits"] as? [String:Any] {
                            result.updateCodex(limits)
                        }
                        break
                    }
                    let data = output.fileHandleForReading.availableData
                    guard !data.isEmpty else { return result }
                    buffer.append(data)
                }
            }
        } catch { return result }
        return result
    }
}
