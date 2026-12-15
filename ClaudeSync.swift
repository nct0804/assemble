import AppKit
import ApplicationServices

struct ClaudeReading: Codable {
    var email: String?
    var short: Limit?
    var weekly: Limit?
    var sampled: Date?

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
        guard let sampled else { return }
        let currentDate = usage.sampled ?? .distantPast
        let newer = currentDate > sampled
        func merge(_ live: Limit?, _ saved: Limit?) -> Limit? {
            guard let saved else { return live }
            if newer, let live {
                if let reset = saved.reset, reset <= currentDate { return live }
                return Limit(live.used, reset: saved.reset, inactive: saved.inactive && live.used == 0)
            }
            return saved
        }
        usage.short = merge(usage.short, short)
        usage.weekly = merge(usage.weekly, weekly)
        if !newer { usage.sampled = sampled }
    }
}

// Inspect only the visible account menu and Usage settings of the selected app.
// Never press controls or read text fields, conversation bodies or credentials.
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
        guard depth > 0, ["AXWindow","AXGroup","AXScrollArea","AXWebArea","AXSplitGroup","AXMenu"].contains(role)
        else { return nil }
        for child in children {
            if let result = child.find(depth: depth - 1, matching: matching) { return result }
        }
        return nil
    }

    func labels(depth: Int) -> [String] {
        if role == "AXStaticText" { return [attribute(kAXValueAttribute) as? String ?? name] }
        guard depth > 0, ["AXGroup","AXScrollArea","AXMenu","AXHeading","AXMenuItem"].contains(role)
        else { return [] }
        return children.flatMap { $0.labels(depth: depth - 1) }
    }

    static func read(pid: pid_t) -> ClaudeReading? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard let window = (ClaudeView(element: app).attribute(kAXWindowsAttribute) as? [AXUIElement])?.first,
              let web = ClaudeView(element: window).find(depth: 6, matching: { $0.role == "AXWebArea" })
        else { return nil }
        let url = web.attribute(kAXURLAttribute) as? URL
        if url?.host == "claude.ai", url?.fragment == "settings/usage",
           let settings = web.find(depth: 5, matching: { $0.name == "Settings" }) {
            return ClaudeReading.parse(settings.labels(depth: 12), now: Date())
        }
        guard let sidebar = web.find(depth: 6, matching: { $0.name == "Sidebar" }),
              let menu = sidebar.find(depth: 5, matching: { $0.name == "Account" }),
              let email = menu.labels(depth: 4).first(where: { $0.wholeMatch(of: #/[^\s@]+@[^\s@]+\.[^\s@]+/#) != nil })
        else { return nil }
        return ClaudeReading(email: email)
    }
}

final class ClaudeSync: ObservableObject {
    @Published var message = ""
    @Published var running = false
    private var task: Task<Void, Never>?

    static func key(_ account: DesktopAccount, _ scope: String) -> String {
        "claudeReading." + account.id + "." + scope
    }

    static func cached(_ account: DesktopAccount) -> Usage {
        var usage = Usage.claude(at: account.folder)
        if let scope = usage.scope,
           let data = UserDefaults.standard.data(forKey: key(account, scope)),
           let reading = try? JSONDecoder().decode(ClaudeReading.self, from: data) {
            reading.apply(to: &usage)
        }
        return usage
    }

    func cancel() {
        task?.cancel()
        running = false
        message = ""
    }

    @MainActor func start(_ account: DesktopAccount, app: NSRunningApplication) {
        cancel()
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            message = "Allow Switchin’ in Privacy & Security → Accessibility, then retry."
            return
        }
        running = true
        message = "Open Claude’s account menu, then Settings → Usage."
        task = Task {
            defer { if !Task.isCancelled { running = false } }
            var collected = ClaudeReading()
            var scope: String?
            for _ in 0..<90 {
                guard !Task.isCancelled, !app.isTerminated else { return }
                if app.isActive {
                    let pid = app.processIdentifier
                    let (current, reading) = await Task.detached {
                        (Usage.claude(at: account.folder).scope, ClaudeView.read(pid: pid))
                    }.value
                    guard !Task.isCancelled, !app.isTerminated else { return }
                    guard let current, scope == nil || scope == current else {
                        message = "Couldn’t confirm the same signed-in profile. Sign in and retry."
                        return
                    }
                    scope = current
                    if let reading {
                        if let email = reading.email { collected.email = email }
                        if let date = reading.sampled {
                            collected.short = reading.short
                            collected.weekly = reading.weekly
                            collected.sampled = date
                        }
                        if collected.email != nil, collected.sampled != nil,
                           let data = try? JSONEncoder().encode(collected) {
                            UserDefaults.standard.set(data, forKey: Self.key(account, current))
                            message = "Claude account and usage synced."
                            return
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
            message = "Sync timed out. Keep the account menu and Usage page open for a few seconds each."
        }
    }
}
