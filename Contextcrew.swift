import AppKit
import Carbon
import SwiftUI
import UserNotifications

enum Client: String, Codable, CaseIterable {
    case codex, claude

    var title: String { self == .codex ? "Codex" : "Claude" }
    var configKey: String { self == .codex ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR" }
}

struct Profile: Codable {
    let id: UUID
    let client: Client

    var directory: URL {
        Storage.folder.appendingPathComponent("Profiles").appendingPathComponent(id.uuidString)
    }
}

func activeInstance<T: Equatable>(running: [T], foreground: T?, previous: T?) -> T? {
    if let foreground, running.contains(foreground) { return foreground }
    if let previous, running.contains(previous) { return previous }
    return running.count == 1 ? running.first : nil
}

final class MenuApp: NSObject, NSApplicationDelegate, NSPopoverDelegate, ObservableObject, UNUserNotificationCenterDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let sync = ClaudeSync()
    @MainActor lazy var queue = ContinuationQueue()
    @MainActor lazy var tasks = TaskStore()
    private let popover = NSPopover()
    @Published private(set) var popoverOpen = false
    private var popoverAnchor: NSWindow?
    private var shortcut: EventHotKeyRef?
    private var shortcutHandler: EventHandlerRef?
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var activeIDs: [Client:String] = [:]
    @Published private(set) var selected = UserDefaults.standard.dictionary(forKey: "selectedDesktop") as? [String:String] ?? [:]
    private var tracked: [Client:NSRunningApplication] = [:]
    @Published private(set) var usage: [String:Usage] = [:]
    @Published private(set) var refreshingUsage = false
    @Published private(set) var refreshingClaudeUsage = false
    @Published var claudeUsageMessage = ""
    private(set) var usageRefreshStarted = Date.distantPast
    private var refreshAgain = false
    @Published private(set) var switchingCodex = false
    private var afterRefresh: (() -> Void)?
    @Published private(set) var usageRemindersEnabled = UserDefaults.standard.bool(forKey: "usageRemindersEnabled")
    @Published private(set) var requestingNotificationPermission = false
    @Published private(set) var usageReminderError = ""
    private var usageReminderTimer: Timer?
    private var claudeMonitorTask: Task<Void, Never>?

    @MainActor private func monitorClaudeUsage() {
        claudeMonitorTask?.cancel()
        claudeMonitorTask = Task { [weak self] in
            var monitor = ClaudeUsageMonitor()
            while !Task.isCancelled {
                guard let folders = self?.accounts(for: .claude).map(\.folder) else { return }
                let changes = await Task.detached(priority: .utility) { [monitor] in
                    var next = monitor
                    let changed = next.changedFolders(folders)
                    return (next, changed)
                }.value
                monitor = changes.0
                guard !Task.isCancelled else { return }
                // Read the latest account and cache after the metadata check.
                for account in self?.accounts(for: .claude) ?? [] where changes.1.contains(account.folder) {
                    self?.usage[account.id] = ClaudeSync.cached(account)
                }
                try? await Task.sleep(for: .seconds(30), tolerance: .seconds(3))
            }
        }
    }

    func accounts(for client: Client) -> [DesktopAccount] {
        let all = registeredAccounts(for: client)
        guard client == .codex else { return all }
        var seen = Set<CodexIdentity>()
        return all.filter { account in
            guard let identity = usage[account.id]?.codexIdentity else { return true }
            return seen.insert(identity).inserted
        }
    }

    private func registeredAccounts(for client: Client) -> [DesktopAccount] {
        [DesktopAccount(client: client, profile: nil)] + profiles.filter { $0.client == client }
            .map { DesktopAccount(client: client, profile: $0) }
    }

    func averageRemaining(for client: Client, window: UsageWindow, at now: Date) -> Double? {
        window.averageRemaining(in: accounts(for: client).compactMap { usage[$0.id] }, at: now)
    }

    @MainActor private func refreshClaudeCards() {
        for account in accounts(for: .claude) {
            usage[account.id] = ClaudeSync.cached(account)
        }
    }

    private var claudeCodeAsked = Date.distantPast

    @MainActor private func askClaudeCode() async {
        claudeCodeAsked = Date()
        let folders = accounts(for: .claude).map(\.folder)
        let reading = await Task.detached(priority: .utility) {
            ClaudeCodeUsage.refresh(for: Set(folders.compactMap { Usage.claude(at: $0).scope }))
        }.value
        guard let reading else { return }
        for account in accounts(for: .claude) where Usage.claude(at: account.folder).scope == reading.scope {
            ClaudeSync.save(reading, for: account.id)
            usage[account.id] = ClaudeSync.cached(account)
        }
    }

    @MainActor func refreshClaudeUsage() {
        guard !refreshingClaudeUsage else { return }
        let folders = accounts(for: .claude).reduce(into: [String: URL]()) { folders, account in
            folders[account.id] = account.folder
        }
        let previous = usage
        refreshingClaudeUsage = true
        claudeUsageMessage = ""
        Task {
            await askClaudeCode()
            let readings = await Task.detached(priority: .utility) { ClaudeSync.cached(folders) }.value
            let current = accounts(for: .claude)
            var updated = 0
            var latest: Date?
            for account in current {
                let id = account.id
                // Preserve newer readings applied while the disk reads were in progress.
                if let reading = readings[id], usage[id] == previous[id] { usage[id] = reading }
                guard let reading = usage[id], let date = reading.sampled ?? reading.freeStatus?.checked else { continue }
                latest = max(latest ?? date, date)
                if date > (previous[id]?.sampled ?? previous[id]?.freeStatus?.checked ?? .distantPast) {
                    updated += 1
                }
            }
            if updated > 0 {
                claudeUsageMessage = "New readings for \(updated) of \(current.count) Claude accounts."
            } else if let latest, Date().timeIntervalSince(latest) < 300 {
                claudeUsageMessage = "Claude readings are up to date."
            } else {
                claudeUsageMessage = "No newer Claude readings. For a new one, choose Open and sync in Settings."
            }
            refreshingClaudeUsage = false
        }
    }

    @MainActor func syncClaude(_ account: DesktopAccount, app: NSRunningApplication? = nil,
                               mode: ClaudeSync.Mode = .observe) {
        refreshClaudeCards()
        sync.start(account, app: app, mode: mode) { [weak self] in
            guard let self else { return }
            self.refreshClaudeCards()
            if mode == .signIn { self.showPopover() }
        }
    }

    @MainActor func refreshUsage() {
        refreshClaudeCards()
        // Opening the popover again and again must not start Claude Code every time.
        if Date().timeIntervalSince(claudeCodeAsked) >= 60 { Task { await askClaudeCode() } }
        guard !switchingCodex else { return }
        guard !refreshingUsage else { refreshAgain = true; return }
        refreshingUsage = true
        usageRefreshStarted = Date()
        let accounts = registeredAccounts(for: .codex)
        let codexApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID)
        Task {
            let primary = DesktopAccount(client: .codex, profile: nil)
            let live = await Task.detached(priority: .utility) { primary.readUsage(codexApp: codexApp) }.value
            let readings = await withTaskGroup(of: (String, Usage).self) { group in
                for account in accounts where account.id != primary.id {
                    group.addTask {
                        await withCheckedContinuation { continuation in
                            DispatchQueue.global(qos: .utility).async {
                                continuation.resume(returning: (account.id, account.readUsage(codexApp: codexApp, active: live.codexIdentity)))
                            }
                        }
                    }
                }
                var readings = [primary.id: live]
                for await (id, reading) in group { readings[id] = reading }
                return readings
            }
            // Slow Codex reads must not replace newer Claude readings or a new card.
            let currentIDs = Set(registeredAccounts(for: .codex).map(\.id))
            for (id, reading) in readings where currentIDs.contains(id) {
                usage[id] = reading
            }
            if live.codexIdentity == nil { activeIDs[.codex] = nil }
            else { discover(.codex) }
            if !refreshAgain && !switchingCodex { await notifyAboutLowUsage() }
            refreshingUsage = false
            if let start = afterRefresh {
                afterRefresh = nil
                start()
                return
            }
            if refreshAgain {
                refreshAgain = false
                refreshUsage()
            }
        }
    }

    @MainActor func setUsageReminders(_ enabled: Bool) {
        usageReminderError = ""
        if !enabled {
            usageRemindersEnabled = false
            defaults.set(false, forKey: "usageRemindersEnabled")
            scheduleUsageReminders()
            return
        }
        requestingNotificationPermission = true
        Task {
            defer { requestingNotificationPermission = false }
            do {
                guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) else {
                    usageReminderError = "Allow Contextcrew notifications in System Settings to enable reminders."
                    return
                }
                usageRemindersEnabled = true
                defaults.set(true, forKey: "usageRemindersEnabled")
                scheduleUsageReminders()
                refreshUsage()
            } catch {
                usageReminderError = "Couldn’t enable notifications. Try again."
            }
        }
    }

    private func scheduleUsageReminders() {
        usageReminderTimer?.invalidate()
        usageReminderTimer = nil
        guard usageRemindersEnabled else { return }
        usageReminderTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.usageRemindersEnabled else { return }
                self.refreshUsage()
            }
        }
    }

    @MainActor private func notifyAboutLowUsage() async {
        guard usageRemindersEnabled else { return }
        let key = "notifiedLowUsageWindows"
        var notified = Set(defaults.stringArray(forKey: key) ?? [])
        let now = Date()
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard usageRemindersEnabled else { return }
        guard settings.authorizationStatus == .authorized else {
            usageReminderError = "Allow Contextcrew notifications in System Settings to receive reminders."
            return
        }
        usageReminderError = ""
        for client in Client.allCases {
            for window in UsageWindow.allCases {
                guard usageRemindersEnabled, !refreshAgain else { return }
                let id = "\(client.rawValue).\(window.rawValue)"
                guard let remaining = averageRemaining(for: client, window: window, at: now) else { continue }
                if !LowUsageReminder.isLow(remaining) {
                    if notified.remove(id) != nil { defaults.set(notified.sorted(), forKey: key) }
                    continue
                }
                guard !notified.contains(id) else { continue }
                let content = UNMutableNotificationContent()
                content.title = "\(client.title) allowance is low"
                // Same direction as the bars, which show used allowance unless the setting is on.
                let showRemaining = defaults.bool(forKey: "showRemaining")
                let percent = Int((showRemaining ? remaining : 100 - remaining).rounded())
                content.body = "\(window.title) allowance averages \(percent)% \(showRemaining ? "remaining" : "used")."
                do {
                    try await center.add(UNNotificationRequest(identifier: "low-usage.\(id)", content: content, trigger: nil))
                    notified.insert(id)
                    defaults.set(notified.sorted(), forKey: key)
                } catch {
                    usageReminderError = "Couldn’t deliver a reminder. Check Contextcrew notifications in System Settings."
                }
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func select(_ account: DesktopAccount) {
        guard selected[account.client.rawValue] != account.id else { return }
        selected[account.client.rawValue] = account.id
        defaults.set(selected, forKey: "selectedDesktop")
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let client = Client.allCases.first(where: { $0.bundleID == app.bundleIdentifier }) else { return }
        if notification.name == NSWorkspace.didTerminateApplicationNotification {
            guard tracked[client] == app else { return }
            tracked[client] = nil
            activeIDs[client] = nil
            discover(client)
        } else {
            track(app, for: client)
        }
    }

    // A provider can have several independent desktop processes. Never pick
    // the first one just because it happened to be enumerated first.
    func discover(_ client: Client) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: client.bundleID)
            .filter { !$0.isTerminated }
        let candidate = activeInstance(running: apps, foreground: apps.first(where: { $0.isActive }),
                                       previous: tracked[client])
        if let candidate { track(candidate, for: client) }
    }

    private func track(_ app: NSRunningApplication, for client: Client) {
        if tracked[client] != app {
            tracked[client] = app
            activeIDs[client] = nil
        } else if activeIDs[client] != nil { return }
        let candidates = [DesktopAccount(client: client, profile: nil)] +
            profiles.filter { $0.client == client }.map { DesktopAccount(client: client, profile: $0) }
        DispatchQueue.global(qos: .userInitiated).async {
            let matches = candidates.filter { DesktopTarget.owns(app, client: client, data: $0.folder) }
            DispatchQueue.main.async {
                guard self.tracked[client] == app, !app.isTerminated,
                      matches.count == 1, let account = matches.first,
                      account.profile.map({ profile in self.profiles.contains { $0.id == profile.id } }) ?? true
                else { return }
                if client == .codex && (self.switchingCodex || self.usage[account.id]?.codexIdentity == nil) { return }
                self.activeIDs[client] = account.id
                if client == .codex { self.select(account) }
            }
        }
    }

    var isShowing: Bool { popover.isShown }

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            showPopover(anchoredTo: button)
        }
    }

    private func showPopover(anchoredTo view: NSView) {
        for client in Client.allCases { discover(client) }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    // macOS can hide a status item for lack of space while still reporting it as visible.
    private func showPopover() {
        guard !popover.isShown, let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSEvent.mouseLocation)
        }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let anchor = NSWindow(
            contentRect: NSRect(x: max(frame.midX, frame.maxX - 220), y: frame.maxY - 5, width: 1, height: 1),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        anchor.isReleasedWhenClosed = false
        anchor.backgroundColor = .clear
        anchor.isOpaque = false
        anchor.hasShadow = false
        anchor.ignoresMouseEvents = true
        anchor.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        guard let view = anchor.contentView else { return }
        popoverAnchor = anchor
        anchor.orderFront(nil)
        showPopover(anchoredTo: view)
        if !popover.isShown { discardPopoverAnchor() }
    }

    private func discardPopoverAnchor() {
        popoverAnchor?.orderOut(nil)
        popoverAnchor = nil
    }

    func popoverWillShow(_ notification: Notification) { popoverOpen = true }

    func popoverDidClose(_ notification: Notification) {
        popoverOpen = false
        discardPopoverAnchor()
    }

    private func registerOpenShortcut() {
        let target = GetApplicationEventTarget()
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(target, { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<MenuApp>.fromOpaque(context).takeUnretainedValue()
            app.showPopover()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &shortcutHandler)
        guard handlerStatus == noErr else { return }
        let identifier = EventHotKeyID(signature: 0x41534D42, id: 1) // ASMB
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | shiftKey | cmdKey),
                                         identifier, target, 0, &shortcut)
        if status != noErr {
            if let shortcutHandler { RemoveEventHandler(shortcutHandler) }
            shortcutHandler = nil
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    @Published private(set) var switchingClaude = false

    @MainActor func openClaudeSession(_ session: LocalSession) async throws -> Bool {
        guard !switchingClaude, adding != .claude else {
            throw DesktopFailure("Finish the Claude account change and try again.")
        }
        let accounts = accounts(for: .claude)
        if await ClaudeNavigation.focusOpenCodeSession(session, accounts: accounts) { return true }
        let candidates = await Task.detached(priority: .userInitiated) {
            accounts.compactMap { account -> (DesktopAccount, ClaudeWorkspace.Index, String)? in
                let projects = account.profile?.directory.appendingPathComponent("projects") ?? ClaudeWorkspace.standard
                let root = projects.resolvingSymlinksInPath().standardizedFileURL.path
                guard session.file.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root + "/"),
                      let scope = Usage.claude(at: account.folder).scope,
                      !ClaudeSync.cached(account).isFreePlan else { return nil }
                let index = ClaudeWorkspace.Index(desktop: account.folder, scope: scope)
                guard let id = try? index.continuationID(cliID: session.uuid, workspace: session.workspace) else { return nil }
                return (account, index, id)
            }
        }.value
        guard let (account, index, id) = candidates.first(where: { $0.0.id == activeIDs[.claude] })
            ?? candidates.first(where: { $0.0.id == selected[Client.claude.rawValue] })
            ?? (candidates.count == 1 ? candidates.first : nil) else {
            if candidates.isEmpty { return false }
            throw DesktopFailure("More than one Claude account has this session. Open the account you want and try again.")
        }
        let app = try await withCheckedThrowingContinuation { continuation in
            openClaude(account) { continuation.resume(with: $0) }
        }
        guard !app.isTerminated,
              NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
                .filter({ !$0.isTerminated }) == [app],
              let bundle = app.bundleURL,
              index.containsOpenSession(localID: id, cliID: session.uuid, workspace: session.workspace),
              let link = URL(string: "claude://code/continue?session=\(id)") else {
            throw DesktopFailure("Couldn’t verify the selected session in Claude Desktop after opening the account.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.open([link], withApplicationAt: bundle, configuration: configuration) { _, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
        return true
    }

    @MainActor func openClaude(_ account: DesktopAccount, restart: NSRunningApplication? = nil,
                               completion: @escaping (Result<NSRunningApplication, Error>) -> Void) {
        guard !switchingClaude, adding != .claude else {
            completion(.failure(DesktopFailure("A Claude account change is already in progress.")))
            return
        }
        let workspace = ClaudeWorkspace(projects: ClaudeWorkspace.standard, profile: account.profile?.directory)
        let scope = Usage.claude(at: account.folder).scope
        if let expected = usage[account.id]?.scope, expected != scope {
            refreshUsage()
            completion(.failure(DesktopFailure("Claude account changed. Check the refreshed list and retry.")))
            return
        }
        do { try workspace.validate() }
        catch { completion(.failure(error)); return }

        switchingClaude = true
        signInError = ""
        sync.cancel()
        let accounts = accounts(for: .claude)
        let sources = accounts.compactMap { other -> ClaudeWorkspace.Index? in
            guard other.id != account.id, let scope = Usage.claude(at: other.folder).scope else { return nil }
            if let profile = other.profile {
                let link = profile.directory.appendingPathComponent("projects")
                guard (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == workspace.projects.path else { return nil }
            }
            return ClaudeWorkspace.Index(desktop: other.folder, scope: scope)
        }
        let prepare = {
            try workspace.prepare()
            if let scope {
                let index = ClaudeWorkspace.Index(desktop: account.folder, scope: scope)
                try workspace.seed(index, from: sources)
            }
        }
        let finish: (Result<NSRunningApplication, Error>) -> Void = { result in
            self.switchingClaude = false
            if case let .success(app) = result {
                if let scope, Usage.claude(at: account.folder).scope != scope {
                    self.activeIDs[.claude] = nil
                    completion(.failure(DesktopFailure("Claude reopened with a different account. Refresh and retry.")))
                    return
                }
                self.select(account)
                self.track(app, for: .claude)
            }
            completion(result)
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID)
        Task {
            let managed = await Task.detached(priority: .userInitiated) {
                running.filter { app in
                    accounts.contains { DesktopTarget.owns(app, client: .claude, data: $0.folder) }
                }
            }.value
            if managed.count != running.filter({ !$0.isTerminated }).count {
                finish(.failure(DesktopFailure("Close unrecognized Claude windows before switching.")))
                return
            }
            if let restart, !managed.contains(restart) {
                finish(.failure(DesktopFailure("Couldn’t verify the new Claude window.")))
                return
            }
            let target = account.profile.map { DesktopTarget(client: .claude, directory: $0.directory) }
            DesktopTarget.activate(client: .claude, data: account.folder, environment: target?.environment,
                                   replacing: managed, beforeLaunch: prepare, forceRestart: restart != nil,
                                   confirmRestart: restart == nil,
                                   completion: finish)
        }
    }

    @MainActor func openCodex(_ account: DesktopAccount, completion: @escaping (Error?) -> Void) {
        guard !switchingCodex, adding != .codex else {
            completion(DesktopFailure("A Codex account change is already in progress."))
            return
        }
        switchingCodex = true
        signInError = ""
        let clicked = usage[account.id]?.codexIdentity
        let start = {
            self.beginCodexSwitch(account, clicked: clicked, completion: completion)
        }
        if refreshingUsage { afterRefresh = start } else { start() }
    }

    @MainActor private func beginCodexSwitch(_ account: DesktopAccount, clicked: CodexIdentity?,
                                            completion: @escaping (Error?) -> Void) {
        let desktop = DesktopAccount(client: .codex, profile: nil)
        let finish: @MainActor (Error?) -> Void = { error in
            self.switchingCodex = false
            self.refreshAgain = false
            self.refreshUsage()
            completion(error)
        }
        let current = usage[desktop.id]?.codexIdentity
        let launch: @MainActor (CodexSwitch?, Profile?) -> Void = { change, backup in
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Client.codex.bundleID)
            let prepare: (() throws -> Void)? = change.map { operation in
                return {
                    try operation.install {
                        try DispatchQueue.main.sync {
                            if let backup, !self.profiles.contains(where: { $0.id == backup.id }) {
                                try self.save(self.profiles + [backup])
                            }
                        }
                    }
                    DispatchQueue.main.sync {
                        self.activeIDs[.codex] = nil
                        if let backup { self.usage[backup.id.uuidString] = self.usage[desktop.id] }
                        self.usage[desktop.id] = self.usage[account.id]
                    }
                }
            }
            DesktopTarget.activate(client: .codex, data: desktop.folder, replacing: running,
                                   beforeLaunch: prepare, forceRestart: change != nil, confirmRestart: true) { result in
                Task { @MainActor in
                    switch result {
                    case .success(let app):
                        self.track(app, for: .codex)
                        finish(nil)
                    case .failure(let error): finish(error)
                    }
                }
            }
        }
        guard let profile = account.profile else { launch(nil, nil); return }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Client.codex.bundleID),
              let expected = usage[account.id]?.codexIdentity, clicked == nil || clicked == expected,
              current != nil || usage[desktop.id]?.signedOut == true else {
            finish(DesktopFailure("Couldn’t verify both accounts. Refresh or sign in again."))
            return
        }
        if current == expected { launch(nil, nil); return }
        let backup = profiles.first { $0.client == .codex && current != nil && usage[$0.id.uuidString]?.codexIdentity == current }
            ?? Profile(id: UUID(), client: .codex)
        let operation = CodexSwitch(home: CodexSwitch.standard, target: profile.directory,
                                    backup: backup.directory, expected: expected, outgoing: current,
                                    identify: { try CodexIdentity.read(home: $0, app: app) })
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try operation.preflight() }.value
                launch(operation, backup)
            } catch { finish(error) }
        }
    }

    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.autosaveName = "Contextcrew"
        if let button = item.button {
            button.toolTip = "Contextcrew"
            button.setAccessibilityLabel("Contextcrew")
            let icon = Bundle.main.url(forResource: "MenuMark", withExtension: "pdf")
                .flatMap { NSImage(contentsOf: $0) }
                ?? NSImage(systemSymbolName: "square.stack", accessibilityDescription: nil)
            icon?.isTemplate = true
            icon?.size = NSSize(width: 16, height: 16)
            button.image = icon
        }
        if let data = defaults.data(forKey: "profiles") {
            do {
                profiles = try JSONDecoder().decode([Profile].self, from: data)
            } catch {
                NSAlert(error: error).runModal()
                NSApp.terminate(nil)
                return
            }
        }
        item.button?.target = self
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(workspaceChanged), name: event, object: nil)
        }
        item.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: AccountsView(owner: self, sync: sync))
        UNUserNotificationCenter.current().delegate = self
        scheduleUsageReminders()
        monitorClaudeUsage()
        registerOpenShortcut()
        showPopover()
        if let account = accounts(for: .claude).first(where: { $0.id == selected[Client.claude.rawValue] }),
           (ClaudeSync.cached(account).email == nil || ClaudeSync.cached(account).plan == "Free"),
           !NSRunningApplication.runningApplications(withBundleIdentifier: Client.claude.bundleID).isEmpty {
            syncClaude(account)
        }
    }

    private func save(_ updated: [Profile]) throws {
        defaults.set(try JSONEncoder().encode(updated), forKey: "profiles")
        profiles = updated
    }

    @Published private(set) var adding: Client?
    @Published var signInError = ""
    private var pending: Profile?
    private var loginProcess: Process?
    private var claudeWait: Task<Void, Never>?

    func cancelSignIn() {
        if let claudeWait {
            claudeWait.cancel()
            return
        }
        clearSignIn()
    }

    private func clearSignIn() {
        pending = nil
        adding = nil
        claudeWait = nil
        if let loginProcess, loginProcess.isRunning { loginProcess.terminate() }
        loginProcess = nil
    }

    private func finishSignIn(_ profile: Profile, failure: String? = nil) {
        guard pending?.id == profile.id else { return }
        cancelSignIn()
        if let failure { signInError = failure; return }
        do {
            try save(profiles + [profile])
            discover(profile.client)
            if profile.client == .codex { showPopover() }
        } catch { signInError = "Couldn’t save the account in Contextcrew." }
    }

    @MainActor private func addClaude(_ profile: Profile) async {
        let login = ClaudeLogin(target: DesktopTarget(client: .claude, directory: profile.directory),
                                accounts: accounts(for: .claude),
                                preferredID: activeIDs[.claude] ?? selected[Client.claude.rawValue])
        let running = login.running()
        var previous: DesktopAccount?
        var window: NSRunningApplication?
        do {
            previous = try await Task.detached { try login.previousAccount(in: running) }.value
            try Task.checkCancellation()
            let app = try await login.launch(replacing: running)
            window = app
            for _ in 0..<300 {
                try Task.checkCancellation()
                guard login.exclusive(app) else {
                    throw DesktopFailure("The Claude sign-in window closed or another copy opened. Retry from Contextcrew.")
                }
                let scope = await Task.detached { Usage.claude(at: login.target.data).scope }.value
                try Task.checkCancellation()
                if let scope {
                    guard login.exclusive(app), login.target.owns(app) else {
                        throw DesktopFailure("Couldn’t verify the Claude sign-in window.")
                    }
                    guard !login.accounts.contains(where: { Usage.claude(at: $0.folder).scope == scope }) else {
                        throw DesktopFailure("This Claude account and organization are already listed.")
                    }
                    try save(profiles + [profile])
                    clearSignIn()
                    let account = DesktopAccount(client: .claude, profile: profile)
                    refreshClaudeCards()
                    openClaude(account, restart: app) { result in
                        switch result {
                        case .success(let instance): self.syncClaude(account, app: instance, mode: .signIn)
                        case .failure(let error):
                            self.signInError = error.localizedDescription
                            self.showPopover()
                        }
                    }
                    return
                }
                try await Task.sleep(for: .seconds(2))
            }
            throw DesktopFailure("Claude sign-in timed out. Try again.")
        } catch {
            guard pending?.id == profile.id else { return }
            let reason = Task.isCancelled ? "" : error.localizedDescription
            // Cancellation must not cancel the cleanup that restores the prior window.
            let cleanup = Task { @MainActor in try await login.restore(previous, closing: window) }
            do {
                try await cleanup.value
                signInError = reason
            } catch {
                signInError = [reason, error.localizedDescription].filter { !$0.isEmpty }.joined(separator: " ")
            }
            clearSignIn()
        }
    }

    @MainActor func addAccount(_ client: Client) {
        guard pending == nil, !switchingCodex, !switchingClaude else { return }
        signInError = ""
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client.bundleID) else {
            signInError = "Install \(client.title) Desktop first."
            return
        }
        let profile = Profile(id: UUID(), client: client)
        do {
            try FileManager.default.createDirectory(at: profile.directory.deletingLastPathComponent(),
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try FileManager.default.createDirectory(at: profile.directory,
                withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { signInError = "Couldn’t create a private account folder."; return }
        pending = profile
        adding = client
        if client == .claude {
            sync.cancel()
            claudeWait = Task { @MainActor in await self.addClaude(profile) }
            return
        }

        let process = Process()
        loginProcess = process
        let launch: @MainActor @Sendable (URL) -> Bool = { url in
            self.pending?.id == profile.id && NSWorkspace.shared.open(url)
        }
        let finish: @MainActor @Sendable (String?) -> Void = { reason in
            self.finishSignIn(profile, failure: reason)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let server = CodexServer(root: profile.directory, app: app, process: process)
            defer { server.stop() }
            do {
                try server.signIn { url in
                    DispatchQueue.main.sync { launch(url) }
                }
                server.stop()
                // Confirm a new process can recover this account after the callback.
                let snapshot = Usage.codex(root: profile.directory, app: app)
                guard let email = snapshot.email, !email.isEmpty else {
                    throw DesktopFailure("Codex couldn’t verify the new sign-in. Please retry.")
                }
                DispatchQueue.main.async { finish(nil) }
            } catch {
                let reason = (error as? DesktopFailure)?.errorDescription ?? "Codex browser sign-in failed. Please retry."
                DispatchQueue.main.async { finish(reason) }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let shortcutHandler { RemoveEventHandler(shortcutHandler) }
        claudeMonitorTask?.cancel()
        cancelSignIn()
    }

    func remove(_ profile: Profile) throws {
        guard !switchingCodex, !switchingClaude, adding != .claude else { throw DesktopFailure("Wait for the account switch to finish.") }
        try save(profiles.filter { $0.id != profile.id })
        usage[profile.id.uuidString] = nil
        if activeIDs[profile.client] == profile.id.uuidString { activeIDs[profile.client] = nil }
        if selected[profile.client.rawValue] == profile.id.uuidString {
            selected[profile.client.rawValue] = nil
            defaults.set(selected, forKey: "selectedDesktop")
        }
    }

}

#if !TESTING
@main
struct Contextcrew {
    static func main() {
        Storage.adoptEarlierData()
        let app = NSApplication.shared
        let delegate = MenuApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
