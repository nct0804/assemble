import SwiftUI

struct DesktopAccount: Identifiable {
    let client: Client
    let profile: Profile?
    var id: String { profile?.id.uuidString ?? client.rawValue }
    var label: String {
        guard let profile else { return "Default" }
        return "Profile " + profile.id.uuidString.prefix(6)
    }

    var folder: URL {
        if let profile { return DesktopTarget(client: client, directory: profile.directory).data }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/" + client.title)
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
                    Text("Resets in " + limit.countdown(at: now))
                    if showClock {
                        Text(reset, format: .dateTime.weekday(.abbreviated).hour().minute())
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
                .frame(height: 5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue("\(percent) percent " + (remaining ? "remaining" : "used"))
            } else {
                Capsule().strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(height: 5).accessibilityLabel("Usage unavailable")
            }

        }
    }
}

struct AccountsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var owner: MenuApp
    @ObservedObject var sync: ClaudeSync
    @AppStorage("provider") private var client: Client = .codex
    @AppStorage("maskEmails") private var mask = false
    @AppStorage("refreshMinutes") private var minutes = 5
    @AppStorage("remaining") private var remaining = false
    @AppStorage("showClock") private var showClock = true
    @State private var usage: [String:Usage] = [:]
    @State private var requests: [String:UUID] = [:]
    @State private var settings = false
    @State private var editing: DesktopAccount?
    @State private var removing = false
    @State private var error = ""
    @State private var opening: String?
    @State private var refreshed = Date.distantPast
    @State private var now = Date()
    private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var accounts: [DesktopAccount] {
        [DesktopAccount(client: client, profile: nil)] + owner.profiles.filter { $0.client == client }
            .map { DesktopAccount(client: client, profile: $0) }
    }

    private func refresh() {
        refreshed = Date()
        now = refreshed
        for account in accounts where requests[account.id] == nil {
            let token = UUID()
            requests[account.id] = token
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: account.client.bundleID)
            DispatchQueue.global(qos: .utility).async {
                let snapshot: Usage
                if account.client == .claude {
                    snapshot = ClaudeSync.cached(account)
                } else if let app {
                    let root = account.profile?.directory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
                    snapshot = Usage.codex(root: root, app: app)
                } else {
                    snapshot = Usage()
                }
                DispatchQueue.main.async {
                    guard requests[account.id] == token else { return }
                    usage[account.id] = snapshot
                    requests[account.id] = nil
                }
            }
        }
    }

    private func open(_ account: DesktopAccount) {
        opening = account.id
        let finish: (Bool) -> Void = { _ in opening = nil }
        if let profile = account.profile { owner.desktop(profile, completion: finish) }
        else { owner.openDefault(account.client, completion: finish) }
    }

    private func edit(_ account: DesktopAccount) {
        editing = account
        removing = false
        error = ""

    }

    private func email(_ account: DesktopAccount) -> String {
        let snapshot = usage[account.id]
        let address = snapshot?.email ?? ""
        if !address.isEmpty {
            return mask ? String(address.prefix(1)) + "•••@•••" : address
        }
        if snapshot == nil { return "Checking account…" }
        if snapshot?.signedOut == true { return "Sign in on Desktop" }
        return account.client == .claude ? "Claude Desktop" : "Email unavailable"
    }

    private func card(_ account: DesktopAccount) -> some View {
        let data = usage[account.id] ?? Usage()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: account.profile == nil ? "desktopcomputer" : "person.fill")
                    .foregroundStyle(colorScheme == .dark ? (client == .codex ? Color.mint : Color.orange) : accent)
                    .frame(width: 32, height: 32)
                    .background(accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(email(account)).font(.headline).lineLimit(1).truncationMode(.middle)
                        .help(email(account))
                    HStack(spacing: 4) {
                        Text(account.label).layoutPriority(1)
                        if let plan = data.plan { Text("· " + plan.capitalized) }
                        if let date = data.sampled {
                            Text("·")
                            Text(date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        }
                    }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 2)
                if account.client == .claude {
                    Button("Sync…") { edit(account) }.buttonStyle(.link).disabled(sync.running)
                }
                Button { edit(account) } label: { Image(systemName: "ellipsis.circle") }
                    .buttonStyle(.plain).help("Account details").accessibilityLabel("Account details")
                    .disabled(requests[account.id] != nil)
                Button(opening == account.id ? "Opening…" : "Open") { open(account) }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(opening != nil)
            }
            Meter(title: "5 hours", limit: data.short, now: now)
            Meter(title: "Weekly", limit: data.weekly, now: now)
        }.padding(13).background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.09)))
    }

    private var accent: Color {
        client == .codex ? Color(red: 0.02, green: 0.46, blue: 0.42)
                         : Color(red: 0.73, green: 0.31, blue: 0.14)
    }

    private var dashboard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.headline.bold()).foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(accent, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text("Switchin’").font(.system(size: 19, weight: .bold, design: .rounded))
                Spacer()
                Button { refresh() } label: {
                    if accounts.contains(where: { requests[$0.id] != nil }) {
                        ProgressView().controlSize(.small).frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }
                }.help("Refresh usage")
                    .disabled(accounts.contains { requests[$0.id] != nil }).accessibilityLabel("Refresh")
                Button { settings = true } label: { Image(systemName: "gearshape").frame(width: 24, height: 24) }.help("Settings").accessibilityLabel("Settings")
            }.buttonStyle(.plain)
            Picker("Desktop", selection: $client) {
                ForEach(Client.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).onChange(of: client) { refresh() }
            if client == .claude && !sync.message.isEmpty {
                HStack {
                    Text(sync.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(sync.running ? "Stop" : "Dismiss") { sync.cancel() }
                }
            }
            ScrollView {
                VStack(spacing: 9) {
                    ForEach(accounts) { account in
                        card(account)
                    }
                }
            }.frame(height: min(414, CGFloat(accounts.count) * 140 - 8))
            Button {
                do {
                    let profile = try owner.create(client)
                    let account = DesktopAccount(client: client, profile: profile)
                    refresh()
                    open(account)
                } catch { self.error = error.localizedDescription }
            } label: {
                Label("Add \(client.title) account", systemImage: "plus").frame(maxWidth: .infinity)
            }.controlSize(.large).disabled(opening != nil)
        }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Mask email addresses", isOn: $mask)
            Toggle("Show remaining allowance", isOn: $remaining)
            Toggle("Show local reset time", isOn: $showClock)
            Picker("Refresh while open", selection: $minutes) {
                Text("Manual").tag(0)
                ForEach([1,5,15,30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Divider()
            Text(client.title + " accounts").font(.headline)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(accounts) { account in
                        Button { edit(account) } label: {
                            HStack {
                                Text(email(account)).lineLimit(1).truncationMode(.middle)
                                Text(account.label).font(.caption).foregroundStyle(.secondary).layoutPriority(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.padding(6).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(requests[account.id] != nil)
                    }
                }
            }.frame(height: min(150, CGFloat(accounts.count) * 40))
            Divider()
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
            usage[account.id] = nil
            editing = nil
            error = ""
        } catch { self.error = error.localizedDescription }
    }

    private func startSync(_ account: DesktopAccount) {
        editing = nil
        settings = false
        let completion: (Result<NSRunningApplication, Error>) -> Void = { result in
            switch result {
            case .success(let app): sync.start(account, app: app)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        if let profile = account.profile {
            DesktopTarget(client: .claude, directory: profile.directory).open(completion: completion)
        } else {
            DesktopTarget.activate(client: .claude, data: account.folder, completion: completion)
        }
    }

    @ViewBuilder private func editor(_ account: DesktopAccount) -> some View {
        if removing {
            Text("Remove \(account.label) from Switchin’? Desktop stays signed in and its files remain on this Mac.")
            Button("Remove account", role: .destructive) { remove(account) }
        } else {
            Text(account.label).font(.headline)
            if account.client == .claude {
                Text("Open the Claude account menu, pause for two seconds, then open Settings → Usage. Leave it visible for a few seconds.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Switchin’ uses macOS Accessibility for up to 90 seconds to read the email and usage shown in this Claude window. Results stay on this Mac. English labels are supported.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Start sync") { startSync(account) }.buttonStyle(.borderedProminent).disabled(sync.running)
            } else {
                Text(email(account)).font(.headline)
                Text("Open Codex to manage this sign-in.").foregroundStyle(.secondary)
            }
            if account.profile != nil {
                Button("Remove from Switchin’…", role: .destructive) { removing = true }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if settings || editing != nil {
                HStack {
                    Button {
                        if editing != nil { editing = nil } else { settings = false }
                        error = ""
                    } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(.plain)
                    Spacer()
                    Text(editing == nil ? "Settings" : "Account details").font(.headline)
                }
                Divider()
                if let editing { editor(editing) } else { preferences }
            } else { dashboard }
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }.padding(16).frame(width: 410).fixedSize(horizontal: false, vertical: true)
            .onAppear { refresh() }
            .onChange(of: sync.running) { if !sync.running && client == .claude { refresh() } }
            .onDisappear { editing = nil; settings = false; error = "" }
            .onReceive(tick) { date in
                now = date
                guard owner.isShowing, editing == nil, minutes > 0 else { return }
                let resetDue = accounts.contains { account in
                    let snapshot = usage[account.id]
                    return [snapshot?.short?.reset, snapshot?.weekly?.reset].compactMap { $0 }
                        .contains { $0 > refreshed && $0 <= date }
                }
                if resetDue || date.timeIntervalSince(refreshed) >= Double(minutes * 60) { refresh() }
            }
    }
}
