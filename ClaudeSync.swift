import AppKit
import ApplicationServices

struct ClaudeFreeStatus: Codable, Equatable {
    enum State: String, Codable {
        case ready = "Chat input enabled"
        case limited = "Message limit reached"
        case unknown = "No limit information"
    }
    let state: State
    let notice: String?
    let checked: Date

    static func read(notices: [String], enabled: Bool, now: Date) -> Self {
        for label in notices {
            let text = label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if let match = text.firstMatch(of: #/(?i)\b(\d{1,4}) messages? (?:remaining|left)\b/#) {
                return Self(state: .unknown, notice: String(match.0), checked: now)
            }
            if text.firstMatch(of: #/(?i)(?:reached|hit|out of|used all|limit reached|limit exceeded)/#) != nil,
               text.firstMatch(of: #/(?i)(?:message|usage|session|free plan) limit|out of messages|used all .*messages/#) != nil {
                let reset = text.firstMatch(of: #/(?i)\bresets? (?:at |in )?(?:tomorrow |today )?\d{1,2}(?::\d{2})?\s*(?:am|pm|hours?|minutes?|h|m)\b/#)
                return Self(state: .limited, notice: reset.map { String($0.0) }, checked: now)
            }
        }
        return Self(state: enabled ? .ready : .unknown, notice: nil, checked: now)
    }

    var label: String {
        if let notice { return state == .limited ? state.rawValue + " · " + notice : notice }
        return state == .unknown ? "No limit notice detected" : state.rawValue
    }
}

struct ClaudeReading: Codable {
    var displayName: String?
    var plan: String?
    var freeStatus: ClaudeFreeStatus?
    var email: String?
    var short: Limit?
    var weekly: Limit?
    var sampled: Date?

    mutating func include(_ reading: ClaudeReading) {
        if let name = reading.displayName { displayName = name }
        if let tier = reading.plan {
            plan = tier
            freeStatus = reading.freeStatus
            if tier == "Free" { short = nil; weekly = nil; sampled = nil }
        }
        if let email = reading.email { self.email = email }
        if let sampled = reading.sampled {
            self.sampled = sampled
            short = reading.short
            weekly = reading.weekly
        }
    }

    static func reset(_ label: String, now: Date, calendar: Calendar = .current) -> Date? {
        let value = label.lowercased().replacingOccurrences(of: "\u{202f}", with: " ")
            .replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: ",", with: "")
        if let match = value.wholeMatch(of: #/resets in\s+(?:(\d+)\s*h(?:rs?|ours?)?\s*)?(?:(\d+)\s*m(?:ins?|inutes?)?)?/#) {
            let hours = match.1.flatMap { Int($0) } ?? 0
            let minutes = match.2.flatMap { Int($0) } ?? 0
            guard (0...168).contains(hours), (0...10080).contains(minutes), hours + minutes > 0 else { return nil }
            return now.addingTimeInterval(Double(hours * 60 + minutes) * 60)
        }
        guard let match = value.wholeMatch(of: #/resets (?:([a-z]{3})[a-z]* )?(?:at )?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?/#),
              var hour = Int(match.2) else { return nil }
        let minute = match.3.flatMap { Int($0) } ?? 0
        if let suffix = match.4 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (suffix == "pm" ? 12 : 0)
        }
        guard hour < 24, minute < 60 else { return nil }
        var parts = DateComponents(hour: hour, minute: minute, second: 0)
        if let day = match.1 {
            guard let index = ["sun","mon","tue","wed","thu","fri","sat"].firstIndex(of: String(day)) else { return nil }
            parts.weekday = index + 1
        }
        return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
    }

    static func parse(_ labels: [String], now: Date) -> ClaudeReading? {
        guard let start = labels.firstIndex(where: { $0.hasPrefix("Plan usage limits") }) else { return nil }
        let plan = labels[start...].prefix { !["Limit resets","Usage credits","Extra usage"].contains($0) }
        func limit(_ title: String) -> Limit? {
            guard let index = plan.firstIndex(of: title) else { return nil }
            var date: Date?
            var inactive = false
            for line in plan.dropFirst(index - start + 1).prefix(5) {
                if ["Weekly limits","All models","Current session"].contains(line) { break }
                if line.hasPrefix("Resets ") { date = reset(line, now: now) }
                if line == "Starts with your first message" { inactive = true }
                if let match = line.wholeMatch(of: #/(\d{1,3})% used/#) {
                    return Limit(Int(match.1), reset: date, inactive: inactive)
                }
            }
            return nil
        }
        let short = limit("Current session"), weekly = limit("All models")
        guard short != nil || weekly != nil else { return nil }
        return ClaudeReading(short: short, weekly: weekly, sampled: now)
    }

    func apply(to usage: inout Usage) {
        usage.email = email
        usage.displayName = displayName
        usage.plan = plan
        if plan == "Free" {
            usage.freeStatus = freeStatus
            usage.short = nil
            usage.weekly = nil
            return
        }
        guard let sampled else { return }
        let currentDate = usage.sampled ?? .distantPast
        let newer = currentDate > sampled
        func merge(_ live: Limit?, _ saved: Limit?, window: UsageWindow) -> Limit? {
            guard let saved else { return live }
            if newer, let live {
                guard let reset = saved.reset else {
                    return saved.inactive && live.used == 0 ? saved : live
                }
                if reset <= currentDate {
                    var updated = live
                    // Project only one weekly cycle, and only after a measured
                    // drop across the verified reset. Never roll a 5h session.
                    let next = reset.addingTimeInterval(window.duration)
                    if window == .weekly, live.estimatedReset == nil, currentDate < next,
                       live.used < saved.used, live.used > 0 {
                        updated.estimatedReset = next
                    }
                    return updated
                }
                return Limit(live.used, reset: saved.reset, inactive: saved.inactive && live.used == 0)
            }
            return saved
        }
        usage.short = merge(usage.short, short, window: .short)
        usage.weekly = merge(usage.weekly, weekly, window: .weekly)
        if !newer { usage.sampled = sampled }
    }
}

// Only interact with the selected Claude window's account and usage controls.
private struct ClaudeView {
    let element: AXUIElement

    func attribute(_ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    var children: [ClaudeView] {
        (attribute(kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(100).map(ClaudeView.init)
    }

    var role: String { attribute(kAXRoleAttribute) as? String ?? "" }
    var name: String {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute] {
            if let value = attribute(key) as? String, !value.isEmpty { return value }
        }
        return ""
    }

    func find(depth: Int, matching: (ClaudeView) -> Bool) -> ClaudeView? {
        if matching(self) { return self }
        guard depth > 0, !["AXStaticText","AXTextArea","AXTextField","AXLink","AXButton","AXPopUpButton","AXImage"].contains(role)
        else { return nil }
        for child in children {
            if let result = child.find(depth: depth - 1, matching: matching) { return result }
        }
        return nil
    }

    func labels(depth: Int) -> [String] {
        if role == "AXStaticText" {
            let value = (attribute(kAXValueAttribute) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return [value.isEmpty ? name : value]
        }
        guard depth > 0, ["AXGroup","AXScrollArea","AXMenu","AXHeading","AXMenuItem","AXList"].contains(role)
        else { return [] }
        return children.flatMap { $0.labels(depth: depth - 1) }
    }

    func childAttribute(_ key: String) -> ClaudeView? {
        guard let value = attribute(key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return ClaudeView(element: value as! AXUIElement)
    }

    func press() -> Bool {
        !Task.isCancelled && AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    var address: URL? {
        let value = attribute(kAXURLAttribute)
        return value as? URL ?? (value as? String).flatMap(URL.init(string:))
    }

    func control(_ title: String) -> ClaudeView? {
        find(depth: 6) { ["AXButton","AXMenuItem","AXLink"].contains($0.role) && $0.name == title }
    }

    // Electron may expose a web popup as a button with AXHasPopup.
    // The sidebar footer is outside the scrollable list of conversation menus.
    var sidebar: ClaudeView? {
        if let toggle = find(depth: 8, matching: { $0.role == "AXButton" && $0.name == "Hide sidebar" }),
           let parent = toggle.childAttribute(kAXParentAttribute) { return parent }
        return find(depth: 7) { $0.name == "Sidebar" }
    }

    var accountButton: ClaudeView? {
        guard let sidebar else {
            return find(depth: 12) { $0.isProfilePopup(inFooter: false) && $0.profile?.name != nil }
        }
        // Check the shallow footer groups first. Chat and Code use different
        // controls immediately after the account popup.
        for section in sidebar.children.reversed() where section.role == "AXGroup" {
            for group in section.children.reversed() where group.role == "AXGroup" {
                let items = group.children
                guard items.count == 2, let button = items.first, let neighbor = items.last else { continue }
                let downloads = neighbor.role == "AXLink" && neighbor.address?.host == "claude.ai"
                    && neighbor.address?.path == "/downloads"
                let usage = neighbor.name.hasPrefix("Usage:")
                guard downloads || usage || neighbor.name == "Get apps and extensions" else { continue }
                if button.isProfilePopup(inFooter: true) { return button }
            }
        }
        return sidebar.find(depth: 10) { $0.isProfilePopup(inFooter: false) }
    }

    func isProfilePopup(inFooter: Bool) -> Bool {
        let kind = role
        guard kind == "AXPopUpButton" || kind == "AXButton" else { return false }
        let hasPopup = (attribute("AXHasPopup") as? Bool) == true
            || (attribute("AXPopupValue") as? String) == "menu"
        let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            .compactMap { attribute($0) as? String }
        return ClaudeNavigation.isAccountButton(role: kind, labels: labels,
                                                hasPopup: hasPopup, inFooter: inFooter)
    }

    var profile: (name: String?, plan: String)? {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let label = attribute(key) as? String, let result = ClaudeNavigation.profile(label) { return result }
        }
        return nil
    }

    func chatStatus() -> ClaudeFreeStatus {
        let pane = find(depth: 12) { $0.name == "Primary pane" }
        let input = (pane ?? self).find(depth: 18) { node in
            guard ["AXTextArea", "AXTextField"].contains(node.role) else { return false }
            return pane != nil || node.role == "AXTextArea" && node.name != "Search"
        }
        let enabled = input != nil && (input?.attribute(kAXEnabledAttribute) as? Bool) != false
        // Restrict notice text to the composer and notification area. Never
        // inspect the message field value or use conversation text as quota.
        var notices = [String]()
        if let container = input?.childAttribute(kAXParentAttribute)?.childAttribute(kAXParentAttribute) {
            notices += container.labels(depth: 3)
        }
        if let alerts = find(depth: 6, matching: { $0.name == "Notifications" && $0.role == "AXGroup" }) {
            notices += alerts.labels(depth: 5)
        }
        return ClaudeFreeStatus.read(notices: notices, enabled: enabled, now: Date())
    }

    func claudePage(nativeSettings: Bool = false) -> ClaudeView? {
        find(depth: 14) { $0.role == "AXWebArea" && ClaudeNavigation.supported($0.address, nativeSettings: nativeSettings) }
    }

    var settings: ClaudeView? {
        find(depth: 7) { $0.role == "AXGroup" && $0.name == "Settings" }
    }
}

enum ClaudeNavigation {
    static func isLocalSessionID(_ id: String) -> Bool {
        id.hasPrefix("local_") && UUID(uuidString: String(id.dropFirst(6))) != nil
    }

    static func localSessionID(at address: URL?) -> String? {
        guard let address, address.scheme == "https", address.host == "claude.ai",
              address.user == nil, address.password == nil, address.port == nil,
              address.fragment == nil else { return nil }
        let parts = address.pathComponents
        guard parts.count == 3, ["epitaxy", "code"].contains(parts[1]),
              isLocalSessionID(parts[2]) else { return nil }
        return parts[2]
    }

    @MainActor static func focusOpenCodeSession(_ session: LocalSession, accounts: [DesktopAccount]) async -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
        guard !apps.isEmpty else { return false }
        let app = await Task.detached(priority: .userInitiated) { () -> NSRunningApplication? in
            for app in apps where !app.isTerminated {
                let owners = accounts.filter { DesktopTarget.owns(app, client: .claude, data: $0.folder) }
                guard owners.count == 1, let account = owners.first,
                      let scope = Usage.claude(at: account.folder).scope else { continue }
                let projects = account.profile?.directory.appendingPathComponent("projects") ?? ClaudeWorkspace.standard
                let root = projects.resolvingSymlinksInPath().standardizedFileURL.path
                guard session.file.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root + "/") else { continue }

                let element = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(element, 0.5)
                _ = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                let rootView = ClaudeView(element: element)
                let windows = (rootView.attribute(kAXWindowsAttribute) as? [AXUIElement] ?? []).map(ClaudeView.init)
                let index = ClaudeWorkspace.Index(desktop: account.folder, scope: scope)
                for window in windows {
                    guard let page = window.find(depth: 14, matching: {
                        $0.role == "AXWebArea" && localSessionID(at: $0.address) != nil
                    }), let localID = localSessionID(at: page.address),
                       index.containsOpenSession(localID: localID, cliID: session.uuid, workspace: session.workspace),
                       localSessionID(at: page.address) == localID else { continue }
                    if (window.attribute(kAXMinimizedAttribute) as? Bool) == true,
                       AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) != .success {
                        continue
                    }
                    if AXUIElementPerformAction(window.element, kAXRaiseAction as CFString) == .success { return app }
                }
            }
            return nil
        }.value
        guard let app, !app.isTerminated else { return false }
        return app.isActive || app.activate(options: [])
    }

    static func profile(_ label: String) -> (name: String?, plan: String)? {
        let clean = label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !clean.hasPrefix("More options"), !clean.hasPrefix("Usage:"),
              let plan = clean.split(separator: " ").last.map(String.init),
              ["Free","Pro","Max","Team","Enterprise"].contains(plan) else { return nil }
        let name = clean.dropLast(plan.count).trimmingCharacters(in: .whitespaces)
        return (name.isEmpty ? nil : name, plan)
    }

    static func email(in labels: [String]) -> String? {
        for label in labels {
            if let match = label.firstMatch(of: #/[a-zA-Z0-9._%+'-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/#) { return String(match.0) }
        }
        return nil
    }

    static func isAccountButton(role: String, labels: [String], hasPopup: Bool = false,
                                inFooter: Bool = false) -> Bool {
        guard role == "AXPopUpButton" || (role == "AXButton" && hasPopup) else { return false }
        let names = labels.map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
        guard !names.contains(where: { $0.hasPrefix("More options") || $0.hasPrefix("Usage:") }) else { return false }
        if inFooter { return true }
        return names.contains { name in
            ["Pro","Free","Max","Team","Enterprise"].contains { name == $0 || name.hasSuffix(" " + $0) }
        }
    }

    static func supported(_ url: URL?, nativeSettings: Bool = false) -> Bool {
        guard let url, url.scheme == "https", url.host == "claude.ai" else { return false }
        switch url.fragment ?? "" {
        case "", "settings/account", "settings/usage": return true
        // Claude's native Settings command opens a different pane in Chat and Code.
        case "settings/desktop", "settings/claude-code": return nativeSettings
        default: return false
        }
    }
}

// One worker owns the entire navigation. Never replay a press while waiting for
// Electron to redraw, or follow a changed account, conversation or window.
private struct ClaudeSession {
    let account: DesktopAccount
    let app: NSRunningApplication
    let scope: String
    let application: ClaudeView
    let window: ClaudeView
    let initial: URL
    let mode: ClaudeSync.Mode

    init?(_ account: DesktopAccount, app: NSRunningApplication, scope: String, mode: ClaudeSync.Mode) {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        let root = ClaudeView(element: element)
        let windows = (root.attribute(kAXWindowsAttribute) as? [AXUIElement] ?? []).map(ClaudeView.init)
        let focused = root.childAttribute(kAXFocusedWindowAttribute)
        guard let window = ([focused].compactMap { $0 } + windows).first(where: {
            $0.claudePage(nativeSettings: mode.allowsSettings) != nil
        }), let url = window.claudePage(nativeSettings: mode.allowsSettings)?.address else { return nil }
        self.account = account
        self.app = app
        self.scope = scope
        self.application = root
        self.window = window
        self.initial = url
        self.mode = mode
    }

    func valid() -> Bool {
        guard !Task.isCancelled, !app.isTerminated,
              Usage.claude(at: account.folder).scope == scope else { return false }
        if let focus = application.childAttribute(kAXFocusedWindowAttribute) {
            return CFEqual(focus.element, window.element)
        }
        return true
    }

    func web() -> ClaudeView? {
        guard valid(), let web = window.claudePage(nativeSettings: mode.allowsSettings),
              let url = web.address, ClaudeNavigation.supported(url, nativeSettings: mode.allowsSettings),
              url.path == initial.path, url.query == initial.query else { return nil }
        return web
    }

    func waitFor<T>(_ lookup: (ClaudeView) -> T?) async -> T? {
        for _ in 0..<18 {
            guard valid() else { return nil }
            if let page = web(), let result = lookup(page) { return result }
            try? await Task.sleep(for: .milliseconds(180))
        }
        return nil
    }

    func menu(_ page: ClaudeView) -> ClaudeView? {
        if let focus = application.childAttribute(kAXFocusedUIElementAttribute),
           ["AXGroup","AXMenu"].contains(focus.role), focus.name == "Account" { return focus }
        if let parent = page.accountButton?.childAttribute(kAXParentAttribute),
           let popup = parent.children.first(where: { $0.name == "Account" }) { return popup }
        return (page.sidebar ?? page).find(depth: 14) { $0.name == "Account" && ["AXGroup","AXMenu"].contains($0.role) }
    }

    // Only the verified Claude process's own application menu is eligible.
    private func openNativeSettings() -> Bool {
        guard let bar = application.childAttribute(kAXMenuBarAttribute),
              let claude = bar.children.first(where: { $0.role == "AXMenuBarItem" && $0.name == "Claude" }),
              let items = claude.children.first(where: { $0.role == "AXMenu" }),
              let settings = items.children.first(where: {
                  $0.role == "AXMenuItem" && ["Settings…", "Settings..."].contains($0.name)
              }), valid() else { return false }
        return settings.press()
    }

    func run() async -> String {
        let key = ClaudeSync.key(account.id, scope)
        var saved = UserDefaults.standard.data(forKey: key).flatMap {
            try? JSONDecoder().decode(ClaudeReading.self, from: $0)
        } ?? ClaudeReading()
        func save(_ reading: ClaudeReading) -> Bool {
            guard valid() else { return false }
            saved.include(reading)
            guard let data = try? JSONEncoder().encode(saved), valid() else { return false }
            UserDefaults.standard.set(data, forKey: key)
            return true
        }
        let stopped = "Sync stopped. Check the Claude window and signed-in account."
        let unavailable = "Couldn’t open Usage. Open Claude Chat with the sidebar visible and retry."
        let original = initial.fragment ?? ""
        // Passive reads must exit before any UI actions, including cleanup.
        if mode == .observe {
            guard let page = web() else { return "" }
            if original == "settings/usage", let panel = page.settings,
               let reading = ClaudeReading.parse(panel.labels(depth: 12), now: Date()) {
                _ = save(reading)
            } else if original.isEmpty, let profile = page.accountButton?.profile {
                let status = profile.plan == "Free" ? page.chatStatus() : nil
                _ = save(ClaudeReading(displayName: profile.name, plan: profile.plan, freeStatus: status))
            }
            if let popup = menu(page), let email = ClaudeNavigation.email(in: popup.labels(depth: 6)) {
                _ = save(ClaudeReading(email: email))
            }
            return ""
        }
        guard mode.allowsSettings || original.isEmpty else { return "" }
        var openedMenu = false
        var openedSettings = false
        var reusedEmail = false
        defer {
            if let page = web() {
                if openedSettings && original.isEmpty {
                    _ = page.settings?.control("Close")?.press()
                } else if page.address?.fragment == "settings/usage" {
                    switch original {
                    case "settings/account": _ = page.settings?.control("Account")?.press()
                    case "settings/claude-code": _ = page.settings?.control("Code")?.press()
                    case "settings/desktop": _ = page.settings?.control("Desktop app")?.press()
                    default: break
                    }
                } else if openedMenu, let menu = menu(page) {
                    if AXUIElementPerformAction(menu.element, kAXCancelAction as CFString) != .success {
                        _ = page.accountButton?.press()
                    }
                }
            }
        }
        if !original.isEmpty && saved.email == nil {
            guard web()?.settings?.control("Close")?.press() == true else { return unavailable }
        }
        if original.isEmpty || saved.email == nil {
            guard let page = await waitFor({ ($0.address?.fragment ?? "").isEmpty ? $0 : nil }) else { return stopped }
            let button = await waitFor { $0.accountButton }
            if let profile = button?.profile {
                let status = profile.plan == "Free" ? page.chatStatus() : nil
                guard save(ClaudeReading(displayName: profile.name, plan: profile.plan, freeStatus: status)) else { return stopped }
                if status != nil && saved.email != nil { return "" }
            }
            if menu(page) == nil {
                if let button {
                    guard valid(), button.press() else { return "Couldn’t open Claude’s account menu." }
                    openedMenu = true
                } else if mode.allowsSettings, saved.email != nil, let current = web(),
                          (current.address?.fragment ?? "").isEmpty, openNativeSettings() {
                    reusedEmail = true
                } else {
                    return page.sidebar == nil ? "Claude sidebar unavailable. Show the sidebar and retry." : "Claude account control unavailable."
                }
            }
            if !reusedEmail {
                let email = await waitFor { page in
                    guard let popup = self.menu(page) else { return nil as String? }
                    let email = popup.find(depth: 6) { node in
                        node.role == "AXStaticText" && ClaudeNavigation.email(in: node.labels(depth: 0)) != nil
                    }
                    return email.flatMap { ClaudeNavigation.email(in: $0.labels(depth: 0)) }
                }
                if let email {
                    guard save(ClaudeReading(email: email)) else { return stopped }
                } else if saved.displayName == nil && saved.email == nil { return stopped }
                if !mode.allowsSettings || saved.plan == "Free" { return "" }
                guard let settings = await waitFor({ menu($0)?.control("Settings") }),
                      valid(), settings.press() else { return "Couldn’t open Settings from Claude’s account menu." }
            }
            openedSettings = true
        }
        guard mode.allowsSettings else { return "" }
        if original != "settings/usage" || openedSettings {
            guard let button = await waitFor({ $0.settings?.control("Usage") }),
                  valid(), button.press() else { return unavailable }
        }
        guard let panel = await waitFor({ $0.address?.fragment == "settings/usage" ? $0.settings : nil })
        else { return unavailable }
        if original == "settings/usage" && !openedSettings, let refresh = panel.control("Refresh"), valid() {
            guard refresh.press() else { return unavailable }
            try? await Task.sleep(for: .milliseconds(800))
        }
        guard let reading = await waitFor({ page -> ClaudeReading? in
            guard page.address?.fragment == "settings/usage", let settings = page.settings else { return nil }
            return ClaudeReading.parse(settings.labels(depth: 12), now: Date())
        }), save(reading) else { return "Couldn’t read Claude’s English usage labels. Retry when Usage is available." }
        return reusedEmail ? "Usage synced using the saved email." : "Claude account and usage synced."
    }
}

final class ClaudeSync: ObservableObject {
    enum Mode {
        case observe, signIn, openAndSync
        var allowsSettings: Bool { self == .openAndSync }
    }

    @Published var message = ""
    @Published var running = false
    @Published var needsPermission = false
    private var task: Task<Void, Never>?
    private let trusted: () -> Bool
    private let askForAccess: () -> Void

    init(trusted: @escaping () -> Bool = { AXIsProcessTrusted() },
         askForAccess: @escaping () -> Void = ClaudeSync.showAccessPrompt) {
        self.trusted = trusted
        self.askForAccess = askForAccess
    }

    /// Shows the macOS prompt, which also lists Contextcrew in the Accessibility settings.
    static func showAccessPrompt() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    static func key(_ id: String, _ scope: String) -> String {
        "claudeReading." + id + "." + scope
    }

    static func cached(_ account: DesktopAccount) -> Usage {
        cached(id: account.id, folder: account.folder)
    }

    private static func cached(id: String, folder: URL) -> Usage {
        var usage = Usage.claude(at: folder)
        if let scope = usage.scope,
           let data = UserDefaults.standard.data(forKey: key(id, scope)),
           let reading = try? JSONDecoder().decode(ClaudeReading.self, from: data) {
            reading.apply(to: &usage)
        }
        return usage
    }

    static func cached(_ folders: [String: URL]) -> [String: Usage] {
        folders.reduce(into: [:]) { readings, entry in
            readings[entry.key] = cached(id: entry.key, folder: entry.value)
        }
    }

    func cancel() {
        task?.cancel()
        running = false
        needsPermission = false
        message = ""
    }

    @MainActor func start(_ account: DesktopAccount, app: NSRunningApplication? = nil,
                          mode: Mode = .observe, updated: @escaping @MainActor () -> Void = {}) {
        cancel()
        guard trusted() else {
            if mode == .observe { updated(); return }
            needsPermission = true
            message = "Turn on Contextcrew in Accessibility settings to sync Claude’s email and usage. If it is already on, remove it there and try again."
            updated()
            // Only a click on Open and sync may show the system prompt, never
            // automatic sign-in, scheduled refreshes or retries.
            if mode == .openAndSync { askForAccess() }
            task = Task { [weak self] in
                for _ in 0..<150 {
                    try? await Task.sleep(for: .seconds(2))
                    guard let self, !Task.isCancelled else { return }
                    if self.trusted() {
                        // The user asked for a full sync, so finish it without a second click.
                        self.start(account, app: app, mode: mode == .openAndSync ? mode : .observe, updated: updated)
                        return
                    }
                }
            }
            return
        }
        running = true
        message = mode == .observe ? "" : "Syncing Claude…"
        let candidates = app.map { [$0] } ?? NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
        let worker = Task.detached(priority: .userInitiated) { () -> String in
            let matches = candidates.filter { DesktopTarget.owns($0, client: .claude, data: account.folder) }
            guard matches.count == 1, let target = matches.first else { return "Open this Claude account to sync it." }
            let element = AXUIElementCreateApplication(target.processIdentifier)
            if mode != .observe {
                _ = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            }
            var requestedActivation = false
            for _ in 0..<(mode == .observe ? 1 : 32) {
                guard !Task.isCancelled, !target.isTerminated else { break }
                if let scope = Usage.claude(at: account.folder).scope {
                    var ready = true
                    if mode.allowsSettings {
                        // Claude can expose its UI in the background while ignoring presses.
                        let activate = !requestedActivation
                        ready = await MainActor.run {
                            guard !Task.isCancelled, !target.isTerminated else { return false }
                            if activate && !target.isActive {
                                _ = target.activate(options: [])
                                // macOS can ignore activate when another app, such as System Settings, is in front.
                                _ = AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                            }
                            return target.isActive
                        }
                        requestedActivation = true
                    }
                    if ready, let session = ClaudeSession(account, app: target, scope: scope, mode: mode) {
                        return await session.run()
                    }
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            return "Open Claude Chat in the signed-in window to sync."
        }
        task = Task {
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            running = false
            message = mode == .observe ? "" : result
            updated()
        }
    }
}
