import AppKit

@main
struct DesktopTests {
    static func main() {
        let root = URL(fileURLWithPath: "/private/tmp/Switchin test " + UUID().uuidString)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                 attributes: [.posixPermissions: 0o700])
        let now = Date(timeIntervalSince1970: 10000)
        precondition(Limit(101) == nil && Limit(-1) == nil)
        precondition(Limit(0, reset: now)?.countdown(at: now) == "Refresh due")
        precondition(Limit(80, reset: now.addingTimeInterval(3660))?.countdown(at: now) == "1h 1m")
        precondition(Limit(5, reset: now.addingTimeInterval(86400))?.countdown(at: now) == "1d 0h")
        var snapshot = Usage()
        snapshot.updateCodex(["primary": ["usedPercent": 32, "windowDurationMins": 10080],
                              "secondary": ["usedPercent": 81, "windowDurationMins": 300]])
        precondition(snapshot.short?.used == 81 && snapshot.weekly?.used == 32)
        try! Data(#"{"lastActiveOrgUuid":"A","lastKnownAccountUuid":"X"}"#.utf8)
            .write(to: root.appendingPathComponent("config.json"))
        try! Data(#"{"samples":[{"org":"A","t":5000,"u":{"fh":15}},{"org":"B","t":6000,"u":{"sd":90}}]}"#.utf8)
            .write(to: root.appendingPathComponent("plan-usage-history.json"))
        let claude = Usage.claude(at: root)
        precondition(claude.short?.used == 15 && claude.weekly == nil)
        let labels = ["Plan usage limits Pro", "Current session", "Starts with your first message",
                      "0% used", "Weekly limits", "All models", "Resets Wed 3:00 AM", "100% used",
                      "Limit resets", "Usage credits", "Resets Fri, Jan 1, 1:00 AM GMT+1", "114% used"]
        let reading = ClaudeReading.parse(labels, now: now)
        precondition(reading?.short?.inactive == true && reading?.short?.reset == nil)
        precondition(reading?.weekly?.used == 100)
        let reset = reading!.weekly!.reset!
        precondition(Calendar.current.component(.weekday, from: reset) == 4)
        precondition(Calendar.current.component(.hour, from: reset) == 3)
        precondition(ClaudeReading.reset("Resets in 2 hr 30 min", now: now) == now.addingTimeInterval(9000))
        precondition(ClaudeReading.reset("Resets in 1h 2m", now: now) == now.addingTimeInterval(3720))
        precondition(ClaudeReading.parse(["Usage credits", "90% used"], now: now) == nil)
        var newer = Usage(short: Limit(24), weekly: Limit(1), sampled: reset.addingTimeInterval(1))
        reading?.apply(to: &newer)
        precondition(newer.short?.used == 24 && newer.short?.inactive == false && newer.weekly?.reset == nil)
        var failed = false
        _ = NSApplication.shared
        for client in Client.allCases {
            let profile = Profile(id: UUID(), client: client)
            let target = DesktopTarget(client: client, directory: profile.directory)
            precondition(target.environment[client.configKey] == profile.directory.path)
            precondition(target.environment[client.dataKey] == target.data.path)
            guard CommandLine.arguments.contains("--live") else { continue }
            let original = NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID)
            var seen = [String:NSRunningApplication]()
            for key in ["A","B","A"] {
                let t = DesktopTarget(client: client, directory: root.appendingPathComponent(client.rawValue + key))
                var outcome: Result<NSRunningApplication, Error>?
                t.open { outcome = $0 }
                let end = Date().addingTimeInterval(35)
                while outcome == nil && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                do {
                    guard let outcome else { throw DesktopFailure("timeout") }
                    let app = try outcome.get()
                    guard !original.contains(app), t.owns(app),
                          seen[key].map({ $0 == app }) ?? !seen.values.contains(app)
                    else { throw DesktopFailure("wrong process") }
                    seen[key] = app
                    print(client.rawValue,key,"verified",app.processIdentifier)
                } catch {
                    print(client.rawValue,key,error.localizedDescription)
                    failed = true
                    break
                }
            }
            for app in seen.values { _ = app.terminate() }
            let deadline = Date().addingTimeInterval(12)
            while seen.values.contains(where: { !$0.isTerminated }) && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            }
            if original.contains(where: { $0.isTerminated }) || seen.values.contains(where: { !$0.isTerminated }) {
                failed = true
                print("Check process lifecycle",client.rawValue)
            }
        }
        if failed { print("Inspect test folder", root.path) }
        else { try! FileManager.default.removeItem(at: root) }
        exit(failed ? 1 : 0)
    }
}
