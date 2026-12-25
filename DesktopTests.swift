import AppKit

@main
struct DesktopTests {
    static func verifyWorkspace(_ root: URL) throws {
        let main = root.appendingPathComponent("main")
        let other = root.appendingPathComponent("other")
        let saved = root.appendingPathComponent("saved")
        let fm = FileManager.default
        for directory in [main, other] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        let a = CodexIdentity(email: "test@example.com", workspace: "a")
        let b = CodexIdentity(email: "test@example.com", workspace: "b")
        precondition(a != b)
        let first = Data(#"{"tokens":{"account_id":"a"}}"#.utf8)
        let second = Data(#"{"tokens":{"account_id":"b"}}"#.utf8)
        let auth = main.appendingPathComponent("auth.json")
        try first.write(to: auth)
        try second.write(to: other.appendingPathComponent("auth.json"))
        let fixtures = ["sessions/conversation", ".codex-global-state.sqlite", "state_5.sqlite", "config.toml"]
        try fm.createDirectory(at: main.appendingPathComponent("sessions"), withIntermediateDirectories: false)
        for file in fixtures { try Data(file.utf8).write(to: main.appendingPathComponent(file)) }
        func identify(_ url: URL) throws -> CodexIdentity? {
            guard let data = try CodexSwitch.login(at: url) else { return nil }
            return data == first ? a : b
        }
        func check(_ folder: URL, _ value: Data?) throws {
            let actual = try CodexSwitch.login(at: folder)
            precondition(actual == value)
        }
        let forward = CodexSwitch(home: main, target: other, backup: saved, expected: b, outgoing: a, identify: identify)
        try forward.preflight()
        do {
            try forward.install { throw DesktopFailure("Registry failure") }
            preconditionFailure("Replaced login before saving backup")
        } catch is DesktopFailure {}
        try check(main, first)
        let reject = CodexSwitch(home: main, target: other, backup: saved, expected: b, outgoing: a,
                                 identify: { url in url == main ? a : try identify(url) })
        do {
            try reject.install {}
            preconditionFailure("No rollback")
        } catch is DesktopFailure {}
        try check(main, first)
        let external = Data("externally changed".utf8)
        do {
            try forward.install { try external.write(to: auth) }
            preconditionFailure("Overwrote a concurrent change")
        } catch is DesktopFailure {}
        try check(main, external)
        try first.write(to: auth)
        try forward.install {}
        try check(main, second)
        try check(saved, first)
        let attributes = try fm.attributesOfItem(atPath: auth.path)
        precondition(attributes[.posixPermissions] as? Int == 0o600)
        let back = CodexSwitch(home: main, target: saved, backup: other, expected: a, outgoing: b, identify: identify)
        try back.preflight()
        try back.install {}
        try check(main, first)
        try check(other, second)
        for file in fixtures {
            let data = try Data(contentsOf: main.appendingPathComponent(file))
            precondition(data == Data(file.utf8))
        }
        try fm.removeItem(at: auth)
        let signedOut = CodexSwitch(home: main, target: other, backup: saved, expected: b, outgoing: nil, identify: identify)
        try signedOut.install { preconditionFailure("No outgoing account") }
        try check(main, second)
        try fm.removeItem(at: auth)
        try fm.createSymbolicLink(at: auth, withDestinationURL: other.appendingPathComponent("auth.json"))
        do {
            _ = try CodexSwitch.login(at: main)
            preconditionFailure("Followed a linked sign-in")
        } catch is DesktopFailure {}
        try check(other, second)
        print("Shared home, round trip, rollback, private permissions and link checks passed")
    }

    static func verifySavedAccounts() throws {
        let store = UserDefaults(suiteName: Storage.identifier)!
        let profiles = try JSONDecoder().decode([Profile].self, from: store.data(forKey: "profiles") ?? Data("[]".utf8))
        let homes = [CodexSwitch.standard] + profiles.filter { $0.client == .codex }.map(\.directory)
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID) else { exit(2) }
        var identities = Set<CodexIdentity>()
        for home in homes {
            let before = try CodexSwitch.login(at: home)
            guard let identity = try CodexIdentity.read(home: home, app: app),
                  try CodexSwitch.login(at: home) == before else { throw DesktopFailure("Check sign-in state.") }
            identities.insert(identity)
        }
        print("Verified", homes.count, "logins without changes,", identities.count, "distinct accounts")
    }

    static func verifyClaudeWorkspace(_ root: URL) throws {
        let fm = FileManager.default
        let profile = root.appendingPathComponent("alternate")
        try fm.createDirectory(at: profile, withIntermediateDirectories: false)
        let projects = root.appendingPathComponent("projects")
        let workspace = ClaudeWorkspace(projects: projects, profile: profile)
        let local = profile.appendingPathComponent("projects")
        try fm.createDirectory(at: local, withIntermediateDirectories: false)
        let privateFile = local.appendingPathComponent("private")
        try Data("keep".utf8).write(to: privateFile)
        do {
            try workspace.prepare()
            preconditionFailure("Replaced a private project")
        } catch is DesktopFailure {}
        try fm.removeItem(at: privateFile)
        try workspace.prepare()
        try workspace.prepare()
        func index(_ name: String) throws -> ClaudeWorkspace.Index {
            let folder = root.appendingPathComponent(name)
            let user = UUID().uuidString, org = UUID().uuidString
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            let config = ["lastKnownAccountUuid": user, "lastActiveOrgUuid": org]
            try JSONEncoder().encode(config).write(to: folder.appendingPathComponent("config.json"))
            return ClaudeWorkspace.Index(desktop: folder, scope: user + "." + org)
        }
        let a = try index("primary"), b = try index("secondary")
        func add(_ source: ClaudeWorkspace.Index, in store: URL) throws -> String {
            let name = "local_" + UUID().uuidString
            let id = UUID().uuidString
            let entry: [String:Any] = ["sessionId":name, "cliSessionId":id, "cwd":"/test", "originCwd":"/test",
                                       "createdAt":1, "lastActivityAt":2, "model":"test", "title":"Test", "isArchived":false,
                                       "permissionMode":"unsafe", "remoteMcpServersConfig":["private":"secret"]]
            let directory = store.appendingPathComponent("example")
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("transcript".utf8).write(to: directory.appendingPathComponent(id + ".jsonl"))
            let folder = try source.folder(create: true)!
            try JSONSerialization.data(withJSONObject: entry).write(to: folder.appendingPathComponent(name + ".json"))
            return name
        }
        let name = try add(a, in: projects)
        let copied = try workspace.seed(b, from: [a])
        precondition(copied == 1)
        let file = try b.folder(create: false)!.appendingPathComponent(name + ".json")
        let record = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String:Any]
        precondition(record["permissionMode"] == nil && record["remoteMcpServersConfig"] == nil)
        let cli = UUID(uuidString: record["cliSessionId"] as! String)!
        let cwd = URL(fileURLWithPath: "/test")
        let route = URL(string: "https://claude.ai/epitaxy/" + name)
        precondition(ClaudeNavigation.localSessionID(at: route) == name)
        precondition(ClaudeNavigation.localSessionID(at: URL(string: "https://claude.ai/epitaxy/" + cli.uuidString)) == nil)
        precondition(ClaudeNavigation.localSessionID(at: URL(string: "https://claude.ai/chat/" + name)) == nil)
        precondition(ClaudeNavigation.localSessionID(at: URL(string: "https://example.org/epitaxy/" + name)) == nil)
        precondition(b.containsOpenSession(localID: name, cliID: cli, workspace: cwd))
        let continuationID = try b.continuationID(cliID: cli, workspace: cwd)
        let wrongWorkspace = try b.continuationID(cliID: cli, workspace: projects)
        precondition(continuationID == name && wrongWorkspace == nil)
        let historicalWorktree = try b.continuationID(cliID: cli, workspace: cwd.appendingPathComponent(".claude/worktrees/previous"))
        let unrelatedWorktree = try b.continuationID(cliID: cli, workspace: projects.appendingPathComponent(".claude/worktrees/previous"))
        precondition(historicalWorktree == name && unrelatedWorktree == nil)
        precondition(!b.containsOpenSession(localID: name, cliID: UUID(), workspace: cwd))
        precondition(!b.containsOpenSession(localID: name, cliID: cli, workspace: projects))
        let wrongAccount = ClaudeWorkspace.Index(desktop: b.desktop, scope: a.scope)
        precondition(!wrongAccount.containsOpenSession(localID: name, cliID: cli, workspace: cwd))
        let repeated = try workspace.seed(b, from: [a])
        precondition(repeated == 0)
        _ = try add(b, in: local)
        let returned = try workspace.seed(a, from: [b])
        precondition(returned == 1)
        do {
            _ = try workspace.seed(.init(desktop: b.desktop, scope: a.scope), from: [a])
            preconditionFailure("Wrong organization accepted")
        } catch is DesktopFailure {}
        print("Claude shared transcripts, A-B-A indexes, private data and account guards passed")
        if CommandLine.arguments.contains("--claude-preview") {
            let desktop = DesktopAccount(client: .claude, profile: nil).folder
            guard let scope = Usage.claude(at: desktop).scope else { throw DesktopFailure("Missing Claude login") }
            let source = ClaudeWorkspace.Index(desktop: desktop, scope: scope)
            let preview = ClaudeWorkspace(projects: ClaudeWorkspace.standard, profile: nil)
            let count = try preview.seed(index("preview"), from: [source])
            print("Local Claude Code entries staged in disposable index:", count)
        }
    }

    static func verifyUsageMonitor(_ root: URL) throws {
        var monitor = ClaudeUsageMonitor()
        let folder = root.appendingPathComponent("monitor")
        let history = folder.appendingPathComponent("plan-usage-history.json")
        precondition(monitor.changedFolders([folder]) == [folder])
        precondition(monitor.changedFolders([folder]).isEmpty)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let config = folder.appendingPathComponent("config.json")
        try Data(#"{"lastActiveOrgUuid":"A","lastKnownAccountUuid":"X"}"#.utf8).write(to: config)
        precondition(monitor.changedFolders([folder]) == [folder])
        func write(_ start: Int) throws -> Usage {
            let json = #"{"samples":[{"org":"A","t":3100000,"u":{"fh":15,"sd":8}},{"org":"B","t":3200000,"u":{"fh":99}},{"org":"A","t":3000000,"u":{"fh":12,"sd":7}},{"org":"A","t":\#(start),"u":{"fh":0,"sd":0}}]}"#
            try Data(json.utf8).write(to: history, options: .atomic)
            precondition(monitor.changedFolders([folder]) == [folder])
            precondition(monitor.changedFolders([folder]).isEmpty)
            return Usage.claude(at: folder)
        }
        let sparse = try write(1000000)
        precondition(sparse.short?.estimatedReset == nil && sparse.weekly?.estimatedReset == nil)
        var live = try write(2400000)
        precondition(live.short?.used == 15 && live.weekly?.used == 8)
        precondition(live.short?.estimatedReset == Date(timeIntervalSince1970: 2700 + 18000))
        precondition(live.weekly?.estimatedReset == Date(timeIntervalSince1970: 2700 + 604800))
        let verified = Date(timeIntervalSince1970: 5000)
        ClaudeReading(short: Limit(10, reset: verified), sampled: Date(timeIntervalSince1970: 3050)).apply(to: &live)
        precondition(live.short?.reset == verified && live.short?.estimatedReset == nil && live.short?.used == 15)
        try Data(#"{"lastActiveOrgUuid":"B","lastKnownAccountUuid":"Y"}"#.utf8).write(to: config, options: .atomic)
        precondition(monitor.changedFolders([folder]) == [folder])
        let other = Usage.claude(at: folder)
        precondition(other.short?.used == 99 && other.short?.estimatedReset == nil && other.weekly == nil)
        precondition(monitor.changedFolders([]).isEmpty)
        precondition(monitor.changedFolders([folder]) == [folder])
        let secondFolder = root.appendingPathComponent("second-claude-profile")
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: false)
        try Data(#"{"lastActiveOrgUuid":"B","lastKnownAccountUuid":"Z"}"#.utf8)
            .write(to: secondFolder.appendingPathComponent("config.json"))
        let secondHistory = secondFolder.appendingPathComponent("plan-usage-history.json")
        try Data(#"{"samples":[{"org":"B","t":3300000,"u":{"fh":36,"sd":28}}]}"#.utf8)
            .write(to: secondHistory)
        let firstID = UUID().uuidString
        let secondID = UUID().uuidString
        let obsoleteKey = ClaudeSync.key(firstID, "X.A")
        let oldReading = ClaudeReading(short: Limit(5), sampled: Date(timeIntervalSince1970: 4000))
        UserDefaults.standard.set(try JSONEncoder().encode(oldReading), forKey: obsoleteKey)
        defer { UserDefaults.standard.removeObject(forKey: obsoleteKey) }
        let folders = [firstID: folder, secondID: secondFolder, "missing": root.appendingPathComponent("missing")]
        let firstBatch = ClaudeSync.cached(folders)
        precondition(firstBatch[firstID]?.short?.used == 99)
        precondition(firstBatch[secondID]?.short?.used == 36 && firstBatch[secondID]?.weekly?.used == 28)
        precondition(firstBatch["missing"] == Usage())
        try Data(#"{"samples":[{"org":"B","t":3400000,"u":{"fh":40,"sd":30}}]}"#.utf8)
            .write(to: secondHistory, options: .atomic)
        let secondBatch = ClaudeSync.cached(folders)
        precondition(secondBatch[firstID] == firstBatch[firstID])
        precondition(secondBatch[secondID]?.short?.used == 40 && secondBatch[secondID]?.weekly?.used == 30)
        precondition(secondBatch[secondID]?.sampled == Date(timeIntervalSince1970: 3400))
        print("Claude background file monitoring, profile refresh, reset estimates and scope isolation passed")
    }

    static func main() {
        let root = URL(fileURLWithPath: "/private/tmp/Contextcrew test " + UUID().uuidString)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                 attributes: [.posixPermissions: 0o700])
        let now = Date(timeIntervalSince1970: 10000)
        try! StorageTests.run(at: root.appendingPathComponent("storage"))
        try! testSessionDiscovery(at: root.appendingPathComponent("session-discovery"))
        try! MainActor.assumeIsolated {
            try ActivityTests.run(at: root.appendingPathComponent("activity"))
            try TaskTests.run(at: root.appendingPathComponent("tasks"))
            try CompressedTests.run(at: root.appendingPathComponent("compressed"))
            try ImportTests.run(at: root.appendingPathComponent("import"))
        }
        precondition(Limit(101) == nil && Limit(-1) == nil)
        precondition(ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["Test User Pro"]))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["More options for Pro"]))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXButton", labels: ["Test User Pro"]))
        precondition(ClaudeNavigation.supported(URL(string: "https://claude.ai/new#settings/usage")))
        for route in ["new#settings/desktop", "epitaxy#settings/claude-code"] {
            let url = URL(string: "https://claude.ai/" + route)
            precondition(!ClaudeNavigation.supported(url))
            precondition(ClaudeNavigation.supported(url, nativeSettings: true))
        }
        precondition(!ClaudeNavigation.supported(URL(string: "https://claude.ai/new#settings/billing"), nativeSettings: true))
        precondition(!ClaudeNavigation.supported(URL(string: "https://claude.ai.example.org/new#settings/desktop"), nativeSettings: true))
        precondition(!ClaudeNavigation.supported(URL(string: "https://claude.ai/new#settings/billing")))
        precondition(!ClaudeNavigation.supported(URL(string: "https://claude.ai.example.org/new")))
        precondition(activeInstance(running: [1], foreground: nil, previous: nil) == 1)
        precondition(activeInstance(running: [1,2], foreground: nil, previous: nil) == nil)
        precondition(activeInstance(running: [1,2], foreground: 2, previous: 1) == 2)
        precondition(activeInstance(running: [1,2], foreground: nil, previous: 2) == 2)
        precondition(activeInstance(running: [1], foreground: nil, previous: 2) == 1)
        precondition(activeInstance(running: [], foreground: nil, previous: 2) == nil)
        precondition(ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["Test User\nPro  "]))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["More options for\nPro"]))
        precondition(ClaudeNavigation.isAccountButton(role: "AXButton", labels: ["Example"], hasPopup: true, inFooter: true))
        precondition(ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: [], inFooter: true))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXButton", labels: ["Example"], inFooter: true))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["Usage: Weekly"], inFooter: true))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXPopUpButton", labels: ["More options for Pro", "Pro"], inFooter: true))
        precondition(!ClaudeNavigation.isAccountButton(role: "AXButton", labels: ["Example"], hasPopup: true))
        precondition(CodexServer.loginURL("https://auth.openai.com/oauth/authorize") != nil)
        precondition(CodexServer.loginURL("https://chatgpt.com/login") != nil)
        precondition(CodexServer.loginURL("https://auth.openai.com.example.com/login") == nil)
        precondition(CodexServer.loginURL("http://auth.openai.com/login") == nil)
        precondition(CodexServer.loginURL("https://other@auth.openai.com/login") == nil)
        let event: [String:Any] = ["method": "account/login/completed", "params": ["loginId": "a", "success": true]]
        precondition(CodexServer.completion(event, loginID: "b") == nil)
        precondition(CodexServer.completion(event, loginID: "a") == true)
        precondition(CodexServer.completion(["method":"account/updated"], loginID: "a") == nil)
        let failedLogin: [String:Any] = ["method":"account/login/completed", "params":["loginId":"a","success":false]]
        precondition(CodexServer.completion(failedLogin, loginID: "a") == false)
        var snapshot = Usage()
        snapshot.updateCodex(["primary": ["usedPercent": 32, "windowDurationMins": 10080],
                              "secondary": ["usedPercent": 81, "windowDurationMins": 300]])
        precondition(snapshot.short?.used == 81 && snapshot.weekly?.used == 32)
        let readings = [
            Usage(short: Limit(91, reset: now.addingTimeInterval(60)), weekly: Limit(50), sampled: now),
            Usage(short: Limit(70), sampled: now),
            Usage(short: Limit(0, reset: now)),
            Usage(short: Limit(0), sampled: now.addingTimeInterval(-5 * 3600)),
            Usage(short: Limit(0), sampled: now, signedOut: true),
            Usage()
        ]
        precondition(UsageWindow.short.averageRemaining(in: readings, at: now) == 19.5)
        precondition(UsageWindow.weekly.averageRemaining(in: readings, at: now) == 50)
        precondition(UsageWindow.short.averageRemaining(in: [Usage(short: Limit(0), sampled: now)], at: now) == 100)
        precondition(UsageWindow.weekly.averageRemaining(in: [Usage(weekly: Limit(90))], at: now) == nil)
        precondition(LowUsageReminder.isLow(20) && !LowUsageReminder.isLow(20.1))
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
        let profile = ClaudeNavigation.profile("Example User\nFree")
        precondition(profile?.name == "Example User" && profile?.plan == "Free")
        precondition(ClaudeNavigation.profile("More options for Free") == nil)
        precondition(ClaudeNavigation.email(in: ["Account", "Email: test+free@example.org"]) == "test+free@example.org")
        let limited = ClaudeFreeStatus.read(notices: ["You've reached your message limit. Resets at 7 PM"], enabled: true, now: now)
        precondition(limited.state == .limited && limited.notice == "Resets at 7 PM")
        precondition(ClaudeFreeStatus.read(notices: [], enabled: true, now: now).state == .ready)
        precondition(ClaudeFreeStatus.read(notices: [], enabled: false, now: now).state == .unknown)
        precondition(ClaudeFreeStatus.read(notices: ["3 messages left"], enabled: true, now: now).notice == "3 messages left")
        var free = ClaudeReading(displayName: "Example", plan: "Free", freeStatus: limited)
        free.include(ClaudeReading(email: "free@example.org"))
        var freeUsage = Usage(short: Limit(90), weekly: Limit(95))
        free.apply(to: &freeUsage)
        precondition(freeUsage.email == "free@example.org" && freeUsage.displayName == "Example")
        precondition(freeUsage.short == nil && freeUsage.weekly == nil && freeUsage.freeStatus?.state == .limited)
        precondition(freeUsage.isFreePlan && Usage(plan: "free").isFreePlan)
        precondition(!Usage(plan: "pro").isFreePlan && !Usage().isFreePlan)
        precondition(["plus", "prolite", "enterprise_cbp_usage_based", "hc_consumption", "unknown"].map { Usage(plan: $0).planName }
                     == ["Plus", "Pro Lite", "Enterprise", nil, nil])
        func login(_ claims: String) -> Data {
            let body = Data(claims.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return Data(#"{"tokens":{"account_id":"a","id_token":"x.\#(body).y"}}"#.utf8)
        }
        precondition(CodexSwitch.paidUntil(login(#"{"https://api.openai.com/auth":{"chatgpt_subscription_active_until":"1970-01-02T00:00:00+00:00"}}"#))
                     == Date(timeIntervalSince1970: 86_400))
        precondition(CodexSwitch.paidUntil(login(#"{"https://api.openai.com/auth":{}}"#)) == nil && CodexSwitch.paidUntil(Data("{}".utf8)) == nil)
        print("Claude Free identity, status, notice and quota isolation passed")
        let identity = ClaudeReading(email: "test@example.org")
        var partial = identity
        partial.include(reading!)
        precondition(partial.email == identity.email && partial.weekly?.reset == reset)
        partial.include(identity)
        precondition(partial.short?.inactive == true && partial.sampled == now)
        var newer = Usage(short: Limit(24), weekly: Limit(1), sampled: reset.addingTimeInterval(1))
        reading?.apply(to: &newer)
        precondition(newer.short?.used == 24 && newer.short?.inactive == false && newer.weekly?.reset == nil)
        precondition(newer.weekly?.estimatedReset == reset.addingTimeInterval(604800))
        try! verifyUsageMonitor(root)
        try! verifyWorkspace(root)
        try! verifyClaudeWorkspace(root)
        var prompts = 0
        let denied = ClaudeSync(trusted: { false }, askForAccess: { prompts += 1 })
        let account = DesktopAccount(client: .claude, profile: nil)
        precondition(!ClaudeSync.Mode.observe.allowsSettings && !ClaudeSync.Mode.signIn.allowsSettings)
        precondition(ClaudeSync.Mode.openAndSync.allowsSettings)
        var silentUpdates = 0
        denied.start(account) { silentUpdates += 1 }
        precondition(silentUpdates == 1 && denied.message.isEmpty && !denied.needsPermission && !denied.running)
        denied.start(account, mode: .signIn)
        precondition(denied.needsPermission && prompts == 0)
        var updates = 0
        denied.start(account, mode: .openAndSync) { updates += 1 }
        precondition(denied.needsPermission && !denied.running && updates == 1 && prompts == 1)
        denied.start(account, mode: .openAndSync) { updates += 1 }
        precondition(denied.needsPermission && updates == 2)
        denied.cancel()
        precondition(!denied.needsPermission && denied.message.isEmpty)
        // This process is not Claude, so the resumed sync stops before touching any window.
        var allowed = false
        let resumed = ClaudeSync(trusted: { allowed }, askForAccess: { allowed = true })
        resumed.start(account, app: .current, mode: .openAndSync)
        precondition(resumed.needsPermission)
        let deadline = Date().addingTimeInterval(10)
        while resumed.needsPermission || resumed.running, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        precondition(!resumed.needsPermission && resumed.message == "Open this Claude account to sync it.")
        print("Claude denied-access refresh, access prompt, resumed sync and cancellation passed")
        var failed = false
        _ = NSApplication.shared
        if CommandLine.arguments.contains("--verify-accounts") {
            do { try verifySavedAccounts() }
            catch { print(error.localizedDescription); exit(2) }
        }
        if CommandLine.arguments.contains("--login-smoke") {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID) else { exit(2) }
            let directory = root.appendingPathComponent("codex-login")
            try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            precondition(Usage.codex(root: directory, app: app).signedOut)
            let server = CodexServer(root: directory, app: app)
            var offeredURL = false
            do {
                try server.signIn { _ in offeredURL = true; return false }
                exit(3)
            } catch {
                server.stop()
                guard offeredURL else { print(error.localizedDescription); exit(4) }
            }
            precondition(Usage.codex(root: directory, app: app).signedOut)
            print("Isolated profile signed out, browser URL validated, sign-in declined, still signed out")
        }
        for client in Client.allCases {
            let profile = Profile(id: UUID(), client: client)
            let target = DesktopTarget(client: client, directory: profile.directory)
            precondition(target.environment[client.configKey] == profile.directory.path)
            precondition(target.environment[client.dataKey] == target.data.path)
            guard CommandLine.arguments.contains("--live") else { continue }
            let original = NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID)
            let claudeA = root.appendingPathComponent(UUID().uuidString)
            let claudeB = root.appendingPathComponent(UUID().uuidString)
            var seen = [String:NSRunningApplication]()
            var current: NSRunningApplication?
            for key in client == .codex ? ["A", "B", "B", "A"] : ["A", "B", "A"] {
                let directory = client == .codex ? root.appendingPathComponent("codexShared") : (key == "A" ? claudeA : claudeB)
                let t = DesktopTarget(client: client, directory: directory)
                var outcome: Result<NSRunningApplication, Error>?
                let expected = seen[key].flatMap { $0.isTerminated ? nil : $0 }
                let replacing = Array(seen.values)
                if client == .codex {
                    try! FileManager.default.createDirectory(at: t.data, withIntermediateDirectories: true)
                    let marker = directory.appendingPathComponent("test-account")
                    DesktopTarget.activate(client: client, data: t.data, environment: t.environment,
                                           replacing: replacing, beforeLaunch: {
                        try Data(key.utf8).write(to: marker, options: .atomic)
                    }, forceRestart: expected == nil) { outcome = $0 }
                } else if key == "B" {
                    // Ignore only processes that existed before this test. Never quit them.
                    let login = ClaudeLogin(target: t, accounts: [], preferredID: nil, running: {
                        NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
                            .filter { !$0.isTerminated && !original.contains($0) }
                    })
                    Task { @MainActor in
                        do {
                            let old = login.running()
                            guard old.count == 1, old.first == current, try login.previousAccount(in: old) == nil else {
                                throw DesktopFailure("Expected one unfinished login")
                            }
                            let app = try await login.launch(replacing: old)
                            guard login.exclusive(app), old.allSatisfy({ $0.isTerminated }) else {
                                throw DesktopFailure("Competing Claude callback receiver")
                            }
                            outcome = .success(app)
                        } catch { outcome = .failure(error) }
                    }
                } else {
                    let workspace = ClaudeWorkspace(projects: root.appendingPathComponent("live-projects"), profile: directory)
                    t.open(replacing: replacing, beforeLaunch: workspace.prepare) { outcome = $0 }
                }
                let end = Date().addingTimeInterval(35)
                while outcome == nil && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                do {
                    guard let outcome else { throw DesktopFailure("timeout") }
                    let app = try outcome.get()
                    guard !original.contains(app), t.owns(app),
                          expected.map({ $0 == app }) ?? !seen.values.contains(app),
                          current == app || current?.isTerminated != false
                    else { throw DesktopFailure("wrong process") }
                    if client == .codex {
                        let marker = try Data(contentsOf: directory.appendingPathComponent("test-account"))
                        guard marker == Data(key.utf8) else { throw DesktopFailure("Wrong account marker") }
                    }
                    seen[key] = app
                    current = app
                    print(client.rawValue,key,"verified",app.processIdentifier)
                    if client == .claude && key == "B" {
                        var cleanup: Result<Void,Error>?
                        let login = ClaudeLogin(target: t, accounts: [], preferredID: nil)
                        Task { @MainActor in
                            do {
                                try await login.restore(nil, closing: app)
                                cleanup = .success(())
                            } catch { cleanup = .failure(error) }
                        }
                        let deadline = Date().addingTimeInterval(15)
                        while cleanup == nil && Date() < deadline {
                            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                        }
                        guard let cleanup, app.isTerminated else { throw DesktopFailure("Login cleanup failed") }
                        try cleanup.get()
                        print("Verified exclusive Claude sign-in and cancellation")
                    }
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
    private static func testSessionDiscovery(at root: URL) throws {
        let fm = FileManager.default
        let workspace = root.appendingPathComponent("first/project's work")
        let sameName = root.appendingPathComponent("second/project's work")
        try fm.createDirectory(at: workspace, withIntermediateDirectories: true)
        try fm.createDirectory(at: sameName, withIntermediateDirectories: true)
        let alias = root.appendingPathComponent("workspace alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: workspace)
        let codex = SessionHome(client: .codex, directory: root.appendingPathComponent("codex"), label: "Default")
        let linked = SessionHome(client: .codex, directory: root.appendingPathComponent("linked"), label: "Linked")
        let claude = SessionHome(client: .claude, directory: root.appendingPathComponent("claude"), label: "Private")
        let codexID = UUID(), otherID = UUID(), claudeID = UUID()

        func write(_ records: [[String:Any]], to file: URL) throws {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var data = Data()
            for record in records {
                data.append(try JSONSerialization.data(withJSONObject: record))
                data.append(10)
            }
            try data.write(to: file)
        }

        func writeCodex(_ id: UUID, workspace: URL, store: String) throws {
            let file = codex.directory.appendingPathComponent(store + "/rollout-2026-01-01-" + id.uuidString + ".jsonl")
            try write([["type":"session_meta", "payload":["id":id.uuidString, "cwd":workspace.path]],
                       ["type":"event_msg", "payload":["type":"item_completed", "item":[
                        "type":"UserMessage", "content":[["type":"Text", "text":"Check C++ & Swift"]]]]]], to: file)
        }

        try writeCodex(codexID, workspace: workspace, store: "sessions/2026/01/01")
        try writeCodex(otherID, workspace: sameName, store: "archived_sessions")
        for fields: [String:Any] in [["source":["subagent":["thread_spawn":[:]]]],
                                    ["thread_source":"guardian_review"], ["thread_source":"subagent"]] {
            let id = UUID()
            let metadata: [String:Any] = ["id":id.uuidString, "cwd":workspace.path]
            try write([["type":"session_meta", "payload":metadata.merging(fields) { _, rhs in rhs }]],
                      to: codex.directory.appendingPathComponent("sessions/rollout-" + id.uuidString + ".jsonl"))
        }
        try write([["id":codexID.uuidString, "thread_name":"Fix authentication"]], to: codex.directory.appendingPathComponent("session_index.jsonl"))
        try fm.createDirectory(at: linked.directory, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: linked.directory.appendingPathComponent("sessions"),
                                  withDestinationURL: codex.directory.appendingPathComponent("sessions"))
        try write([["type":"derived-from", "sessionId":claudeID.uuidString, "sessions":[["via":"fork"]]],
                   ["type":"user", "sessionId":claudeID.uuidString, "cwd":alias.path,
                    "message":["content":"<system-reminder>Worktree setup</system-reminder>"]],
                   ["type":"user", "sessionId":claudeID.uuidString, "cwd":alias.path,
                    "message":["content":[["type":"text", "text":"Review migrations"]]]]],
                  to: claude.directory.appendingPathComponent("projects/encoded/" + claudeID.uuidString + ".jsonl"))
        let workerID = UUID().uuidString
        try write([["type":"derived-from", "sessionId":workerID, "sessions":[["via":"subprocess"]]],
                   ["type":"user", "sessionId":workerID, "cwd":alias.path]],
                  to: claude.directory.appendingPathComponent("projects/encoded/" + workerID + ".jsonl"))
        let homes = [codex, linked, claude]
        let result = SessionDiscovery.scan(homes: homes, includeTitles: true)
        precondition(result.unreadableStores == 0 && result.sessions.count == 3)
        let tasks = result.sessions.filter { $0.workspace.path == workspace.path }
        precondition(Set(tasks.map(\.uuid)) == [codexID, claudeID])
        precondition(Set(tasks.compactMap(\.title)) == ["Fix authentication", "Review migrations"])
        let worktree = workspace.appendingPathComponent(".claude/worktrees/example")
        let worktreeSession = LocalSession(uuid: claudeID, home: claude, file: alias, workspace: worktree,
                                           title: nil, updated: Date(), ambiguous: false)
        precondition(worktreeSession.project.path == workspace.path && worktreeSession.workspace == worktree)
        precondition(!worktreeSession.workspaceAvailable)
        for task in tasks {
            let destination: Client = task.home.client == .codex ? .claude : .codex
            let link = try SessionDiscovery.handoffLink(for: task, to: destination)
            let components = URLComponents(url: link, resolvingAgainstBaseURL: false)!
            let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value!) })
            precondition(components.scheme == destination.rawValue && components.path == "/new")
            precondition(query[destination == .codex ? "path" : "folder"] == workspace.path)
            let prompt = query[destination == .codex ? "prompt" : "q"]!
            precondition(prompt.contains(task.home.client == .codex ? "Check C++ & Swift" : "Review migrations"))
            precondition(!prompt.contains("Worktree setup"))
            if task.home.client == .codex { precondition(link.absoluteString.contains("C%2B%2B")) }
        }
        try fm.createDirectory(at: worktree, withIntermediateDirectories: true)
        let deletedID = UUID()
        let deletedTranscript = claude.directory.appendingPathComponent("projects/encoded/\(deletedID).jsonl")
        try write([["type":"user", "sessionId":deletedID.uuidString, "cwd":worktree.path,
                    "message":["content":"Continue this worktree task"]]], to: deletedTranscript)
        let deletedSession = SessionDiscovery.read(deletedTranscript, in: claude, includeTitle: false)!
        try fm.removeItem(at: worktree)
        do {
            _ = try SessionDiscovery.handoffLink(for: deletedSession, to: .codex)
            preconditionFailure("A missing worktree must block handoff even if its transcript survives.")
        } catch {
            precondition(error.localizedDescription.contains("workspace is unavailable"))
        }
        let replacement = worktree.deletingLastPathComponent().appendingPathComponent("replacement", isDirectory: true)
        try fm.createDirectory(at: replacement, withIntermediateDirectories: false)
        precondition(SessionDiscovery.relocatedWorktree(for: deletedSession, candidates: [
            (replacement.path, sameName.path)
        ]) == nil)
        var relocatedSession = deletedSession
        relocatedSession.relocatedWorkspace = SessionDiscovery.relocatedWorktree(for: deletedSession, candidates: [
            (worktree.path, workspace.path), (replacement.path, workspace.path)
        ])
        let replacementPath = deletedSession.workspace.deletingLastPathComponent().appendingPathComponent("replacement").path
        precondition(relocatedSession.workspaceAvailable && relocatedSession.workingDirectory.path == replacementPath)
        let relocatedLink = try SessionDiscovery.handoffLink(for: relocatedSession, to: .codex)
        precondition(URLComponents(url: relocatedLink, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "path" })?.value == replacementPath)
        let secondReplacement = replacement.deletingLastPathComponent().appendingPathComponent("another")
        try fm.createDirectory(at: secondReplacement, withIntermediateDirectories: false)
        precondition(SessionDiscovery.relocatedWorktree(for: deletedSession, candidates: [
            (replacement.path, workspace.path), (secondReplacement.path, workspace.path)
        ]) == nil)
        precondition(result.sessions.first { $0.uuid == otherID }?.workspace.path == sameName.path)
        let hidden = SessionDiscovery.scan(homes: homes, includeTitles: false)
        precondition(hidden.sessions.allSatisfy { $0.title == nil })

        let command = tasks.first { $0.uuid == claudeID }!.resumeScript(executable: URL(fileURLWithPath: "/bin/echo"))
        let launch = Process()
        let pipe = Pipe()
        launch.executableURL = URL(fileURLWithPath: "/bin/sh")
        launch.arguments = ["-c", command, root.appendingPathComponent("unused.command").path]
        launch.standardOutput = pipe
        try launch.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        launch.waitUntilExit()
        precondition(launch.terminationStatus == 0)
        precondition(String(decoding: output, as: UTF8.self) == "--resume " + claudeID.uuidString.lowercased() + "\n")
        let standard = LocalSession(uuid: claudeID,
                                    home: SessionHome(client: .claude, directory: SessionHome.standard(for: .claude), label: "Default"),
                                    file: alias, workspace: workspace, title: nil, updated: Date(), ambiguous: false)
        precondition(standard.resumeScript(executable: URL(fileURLWithPath: "/bin/echo")).contains("\nunset CLAUDE_CONFIG_DIR\n"))
        let standardCodex = LocalSession(uuid: codexID,
                                         home: SessionHome(client: .codex, directory: SessionHome.standard(for: .codex), label: "Default"),
                                         file: alias, workspace: workspace, title: nil, updated: Date(), ambiguous: false)
        precondition(standardCodex.codexDesktopLink?.absoluteString == "codex://threads/" + codexID.uuidString.lowercased())
        precondition(standard.codexDesktopLink == nil && result.sessions.allSatisfy { $0.codexDesktopLink == nil })

        try writeCodex(codexID, workspace: sameName, store: "sessions/duplicate")
        let duplicates = SessionDiscovery.scan(homes: homes, includeTitles: false).sessions.filter { $0.uuid == codexID }
        precondition(duplicates.count == 2 && duplicates.allSatisfy(\.ambiguous))
        print("Session discovery, exact resume, Desktop handoff links and deleted worktree checks passed")
    }

}
