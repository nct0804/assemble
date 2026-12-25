import Foundation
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

// The popover uses the Orbital Loom palette while preserving semantic warning colors.
enum Look {
    static let radius: CGFloat = 12
    static let listHeight: CGFloat = 400
    static let margin: CGFloat = 16
    static let mark = Bundle.main.url(forResource: "MenuMark", withExtension: "pdf")
        .flatMap { NSImage(contentsOf: $0) }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.66, green: 0.84, blue: 0.73)
            : Color(red: 0.15, green: 0.37, blue: 0.30)
    }

    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.07, green: 0.11, blue: 0.11)
            : Color(red: 0.96, green: 0.96, blue: 0.93)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.11, green: 0.16, blue: 0.15)
            : Color(red: 0.99, green: 0.99, blue: 0.97)
    }
}

// Scrolls inside the popover's outer margin, so the scroll bar never covers or shifts content.
struct MarginScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content.padding(.horizontal, Look.margin).background(OverlayScroller())
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, -Look.margin)
    }
}

// With a mouse attached, macOS reserves a fixed strip for the scroll bar and pushes content off center.
private struct OverlayScroller: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
        func apply() {
            DispatchQueue.main.async { [weak self] in
                guard let scroll = self?.enclosingScrollView, scroll.scrollerStyle != .overlay else { return }
                scroll.scrollerStyle = .overlay
            }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.apply() }
}

private struct Panel: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let selected: Bool
    let hovered: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.radius, style: .continuous)
        let tint = selected ? Look.accent(colorScheme) : Color.primary
        let edge = contrast == .increased ? (selected ? 1 : 0.5) : selected ? 0.55 : hovered ? 0.18 : 0.09
        content
            .background(tint.opacity(selected ? (hovered ? 0.22 : 0.15) : (hovered ? 0.08 : 0)), in: shape)
            .background(Look.surface(colorScheme), in: shape)
            .overlay { shape.strokeBorder(tint.opacity(edge)).allowsHitTesting(false) }
    }
}

extension View {
    func panel(selected: Bool = false, hovered: Bool = false) -> some View {
        modifier(Panel(selected: selected, hovered: hovered))
    }

    func settingRow() -> some View {
        padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 36)
    }
}

// A card or tile that is itself the button.
struct PanelButtonStyle: ButtonStyle {
    var selected = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .panel(selected: selected, hovered: hovered || configuration.isPressed)
            .onHover { hovered = $0 }
    }
}

// A list row that only shows a surface while the pointer is over it.
struct HoverRowStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.1 : hovered ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: Look.radius, style: .continuous))
            .onHover { hovered = $0 }
    }
}

struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovered && enabled ? .primary : .secondary)
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// Names the agent that is working on a turn. Color repeats the name, and never replaces it.
struct RunningLabel: View {
    let agent: Client
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = agent.tint(scheme)
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text("Running in ").foregroundColor(.primary) + Text(agent.agentName).bold().foregroundColor(tint)
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(tint.opacity(scheme == .dark ? 0.16 : 0.11), in: Capsule())
        .fixedSize()
        .help("\(agent.agentName) is working on a turn")
        .accessibilityElement(children: .ignore).accessibilityLabel("Running in \(agent.agentName)")
    }
}

struct RunningAgents: View {
    let agents: [Client]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(agents, id: \.self) { agent in
                HStack(spacing: 4) {
                    Circle().frame(width: 6, height: 6)
                    Text(agent.title).fontWeight(.semibold)
                }
                .foregroundStyle(agent.tint(scheme))
            }
        }
        .fixedSize()
        .help("Running in " + names).accessibilityElement(children: .ignore).accessibilityLabel("Running in " + names)
    }

    private var names: String { agents.map(\.agentName).joined(separator: " and ") }
}

struct OpenInLabel: View {
    let destination: Client
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text("Open in ") + Text(destination.title).bold().foregroundColor(destination.tint(scheme))
    }
}

// Wide enough for one line, the actions sit beside the message. Otherwise they go below it.
struct Notice<Actions: View>: View {
    let message: String
    var isError = false
    @ViewBuilder let actions: Actions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { label.lineLimit(1); Spacer(minLength: 8); buttons }
            VStack(alignment: .leading, spacing: 8) {
                label.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                buttons.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(12).panel()
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).accessibilityLabel("Error") }
            Text(message).font(.callout)
        }
    }

    private var buttons: some View { HStack(spacing: 8) { actions }.controlSize(.small) }
}

extension Client {
    var agentName: String { self == .codex ? "Codex" : "Claude Code" }

    func tint(_ scheme: ColorScheme) -> Color {
        switch self {
        case .codex: scheme == .dark ? Color(red: 0.52, green: 0.74, blue: 1) : Color(red: 0.08, green: 0.36, blue: 0.78)
        case .claude: scheme == .dark ? Color(red: 0.95, green: 0.62, blue: 0.46) : Color(red: 0.66, green: 0.28, blue: 0.13)
        }
    }
}

extension Date {
    var relativeLabel: String {
        -timeIntervalSinceNow < 60 ? "now" : formatted(.relative(presentation: .numeric, unitsStyle: .narrow))
    }

    // Counts up to a week. After that a date says more than “2 wk ago”, and tells old sessions apart.
    var relativeOrDateLabel: String {
        if -timeIntervalSinceNow < 7 * 86_400 { return relativeLabel }
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return formatted(Calendar.current.isDate(self, equalTo: Date(), toGranularity: .year) ? day : day.year())
    }
}

struct UsageBar: View {
    // Percent of the allowance used, or nil without a current reading.
    let used: Double?
    let remaining: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { track in
            Capsule().fill(.primary.opacity(used == nil ? 0.06 : 0.1))
                .overlay(alignment: .leading) {
                    if let used {
                        let shown = remaining ? 100 - used : used
                        let color: Color = used >= 90 ? .red.opacity(0.8) : used >= 70 ? .orange.opacity(0.85) : Look.accent(colorScheme)
                        // Never narrower than its round ends, unless there is nothing to show.
                        Capsule().fill(color).frame(width: shown <= 0 ? 0 : max(track.size.height, track.size.width * shown / 100))
                    }
                }
        }
        .frame(height: 4)
    }
}

// The publisher's own logo, read from its installed app so that none is bundled here.
struct ClientLogo: View {
    let client: Client

    @MainActor private static let logos: [Client:(image: NSImage, template: Bool)] = Client.allCases.reduce(into: [:]) { logos, client in
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: client.bundleID) else { return }
        let name = client == .codex ? "chatgptTemplate@2x.png" : "TrayIconTemplate@3x.png"
        if let image = NSImage(contentsOf: app.appendingPathComponent("Contents/Resources/" + name)) {
            logos[client] = (image, true)
        } else {
            logos[client] = (NSWorkspace.shared.icon(forFile: app.path), false)
        }
    }

    var body: some View {
        Group {
            if let logo = Self.logos[client] {
                Image(nsImage: logo.image).renderingMode(logo.template ? .template : .original)
                    .resizable().interpolation(.high).scaledToFit()
                    // Claude's menu bar image has a wide margin.
                    .scaleEffect(logo.template && client == .claude ? 1.3 : 1)
                    .foregroundStyle(client == .claude ? Color(red: 0.85, green: 0.47, blue: 0.34) : .primary)
            } else {
                Image(systemName: client == .codex ? "terminal" : "text.bubble")
            }
        }
        .frame(width: 17, height: 17).accessibilityHidden(true)
    }
}

// Both windows of one account. A grid keeps their bars the same length.
struct Meters: View {
    let usage: Usage
    let now: Date
    @AppStorage("showRemaining") private var remaining = false
    @AppStorage("showPercentages") private var percentages = true
    @AppStorage("showClock") private var showClock = true

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 5) {
            row(.short, usage.short)
            row(.weekly, usage.weekly)
        }
        .font(.caption).monospacedDigit().lineLimit(1)
    }

    private func row(_ window: UsageWindow, _ limit: Limit?) -> some View {
        let expired = (limit?.reset ?? .distantFuture) <= now
        let used = expired ? nil : limit?.used
        let percent = used.map { remaining ? 100 - $0 : $0 }
        let caption = caption(limit, expired: expired)
        return GridRow {
            Text(window.abbreviation).fontWeight(.semibold).gridColumnAlignment(.leading).accessibilityHidden(true)
            UsageBar(used: used.map(Double.init), remaining: remaining)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(window.title)
                .accessibilityValue(percent.map { "\($0) percent " + (remaining ? "remaining" : "used") } ?? "Usage unavailable")
            if percentages {
                Text(percent.map { "\($0)%" } ?? "—").fontWeight(.medium).fixedSize()
                    .frame(minWidth: 34, alignment: .trailing).accessibilityHidden(true)
            }
            // The usual width of a date, so bars also line up from card to card.
            Text(caption ?? "").foregroundStyle(.secondary).fixedSize()
                .frame(minWidth: showClock ? 122 : 0, alignment: .trailing).gridColumnAlignment(.trailing)
        }
    }

    // The local time is optional. A missing or overdue reset is always explained.
    private func caption(_ limit: Limit?, expired: Bool) -> String? {
        func time(_ date: Date) -> String {
            let hour = Date.FormatStyle.dateTime.hour().minute()
            return date.formatted(date.timeIntervalSince(now) < 86_400 ? hour : hour.day().month(.abbreviated))
        }
        if expired { return "Refresh due" }
        if let reset = limit?.reset { return showClock ? "Resets " + time(reset) : nil }
        if let estimate = limit?.estimatedReset, estimate > now { return showClock ? "Est. " + time(estimate) : nil }
        return limit?.inactive == true ? "Starts on first message" : "Reset unavailable"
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
    // Matches Codex and Claude by default: 100% means the limit is reached.
    @AppStorage("showRemaining") private var remaining = false
    @AppStorage("showPercentages") private var percentages = true
    @AppStorage("showClock") private var showClock = true
    @State private var section = Section.accounts
    @AppStorage("discoverSessions") private var discoverSessions = true
    @AppStorage("showSessionTitles") private var showSessionTitles = true
    @State private var editing: DesktopAccount?
    @State private var removing = false
    @State private var confirmClaude = false
    @State private var error = ""
    @State private var opening: String?
    @State private var sessionError = ""
    @State private var sessionRefresh = 0
    @State private var now = Date()
    private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var accounts: [DesktopAccount] {
        owner.accounts(for: client)
    }

    private func averageUsed(_ provider: Client, _ window: UsageWindow) -> Double? {
        owner.averageRemaining(for: provider, window: window, at: now).map { 100 - $0 }
    }

    private func percent(_ used: Double?) -> String {
        used.map { "\(Int((remaining ? 100 - $0 : $0).rounded()))%" } ?? "—"
    }

    private func allowanceSummary(_ provider: Client) -> String {
        UsageWindow.allCases.map { "\($0.title) " + percent(averageUsed(provider, $0)) }.joined(separator: ", ")
            + (remaining ? " average remaining" : " average used")
    }

    private var canRefreshClaude: Bool {
        !sync.running && !owner.switchingClaude && owner.adding != .claude && opening == nil
    }

    private func refreshDesktop() {
        now = Date()
        owner.refreshUsage()
        guard client == .claude, canRefreshClaude,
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
            if let failure, !(failure is CancellationError) { owner.signInError = failure.localizedDescription }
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
                Text("Active").font(.caption.weight(.semibold))
            }
                .foregroundStyle(Look.accent(colorScheme))
                .fixedSize()
                .help("Most recently active verified instance of this app that is still running")
        }
    }

    private var busy: Bool {
        opening != nil || owner.switchingCodex || owner.switchingClaude || owner.adding == client
    }

    @ViewBuilder private func footer(_ account: DesktopAccount, _ data: Usage) -> some View {
        Group {
            if account.client == .claude {
                if let sampled = data.sampled {
                    Text("Last reading \(sampled.relativeLabel)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(sampled.formatted(date: .abbreviated, time: .shortened))
                }
            } else {
                // A past date only means that Codex has not renewed this sign-in since.
                let until = data.isFreePlan ? nil : data.paidUntil.flatMap { $0 > now ? $0 : nil }
                if until != nil || data.resetsLeft != nil {
                    HStack {
                        if let until {
                            Text("Valid until " + until.formatted(.dateTime.day().month(.abbreviated).year()))
                                .help("The paid period known to this sign-in. A renewal can take a while to appear.")
                        }
                        Spacer(minLength: 8)
                        if let resets = data.resetsLeft {
                            Text("Resets left: \(resets)").help("Usage limit resets you can still use in Codex")
                        }
                    }
                }
            }
        }
        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }

    private func card(_ account: DesktopAccount) -> some View {
        let data = owner.usage[account.id] ?? Usage()
        let isSelected = account.client == .codex ? owner.activeIDs[.codex] == account.id
            : account.id == (owner.selected[account.client.rawValue] ?? owner.activeIDs[account.client])
        return Button { open(account) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(email(account))
                        .font(.callout.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    // The line below already names a free plan.
                    if !data.isFreePlan, let plan = data.planName {
                        Text(plan).font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    Spacer(minLength: 8)
                    if opening == account.id {
                        ProgressView().controlSize(.mini).accessibilityLabel("Opening")
                    } else {
                        status(account)
                    }
                }
                if data.isFreePlan {
                    HStack(spacing: 4) {
                        Text("Free")
                        if let status = data.freeStatus {
                            Text("·").accessibilityHidden(true)
                            if status.state == .limited {
                                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                                Text(status.label).foregroundStyle(.primary)
                            } else {
                                Text(status.label)
                            }
                            Spacer()
                            Text("Checked \(status.checked, format: .dateTime.hour().minute())")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }
                if !data.signedOut, !data.isFreePlan || (account.client == .codex && (data.short != nil || data.weekly != nil)) {
                    Meters(usage: data, now: now)
                    footer(account, data)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
        }
        .buttonStyle(PanelButtonStyle(selected: isSelected))
        .disabled(busy)
        .help("Open " + email(account))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 10) {
            Group {
                if let mark = Look.mark {
                    Image(nsImage: mark).renderingMode(.template).resizable().scaledToFit()
                } else {
                    Image(systemName: "circle.dashed").font(.system(size: 17, weight: .semibold))
                }
            }
            .frame(width: 23, height: 23)
            .frame(width: 36, height: 36)
            .foregroundStyle(Color(red: 0.86, green: 0.91, blue: 0.79))
            .background(Color(red: 0.08, green: 0.16, blue: 0.14), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
            Text("Contextcrew").font(.system(size: 23, weight: .semibold)).tracking(-0.55)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if section == .accounts {
                refreshButton(client == .claude ? "Check usage for all Claude accounts" : "Refresh usage",
                              running: client == .claude ? owner.refreshingClaudeUsage : owner.refreshingUsage) {
                    if client == .claude {
                        now = Date()
                        sync.message = ""
                        owner.refreshClaudeUsage()
                    } else {
                        refreshDesktop()
                    }
                }
                .disabled(client == .claude ? !canRefreshClaude || owner.refreshingClaudeUsage : owner.refreshingUsage)
                .accessibilityLabel("Refresh")
            } else if section == .sessions && discoverSessions {
                refreshButton("Refresh sessions") {
                    sessionError = ""
                    sessionRefresh += 1
                }.accessibilityLabel("Refresh sessions")
            }
        }.frame(height: 36)
    }

    private func refreshButton(_ help: String, running: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if running { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise") }
            }.frame(width: 24, height: 24)
        }.buttonStyle(QuietButtonStyle()).help(help)
    }

    private var dashboard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Client.allCases, id: \.self) { provider in
                    let isSelected = client == provider
                    Button { client = provider } label: {
                        HStack(spacing: 10) {
                            HStack(spacing: 6) {
                                ClientLogo(client: provider)
                                Text(provider.title).font(.callout.weight(.semibold)).fixedSize()
                            }
                            VStack(spacing: 3) {
                                ForEach(UsageWindow.allCases, id: \.self) { window in
                                    let used = averageUsed(provider, window)
                                    HStack(spacing: 5) {
                                        Text(window.abbreviation).foregroundStyle(.secondary).frame(width: 13, alignment: .leading)
                                        UsageBar(used: used, remaining: remaining)
                                        if percentages { Text(percent(used)).fixedSize().frame(width: 32, alignment: .trailing) }
                                    }
                                    .font(.system(size: 10, weight: .medium)).monospacedDigit().frame(height: 11)
                                }
                            }
                        }
                        .padding(.horizontal, 10).frame(height: 42)
                    }
                    .buttonStyle(PanelButtonStyle(selected: isSelected))
                    .accessibilityLabel(provider.title)
                    .accessibilityValue(allowanceSummary(provider))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help(remaining ? "Average allowance left across accounts" : "Average allowance used across accounts")
                }
            }
            accountList
        }
    }

    private var accountList: some View {
        VStack(spacing: 12) {
            if client == .claude && !sync.message.isEmpty {
                Notice(message: sync.message) {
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
            } else if client == .claude && !owner.claudeUsageMessage.isEmpty {
                Notice(message: owner.claudeUsageMessage) {
                    Button("Dismiss") { owner.claudeUsageMessage = "" }
                }
            }
            MarginScroll {
                VStack(spacing: 8) {
                    ForEach(accounts) { account in card(account) }
                }
            }
            .frame(maxHeight: Look.listHeight)
            if let adding = owner.adding {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(adding == .codex ? "Complete sign-in in your browser." : "Sign in when Claude reopens. Keep only that window open.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Cancel") { owner.cancelSignIn() }.controlSize(.small)
                }.padding(12).panel()
            } else if confirmClaude && client == .claude {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Finish active work first. Contextcrew will quit Claude and reopen it for sign-in. Local Code projects and transcripts are shared. Chat and cloud Projects stay separate.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Cancel") { confirmClaude = false }
                        Button("Continue in Claude") {
                            confirmClaude = false
                            owner.addAccount(.claude)
                        }.buttonStyle(.borderedProminent)
                    }
                }.padding(12).panel()
            } else {
                Button {
                    if client == .claude { confirmClaude = true }
                    else { owner.addAccount(.codex) }
                } label: {
                    Label("Add \(client.title) account", systemImage: "plus").labelStyle(CompactLabelStyle())
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }.buttonStyle(QuietButtonStyle()).font(.callout.weight(.medium)).disabled(busy)
            }
            if !owner.signInError.isEmpty {
                Notice(message: owner.signInError, isError: true) {
                    Button("Dismiss") { owner.signInError = "" }
                }
            }
        }
    }

    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 12).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows() }.panel()
        }
    }

    private var separator: some View { Divider().padding(.horizontal, 12) }

    private func option(_ title: String, detail: String? = nil, error: String = "", isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(.switch).controlSize(.mini)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.trailing, 40)
            }
            if !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }.settingRow()
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("Usage") {
                option("Show percentages", isOn: $percentages)
                separator
                option("Show remaining allowance", isOn: $remaining)
                separator
                option("Show local reset time", isOn: $showClock)
                separator
                HStack {
                    Text("Refresh while open")
                    Spacer()
                    Picker("Refresh while open", selection: $minutes) {
                        Text("Manual").tag(0)
                        ForEach([1,5,15,30], id: \.self) { Text("\($0) min").tag($0) }
                    }.labelsHidden().buttonStyle(.borderless).fixedSize().padding(.trailing, -6)
                }.settingRow()
                separator
                option("Remind me when allowance is low",
                       detail: "Notify when either average " + (remaining ? "falls to \(LowUsageReminder.threshold)% remaining or less"
                           : "reaches \(100 - LowUsageReminder.threshold)% used or more") + " in Codex or Claude.",
                       error: owner.usageReminderError,
                       isOn: Binding(get: { owner.usageRemindersEnabled }, set: { owner.setUsageReminders($0) }))
                    .disabled(owner.requestingNotificationPermission)
            }
            group("Memory and privacy") {
                option("Mask email addresses", isOn: $mask)
                separator
                option("Discover local sessions",
                       detail: "The session list stays in memory while Sessions is open. Contextcrew saves which sessions share a task, never their titles or messages.",
                       isOn: $discoverSessions)
                separator
                option("Show conversation titles and previews", isOn: $showSessionTitles).disabled(!discoverSessions)
            }
            VStack(spacing: 8) {
                HStack {
                    Text("Accounts").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.leading, 12).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Picker("Account settings", selection: $client) {
                        ForEach(Client.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                VStack(spacing: 0) {
                    ForEach(accounts) { account in
                        if account.id != accounts.first?.id { separator }
                        Button { edit(account) } label: {
                            HStack(spacing: 8) {
                                Text(email(account)).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                status(account)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            .settingRow()
                            .contentShape(Rectangle())
                        }.buttonStyle(HoverRowStyle())
                    }
                }.panel()
            }
            HStack {
                Text("Planned integrations: Antigravity, OpenCode").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit Contextcrew") { NSApp.terminate(nil) }.controlSize(.small)
            }.padding(.leading, 12)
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
            case .failure(let failure):
                if !(failure is CancellationError) { owner.signInError = failure.localizedDescription }
            }
        }
        owner.openClaude(account, completion: completion)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func editor(_ account: DesktopAccount) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if removing {
                Text("Remove \(email(account)) from Contextcrew?").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                note("Desktop stays signed in and its files remain on this Mac.")
                HStack {
                    Spacer()
                    Button("Cancel") { removing = false }
                    Button("Remove account", role: .destructive) { remove(account) }.tint(.red).buttonStyle(.borderedProminent)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(email(account)).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                        if let plan = owner.usage[account.id]?.planName {
                            Text(plan).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    status(account)
                }
                if account.client == .claude {
                    note("Refresh checks saved usage for every Claude profile without opening Claude.")
                    note("Open and sync uses Accessibility to open Claude’s account menu and Usage settings. Keep the Chat sidebar visible.")
                } else {
                    note("Open Codex to manage this sign-in.")
                    note("Codex accounts share local projects and chats. Edits and deletions apply to all accounts.")
                }
                if account.client == .claude || account.profile != nil {
                    HStack {
                        if account.profile != nil {
                            Button("Remove from Contextcrew…", role: .destructive) { removing = true }
                        }
                        Spacer()
                        if account.client == .claude {
                            Button("Open and sync") { startSync(account, mode: .openAndSync) }
                                .buttonStyle(.borderedProminent).disabled(sync.running || owner.switchingClaude)
                        }
                    }
                }
            }
        }.padding(12).panel()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("Contextcrew navigation", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
                .frame(maxWidth: .infinity)
                .onChange(of: section) { editing = nil; error = "" }
            if let editing, section == .settings {
                ZStack {
                    Text("Account details").fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                    Button {
                        self.editing = nil
                        error = ""
                    } label: { Label("Back", systemImage: "chevron.left").labelStyle(CompactLabelStyle()) }
                        .buttonStyle(QuietButtonStyle()).frame(maxWidth: .infinity, alignment: .leading)
                }
                editor(editing)
            } else {
                switch section {
                case .accounts: dashboard
                case .sessions:
                    SessionsView(profiles: owner.profiles, claudeAccounts: owner.accounts(for: .claude),
                                 queue: owner.queue, tasks: owner.tasks,
                                 error: $sessionError, refresh: sessionRefresh, isVisible: owner.popoverOpen,
                                 openClaudeSession: owner.openClaudeSession)
                case .settings: MarginScroll { preferences }.frame(maxHeight: 470)
                }
            }
            if !sessionError.isEmpty {
                Notice(message: sessionError, isError: true) { Button("Dismiss") { sessionError = "" } }
            }
            if !error.isEmpty { Notice(message: error, isError: true) { Button("Dismiss") { error = "" } } }
        }.padding(Look.margin).frame(width: 410).fixedSize(horizontal: false, vertical: true)
            .background(Look.canvas(colorScheme))
            .tint(Look.accent(colorScheme))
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
