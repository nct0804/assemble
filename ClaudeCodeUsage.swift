import Foundation

// Claude Desktop records usage only while its own menu is in use, so its history can be a day old. Claude Code keeps
// the latest usage of the account it is signed in to, and its /usage command updates that without calling a model.
struct ClaudeCodeUsage {
    let scope: String
    let reading: ClaudeReading

    static let standardFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")

    private struct Config: Decodable {
        struct Account: Decodable {
            let accountUuid: String
            let organizationUuid: String
            let organizationType: String?

            // Free accounts have their own status and no usage windows, so they are left to the Desktop reading.
            var plan: String? {
                ["claude_pro": "Pro", "claude_max": "Max", "claude_team": "Team", "claude_enterprise": "Enterprise"][organizationType ?? ""]
            }
        }
        struct Cache: Decodable {
            struct Windows: Decodable {
                struct Window: Decodable {
                    let utilization: Double?
                    let resets_at: String?
                }
                let five_hour: Window?
                let seven_day: Window?
            }
            let accountUuid: String
            let fetchedAtMs: Double
            let utilization: Windows
        }
        let oauthAccount: Account
        let cachedUsageUtilization: Cache?

        var scope: String { oauthAccount.accountUuid + "." + oauthAccount.organizationUuid }

        init?(_ file: URL) {
            guard let data = try? Data(contentsOf: file), let config = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
            self = config
        }
    }

    static func read(_ file: URL = standardFile) -> ClaudeCodeUsage? {
        // Another account may have signed in since the usage was stored.
        guard let config = Config(file), let cache = config.cachedUsageUtilization,
              cache.accountUuid == config.oauthAccount.accountUuid else { return nil }
        func limit(_ window: Config.Cache.Windows.Window?) -> Limit? {
            guard let used = window?.utilization, (0...100).contains(used) else { return nil }
            let reset = window?.resets_at.flatMap(date)
            return Limit(Int(used.rounded()), reset: reset, inactive: used == 0 && reset == nil)
        }
        let short = limit(cache.utilization.five_hour), weekly = limit(cache.utilization.seven_day)
        guard short != nil || weekly != nil else { return nil }
        return ClaudeCodeUsage(scope: config.scope, reading: ClaudeReading(
            plan: config.oauthAccount.plan, short: short, weekly: weekly, sampled: Date(timeIntervalSince1970: cache.fetchedAtMs / 1000)))
    }

    // Asks only when Claude Code is signed in to one of these accounts. Waits for the command to end.
    static func refresh(for scopes: Set<String>, executable: URL? = ClaudeImport.executable(),
                        file: URL = standardFile) -> ClaudeCodeUsage? {
        guard let executable, let config = Config(file), scopes.contains(config.scope) else { return nil }
        _ = try? ClaudeImport.launch(executable, ["--no-session-persistence", "/usage"],
                                     in: FileManager.default.temporaryDirectory, timeout: 15)
        return read(file)
    }

    private static func date(_ text: String) -> Date? {
        let format = ISO8601DateFormatter()
        if let date = format.date(from: text) { return date }
        format.formatOptions.insert(.withFractionalSeconds)
        return format.date(from: text)
    }
}

extension ClaudeSync {
    static func save(_ usage: ClaudeCodeUsage, for id: String) {
        let key = key(id, usage.scope)
        var saved = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ClaudeReading.self, from: $0) }
            ?? ClaudeReading()
        guard (usage.reading.sampled ?? .distantPast) > (saved.sampled ?? .distantPast) else { return }
        saved.include(usage.reading)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
