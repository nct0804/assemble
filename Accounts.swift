import SwiftUI

struct DesktopAccount: Identifiable {
    let client: Client
    let profile: Profile?
    var id: String { profile?.id.uuidString ?? client.rawValue }
    var folder: URL {
        if let profile { return DesktopTarget(client: client, directory: profile.directory).data }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/" + client.title)
    }

    func readUsage(codexApp: URL?, active: CodexIdentity? = nil) -> Usage {
        if client == .claude { return ClaudeSync.cached(self) }
        guard let codexApp else { return Usage() }
        let root = profile?.directory ?? CodexSwitch.standard
        return Usage.codex(root: root, app: codexApp, skipLimitsFor: active)
    }
}

struct Meter: View {
    let title: String
    let limit: Limit?
    let now: Date
    @AppStorage("remaining") private var remaining = false
    @AppStorage("showClock") private var showClock = true

    var body: some View {
        let expired = (limit?.reset ?? .distantFuture) <= now
        let used = expired ? nil : limit?.used
        let percent = used.map { remaining ? 100 - $0 : $0 }
        let color: Color = (used ?? 0) >= 90 ? .red : (used ?? 0) >= 70 ? .orange : .teal
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Text(title).fontWeight(.semibold)
                Text(percent.map { "\($0)% " + (remaining ? "left" : "used") } ?? "—")
                    .foregroundStyle(.secondary)
                Spacer()
                if let limit, let reset = limit.reset, !expired {
                    if showClock {
                        Text("Resets \(reset, format: .dateTime.weekday(.abbreviated).hour().minute())")
                            .foregroundStyle(.secondary)
                    }
                } else if !expired, let estimate = limit?.estimatedReset, estimate > now {
                    if showClock {
                        Text("Est. \(estimate, format: .dateTime.weekday(.abbreviated).hour().minute())")
                            .foregroundStyle(.secondary)
                    }
                } else if limit?.inactive == true {
                    Text("Starts on first message").foregroundStyle(.secondary)
                } else {
                    Text(expired ? "Refresh due" : "Reset unavailable").foregroundStyle(.secondary)
                }
            }.font(.system(size: 11)).monospacedDigit()
            if let percent {
                GeometryReader { track in
                    Capsule().fill(.primary.opacity(0.09))
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: track.size.width * CGFloat(percent) / 100)
                        }
                }
                .frame(height: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue("\(percent) percent " + (remaining ? "remaining" : "used"))
            } else {
                Capsule().strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(height: 4).accessibilityLabel("Usage unavailable")
            }

        }
    }
}

struct AccountsView: View {
    private enum Section: String, CaseIterable {
        case accounts = "Accounts", sessions = "Sessions", settings = "Settings"
    }

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var owner: MenuApp
    @ObservedObject var sync: ClaudeSync
    @AppStorage("provider") private var client: Client = .codex
    @AppStorage("maskEmails") private var mask = false
    @AppStorage("refreshMinutes") private var minutes = 5
    @AppStorage("remaining") private var remaining = false
    @AppStorage("showClock") private var showClock = true
    @State private var section = Section.accounts
    @AppStorage("discoverSessions") private var discoverSessions = true
    @AppStorage("showSessionTitles") private var showSessionTitles = true
    @State private var editing: DesktopAccount?
    @State private var removing = false
    @State private var confirmClaude = false
    @State private var error = ""
    @State private var opening: String?
    @State private var hoveredAccountID: String?
    @State private var now = Date()
    private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var accounts: [DesktopAccount] {
        owner.accounts(for: client)
    }

    private func allowanceSummary(_ provider: Client) -> String {
        let readings = UsageWindow.allCases.map { window in
            let percent = owner.averageRemaining(for: provider, window: window, at: now)
                .map { "\(Int($0.rounded()))%" } ?? "—"
            return "\(window.abbreviation) \(percent)"
        }
        return readings.joined(separator: "  ·  ")
    }

    private func refreshDesktop() {
        now = Date()
        owner.refreshUsage()
        guard client == .claude, !sync.running, !owner.switchingClaude, owner.adding != .claude, opening == nil,
              let account = accounts.first(where: { $0.id == owner.activeIDs[.claude] })
                ?? accounts.first(where: selected) ?? accounts.first else { return }
        owner.syncClaude(account)
    }

    private func open(_ account: DesktopAccount) {
        guard opening == nil else { return }
        error = ""
        if account.client == .claude {
            startSync(account)
            return
        }
        opening = account.id
        owner.openCodex(account) { failure in
            opening = nil
            if let failure { owner.signInError = failure.localizedDescription }
        }
    }

    private func edit(_ account: DesktopAccount) {
        editing = account
        removing = false
        error = ""

    }

    private func email(_ account: DesktopAccount) -> String {
        let snapshot = owner.usage[account.id]
        let address = snapshot?.email ?? ""
        if !address.isEmpty {
            return mask ? String(address.prefix(1)) + "•••@•••" : address
        }
        if let name = snapshot?.displayName, !name.isEmpty {
            return mask ? String(name.prefix(1)) + "•••" : name
        }
        if snapshot == nil { return "Checking account…" }
        if snapshot?.signedOut == true { return "Sign in on Desktop" }
        if account.client == .claude && snapshot?.scope != nil {
            return sync.running ? "Checking Claude email…" : "Claude · Email unavailable"
        }
        return account.client == .claude ? "Claude Desktop" : "Email unavailable"
    }

    private func selected(_ account: DesktopAccount) -> Bool {
        owner.selected[account.client.rawValue] == account.id
    }

    @ViewBuilder private func status(_ account: DesktopAccount) -> some View {
        if owner.activeIDs[account.client] == account.id {
            HStack(spacing: 5) {
                Circle().frame(width: 6, height: 6)
                Text("Active")
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(colorScheme == .dark ? Color(red: 0.43, green: 0.91, blue: 0.60) : Color(red: 0.02, green: 0.43, blue: 0.25))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.green.opacity(0.13), in: Capsule())
            .fixedSize()
            .help("Most recently active verified instance of this app that is still running")
        }
    }

    private func card(_ account: DesktopAccount) -> some View {
        let data = owner.usage[account.id] ?? Usage()
        let isSelected = account.client == .codex ? owner.activeIDs[.codex] == account.id
            : account.id == (owner.selected[account.client.rawValue] ?? owner.activeIDs[account.client])
        let isHovered = hoveredAccountID == account.id
        let shape = RoundedRectangle(cornerRadius: 14)
        let highlight = isSelected ? Color.accentColor : Color.primary
        return Button { open(account) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(email(account))
                        .font(.system(size: 14, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    status(account)
                    if opening == account.id {
                        ProgressView().controlSize(.small)
                    }
                }
                if data.isFreePlan {
                    HStack(spacing: 6) {
                        Text("Free").fontWeight(.semibold)
                        if let status = data.freeStatus {
                            Text(status.label).foregroundStyle(status.state == .limited ? Color.orange : Color.secondary)
                            Spacer()
                            Text(status.checked, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
                        }
                    }.font(.caption)
                }
                if !data.isFreePlan || (account.client == .codex && (data.short != nil || data.weekly != nil)) {
                    Meter(title: "5 hours", limit: data.short, now: now)
                    Meter(title: "Weekly", limit: data.weekly, now: now)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(opening != nil || owner.switchingCodex || owner.switchingClaude || owner.adding == client)
        .help("Open " + email(account))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .background(highlight.opacity(isSelected ? (isHovered ? 0.22 : 0.15) : (isHovered ? 0.08 : 0)), in: shape)
        .background(.background.opacity(0.65), in: shape)
        .overlay {
            shape.strokeBorder(highlight.opacity(isSelected ? 0.55 : (isHovered ? 0.18 : 0.07)))
                .allowsHitTesting(false)
        }
        .contentShape(shape)
        .onHover { inside in
            if inside {
                hoveredAccountID = account.id
            } else if hoveredAccountID == account.id {
                hoveredAccountID = nil
            }
        }
        .onDisappear {
            if hoveredAccountID == account.id { hoveredAccountID = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.left.arrow.right").foregroundStyle(Color.mint).accessibilityHidden(true)
            Text("Switchin’").font(.system(size: 19, weight: .bold, design: .rounded))
            Spacer()
            if section == .accounts {
                Button { refreshDesktop() } label: {
                    if owner.refreshingUsage {
                        ProgressView().controlSize(.small).frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }
                }.help("Refresh usage")
                    .disabled((client == .claude && sync.running) || owner.refreshingUsage).accessibilityLabel("Refresh")
            }
        }.buttonStyle(.plain)
    }

    private var dashboard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Client.allCases, id: \.self) { provider in
                    let isSelected = client == provider
                    Button { client = provider } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(provider.title).font(.callout.weight(.semibold))
                            Text(allowanceSummary(provider)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(isSelected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.08))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(provider.title)
                    .accessibilityValue(allowanceSummary(provider) + " average remaining")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help("Average remaining allowance across accounts")
                }
            }
            accountList
        }
    }

    private var accountList: some View {
        VStack(spacing: 12) {
            if client == .claude && !sync.message.isEmpty {
                HStack {
                    Text(sync.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if sync.needsPermission {
                        Button("Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        Button("Show app") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                    }
                    Button(sync.running ? "Stop" : "Dismiss") { sync.cancel() }
                }
            }
            let cards = VStack(spacing: 9) {
                ForEach(accounts) { account in card(account) }
            }
            if accounts.count <= 2 {
                cards
            } else {
                ScrollView { cards }.frame(height: 414)
            }
            if let adding = owner.adding {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(adding == .codex ? "Complete sign-in in your browser." : "Sign in when Claude reopens. Keep only that window open.")
                    Spacer()
                    Button("Cancel") { owner.cancelSignIn() }
                }.font(.callout)
            } else if confirmClaude && client == .claude {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Finish active work first. Switchin’ will quit Claude and reopen it for sign-in. Local Code projects and transcripts are shared. Chat and cloud Projects stay separate.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Cancel") { confirmClaude = false }
                        Spacer()
                        Button("Continue in Claude") {
                            confirmClaude = false
                            owner.addAccount(.claude)
                        }.buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Button {
                    if client == .claude { confirmClaude = true }
                    else { owner.addAccount(.codex) }
                } label: {
                    Label("Add \(client.title) account", systemImage: "plus").frame(maxWidth: .infinity)
                }.buttonStyle(.plain).font(.callout.weight(.medium)).padding(.vertical, 4).disabled(opening != nil || owner.switchingCodex || owner.switchingClaude || owner.adding == client)
            }
            if !owner.signInError.isEmpty {
                HStack {
                    Text(owner.signInError).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss") { owner.signInError = "" }
                }
            }
        }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Account settings", selection: $client) {
                ForEach(Client.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            Toggle("Mask email addresses", isOn: $mask)
            Toggle("Show remaining allowance", isOn: $remaining)
            Toggle("Show local reset time", isOn: $showClock)
            Picker("Refresh while open", selection: $minutes) {
                Text("Manual").tag(0)
                ForEach([1,5,15,30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Toggle("Remind me when usage is low", isOn: Binding(
                get: { owner.usageRemindersEnabled }, set: { owner.setUsageReminders($0) }
            )).disabled(owner.requestingNotificationPermission)
            Text("Notify when either average falls to \(LowUsageReminder.threshold)% remaining or less in Codex or Claude.")
                .font(.caption).foregroundStyle(.secondary)
            if !owner.usageReminderError.isEmpty {
                Text(owner.usageReminderError).font(.caption).foregroundStyle(.red)
            }
            Divider()
            Text("Memory and privacy").font(.headline)
            Toggle("Discover local sessions", isOn: $discoverSessions)
            Toggle("Show conversation titles and previews", isOn: $showSessionTitles)
                .disabled(!discoverSessions)
            Text("Switchin’ keeps the session list in memory while Sessions is open. Continuing a session uses its original local transcript.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text(client.title + " accounts").font(.headline)
            VStack(spacing: 8) {
                ForEach(accounts) { account in
                    Button { edit(account) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(email(account)).fixedSize(horizontal: false, vertical: true)
                                status(account)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding(6).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Divider()
            LabeledContent("Planned integrations", value: "Antigravity, OpenCode")
                .font(.caption).foregroundStyle(.secondary)
            Button("Quit Switchin’") { NSApp.terminate(nil) }
        }
    }

    private func remove(_ account: DesktopAccount) {
        guard let profile = account.profile else { return }
        do {
            try owner.remove(profile)
            sync.cancel()
            let defaults = UserDefaults.standard
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("claudeReading." + account.id + ".") {
                defaults.removeObject(forKey: key)
            }
            editing = nil
            error = ""
        } catch { self.error = error.localizedDescription }
    }

    private func startSync(_ account: DesktopAccount, mode: ClaudeSync.Mode = .observe) {
        sync.cancel()
        opening = account.id
        editing = nil
        section = .accounts
        let completion: (Result<NSRunningApplication, Error>) -> Void = { result in
            opening = nil
            switch result {
            case .success(let app):
                owner.syncClaude(account, app: app, mode: mode)
            case .failure(let failure): owner.signInError = failure.localizedDescription
            }
        }
        owner.openClaude(account, completion: completion)
    }

    @ViewBuilder private func editor(_ account: DesktopAccount) -> some View {
        if removing {
            Text("Remove \(email(account)) from Switchin’? Desktop stays signed in and its files remain on this Mac.")
            Button("Remove account", role: .destructive) { remove(account) }
        } else {
            Text(email(account)).font(.headline).fixedSize(horizontal: false, vertical: true)
            status(account)
            if let plan = owner.usage[account.id]?.plan { Text(plan.capitalized).foregroundStyle(.secondary) }
            if account.client == .claude {
                Text("Automatic refresh reads local usage and visible details without opening Claude Settings.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Open and sync uses Accessibility to open Claude’s account menu and Usage settings. Keep the Chat sidebar visible.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open and sync") { startSync(account, mode: .openAndSync) }.buttonStyle(.borderedProminent).disabled(sync.running || owner.switchingClaude)
            } else {
                Text("Open Codex to manage this sign-in.").foregroundStyle(.secondary)
                Text("Codex accounts share local projects and chats. Edits and deletions apply to all accounts.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if account.profile != nil {
                Button("Remove from Switchin’…", role: .destructive) { removing = true }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Picker("Switchin’ navigation", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
                .frame(maxWidth: .infinity)
                .onChange(of: section) { editing = nil; error = "" }
            if let editing, section == .settings {
                HStack {
                    Button {
                        self.editing = nil
                        error = ""
                    } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(.plain)
                    Spacer()
                    Text("Account details").font(.headline)
                }
                Divider()
                editor(editing)
            } else {
                switch section {
                case .accounts: dashboard
                case .sessions:
                    SessionsView(profiles: owner.profiles, claudeAccounts: owner.accounts(for: .claude),
                                 openClaudeSession: owner.openClaudeSession)
                case .settings: ScrollView { preferences }.frame(maxHeight: 470)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }.padding(16).frame(width: 410).fixedSize(horizontal: false, vertical: true)
            .onAppear { now = Date(); owner.refreshUsage() }
            .onChange(of: owner.profiles.map(\.id)) { owner.refreshUsage() }
            .onDisappear { editing = nil; section = .accounts; confirmClaude = false; error = "" }
            .onReceive(tick) { date in
                now = date
                guard owner.isShowing, editing == nil, minutes > 0, !owner.refreshingUsage else { return }
                let resetDue = owner.usage.values.contains { snapshot in
                    [snapshot.short?.reset, snapshot.weekly?.reset].compactMap { $0 }
                        .contains { $0 > owner.usageRefreshStarted && $0 <= date }
                }
                if resetDue || date.timeIntervalSince(owner.usageRefreshStarted) >= Double(minutes * 60) { refreshDesktop() }
            }
    }
}
