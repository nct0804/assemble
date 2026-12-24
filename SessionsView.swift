import AppKit
import SwiftUI

extension URL {
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

struct SessionsView: View {
    let profiles: [Profile]
    let claudeAccounts: [DesktopAccount]
    @ObservedObject var queue: ContinuationQueue
    @ObservedObject var tasks: TaskStore
    // Owned by the popover, so a continuation that fails after this view closes is still reported.
    @Binding var error: String
    var refresh = 0
    // A closed popover keeps its views, so they need to be told.
    let isVisible: Bool
    let openClaudeSession: @MainActor (LocalSession) async throws -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("discoverSessions") private var discover = true
    @AppStorage("showSessionTitles") private var showTitles = true
    @State private var result: SessionDiscovery.Result?
    @State private var opening: [URL: Client] = [:]
    @State private var search = ""
    @State private var agent: Client?
    @State private var expandedProject: URL?
    @State private var collapsedMatches: Set<URL> = []
    @State private var choseProject = false
    @State private var shown: [URL: Int] = [:]
    // The session whose linked sessions are listed below its row.
    @State private var openChain: URL?

    private struct Scan: Equatable {
        let profiles: [UUID]
        let titles: Bool
        let enabled: Bool
        let refresh: Int
        let visible: Bool
    }

    // Every action shares one column, so buttons line up from row to row.
    private static let actionWidth: CGFloat = 84
    private static let chainID = "linked sessions"

    private enum RowState: Equatable {
        case ready, running, waiting(Client), opening(Client), unavailable, duplicate
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var projects: [(key: URL, value: [LocalSession])] {
        let query = query
        let sessions = (result?.sessions ?? []).filter { session in
            guard agent == nil || session.home.client == agent else { return false }
            return query.isEmpty || session.workspace.path.localizedStandardContains(query)
                || session.workspace.abbreviatedPath.localizedStandardContains(query)
                || (showTitles && session.title?.localizedStandardContains(query) == true)
                || session.uuid.uuidString.localizedStandardContains(query)
        }
        let groups = Dictionary(grouping: sessions, by: \.group)
        return groups.sorted { lhs, rhs in
            let left = lhs.value.first?.updated ?? .distantPast
            let right = rhs.value.first?.updated ?? .distantPast
            return left == right ? lhs.key.path < rhs.key.path : left > right
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !discover {
                placeholder("Session discovery is off", detail: "You can turn it on in Settings.", symbol: "eye.slash")
            } else {
                toolbar
                if let result {
                    let matchingProjects = projects
                    if result.sessions.isEmpty {
                        placeholder("No local sessions found", detail: "Codex and Claude Code sessions on this Mac appear here.",
                                    symbol: "bubble.left.and.bubble.right")
                    } else if matchingProjects.isEmpty {
                        placeholder("No matching sessions", detail: "Try another search or agent.", symbol: "magnifyingglass")
                    } else {
                        list(matchingProjects)
                    }
                    if result.unreadableStores > 0 {
                        Text("Some local session folders could not be read.").font(.caption).foregroundStyle(.secondary)
                    }
                    if result.compressedUnreadable {
                        Text("Older Codex sessions couldn’t be read. Check that Codex Desktop is installed and up to date.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let problem = tasks.problem {
                        Text(problem).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ProgressView("Finding local sessions…").controlSize(.small)
                        .frame(maxWidth: .infinity).frame(height: Look.listHeight)
                }
            }
        }
        .task(id: Scan(profiles: profiles.map(\.id), titles: showTitles, enabled: discover, refresh: refresh, visible: isVisible)) {
            guard discover else { result = nil; SessionDiscovery.forget(); return }
            guard isVisible else { return }
            let homes = SessionHome.local(profiles: profiles)
            let titles = showTitles
            repeat {
                let scan = Task.detached(priority: .utility) {
                    SessionDiscovery.scan(homes: homes, includeTitles: titles, claudeAccounts: claudeAccounts)
                }
                let reading = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard !Task.isCancelled else { return }
                result = reading
                tasks.reconcile(with: reading.sessions)
                await queue.refresh(reading.sessions)
                revealFirstProject(in: reading.sessions)
                try? await Task.sleep(for: .seconds(30))
            } while !Task.isCancelled
        }
    }

    // Start on the project that is waiting to continue, otherwise the latest one.
    private func revealFirstProject(in sessions: [LocalSession]) {
        guard !choseProject, let session = sessions.first(where: { queue.pending[$0.id] != nil }) ?? sessions.first else { return }
        choseProject = true
        expandedProject = session.group
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search sessions and projects", text: $search).textFieldStyle(.plain)
                    .onChange(of: search) { collapsedMatches = [] }
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12).frame(height: 32)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Look.radius, style: .continuous))
            Picker("Agent", selection: $agent) {
                Text("All agents").tag(nil as Client?)
                ForEach(Client.allCases, id: \.self) { Text($0.agentName).tag($0 as Client?) }
            }
            .pickerStyle(.menu).labelsHidden().buttonStyle(.borderless).fixedSize()
            .help("Filter by agent")
        }
        .font(.callout)
    }

    private func placeholder(_ title: String, detail: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tertiary).padding(.bottom, 4).accessibilityHidden(true)
            Text(title).fontWeight(.medium)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48)
        .accessibilityElement(children: .combine)
    }

    private func list(_ projects: [(key: URL, value: [LocalSession])]) -> some View {
        ScrollViewReader { scroll in
            MarginScroll {
                // Not lazy: a lazy stack misjudges cards this uneven and leaves blank space to scroll.
                VStack(spacing: 8) {
                    ForEach(projects, id: \.key) { project in card(project.key, sessions: project.value) }
                }
            }
            // A row at the bottom would list its linked sessions out of sight.
            .onChange(of: openChain) {
                guard openChain != nil else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { scroll.scrollTo(Self.chainID) }
            }
        }
        .frame(height: Look.listHeight)
    }

    // A project can hold hundreds of sessions, so a card starts with the latest few.
    private func card(_ project: URL, sessions: [LocalSession]) -> some View {
        let expanded = isExpanded(project)
        let limit = shown[project] ?? 6
        return VStack(spacing: 0) {
            projectHeader(project, sessions: sessions, expanded: expanded)
            if expanded {
                ForEach(sessions.prefix(limit)) { session in
                    Divider().padding(.horizontal, 12)
                    row(session)
                    if openChain == session.id { chain(session).id(Self.chainID) }
                }
                if sessions.count > limit {
                    Divider().padding(.horizontal, 12)
                    Button { shown[project] = limit + 20 } label: {
                        Text("Show \(min(20, sessions.count - limit)) more").font(.callout)
                            .frame(maxWidth: .infinity).frame(height: 36)
                    }.buttonStyle(QuietButtonStyle())
                }
            }
        }
        .panel()
    }

    private func isExpanded(_ project: URL) -> Bool {
        query.isEmpty ? expandedProject == project : !collapsedMatches.contains(project)
    }

    private func toggle(_ project: URL) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            if !query.isEmpty { collapsedMatches.formSymmetricDifference([project]) }
            else { expandedProject = expandedProject == project ? nil : project }
        }
    }

    private func projectHeader(_ project: URL, sessions: [LocalSession], expanded: Bool) -> some View {
        let loose = project == LocalSession.noProject
        let name = loose ? "No project" : project.lastPathComponent.isEmpty ? "/" : project.lastPathComponent
        let parent = loose ? "Started without a folder" : project.deletingLastPathComponent().abbreviatedPath
        let waiting = sessions.contains { queue.pending[$0.id] != nil }
        let running = Client.allCases.filter { client in
            sessions.contains { $0.home.client == client && queue.activity[$0.id] == .running }
        }
        return Button { toggle(project) } label: {
            HStack(spacing: 8) {
                Text(name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                Text(parent).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(minWidth: 64, alignment: .leading)
                Spacer(minLength: 0)
                Group {
                    if waiting { Label("Waiting", systemImage: "hourglass") }
                    else if !running.isEmpty { RunningAgents(agents: running) }
                    else if let updated = sessions.first?.updated { Text(updated.relativeLabel) }
                }
                .font(.caption).foregroundStyle(.secondary).labelStyle(CompactLabelStyle()).fixedSize()
                Text("\(sessions.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 20, alignment: .trailing)
                    .accessibilityLabel(sessions.count == 1 ? "1 session" : "\(sessions.count) sessions")
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 10)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12).frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverRowStyle())
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .help(loose ? "Sessions you started without choosing a folder" : project.path)
    }

    private func state(_ session: LocalSession) -> RowState {
        if let pending = queue.pending[session.id] { return .waiting(pending.destination ?? session.home.client) }
        if let destination = opening[session.id] { return .opening(destination) }
        if session.ambiguous { return .duplicate }
        if !session.workspaceAvailable { return .unavailable }
        return queue.activity[session.id] == .running ? .running : .ready
    }

    private func row(_ session: LocalSession) -> some View {
        let state = state(session)
        let title = name(session)
        let blocked = state == .unavailable || state == .duplicate
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout).lineLimit(2).help(title)
                    .foregroundStyle(blocked ? .secondary : .primary)
                details(session, state: state)
                    .font(.caption).foregroundStyle(.secondary).labelStyle(CompactLabelStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !blocked {
                actions(session, title: title, state: state).frame(width: Self.actionWidth)
            }
        }
        .padding(.horizontal, 12).frame(height: 68)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    @ViewBuilder private func details(_ session: LocalSession, state: RowState) -> some View {
        switch state {
        case .waiting(let destination):
            Label("\(destination == session.home.client ? "Continues in \(destination.agentName)" : "Opens in \(destination.title)") when this turn ends",
                  systemImage: "hourglass").fixedSize(horizontal: false, vertical: true)
        case .opening(let destination):
            Text("Opening in \(destination == session.home.client ? destination.agentName : destination.title)…")
        case .unavailable:
            HStack(spacing: 4) {
                Text(session.home.client.agentName + " ·")
                Label("Workspace unavailable", systemImage: "folder.badge.questionmark").help(session.workspace.path)
            }
        case .duplicate:
            HStack(spacing: 4) {
                Text(session.home.client.agentName + " ·")
                Label("Duplicate transcript", systemImage: "doc.on.doc")
                    .help("More than one transcript has this ID in the same store")
            }
        case .ready, .running:
            HStack(spacing: 4) {
                if state == .running {
                    RunningLabel(agent: session.home.client)
                } else {
                    Text(session.home.client.agentName).fixedSize().help(session.home.label)
                    Text("·").accessibilityHidden(true)
                    Text(session.updated.relativeLabel).fixedSize()
                        .help(session.updated.formatted(date: .complete, time: .shortened))
                        .accessibilityLabel(session.updated.formatted(date: .abbreviated, time: .shortened))
                }
                let inWorktree = session.workspace.path != session.project.path
                chainButton(session, crowding: (state == .running ? 1 : 0) + (inWorktree ? 1 : 0))
                if inWorktree {
                    Label(session.workingDirectory.lastPathComponent, systemImage: "arrow.triangle.branch")
                        .lineLimit(1).truncationMode(.middle).padding(.leading, 4)
                        .help("Worktree: " + session.workingDirectory.path)
                        .accessibilityLabel("Worktree " + session.workingDirectory.lastPathComponent)
                }
                if session.home.label != "Default store" {
                    Text("· " + session.home.label).lineLimit(1)
                }
            }
        }
    }

    // Counts the task’s sessions and lists them on a click. A tooltip was slow and easy to miss.
    @ViewBuilder private func chainButton(_ session: LocalSession, crowding: Int) -> some View {
        let count = links(session).count
        if count > 1 {
            let open = openChain == session.id
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { openChain = open ? nil : session.id }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "link").imageScale(.small)
                    // The running label and the worktree each leave less room.
                    Text(crowding == 0 ? "\(count) linked sessions" : crowding == 1 ? "\(count) linked" : "\(count)")
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .fixedSize().padding(.horizontal, 6).padding(.vertical, 8)
            }
            .buttonStyle(QuietButtonStyle())
            // A larger target that takes no extra room in the row.
            .padding(.horizontal, -2).padding(.vertical, -8)
            .accessibilityLabel("\(count) linked sessions")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
        }
    }

    // The task’s sessions in the order of its handoffs. A deleted original stays, so the first one is always the original.
    private func links(_ session: LocalSession) -> [ChainLink] {
        guard let original = tasks.task(for: session)?.original else { return [] }
        let members = tasks.chain(of: session, in: result?.sessions ?? [])
        guard members.count > 1 else { return [] }
        let links = members.map {
            ChainLink(client: $0.home.client, title: name($0), started: $0.started, isSelected: $0.id == session.id)
        }
        return members.first.map(SessionRef.init) == original ? links
            : [ChainLink(client: original.client, title: "No longer on this Mac", isMissing: true)] + links
    }

    private func chain(_ session: LocalSession) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Handoff order")
                Spacer()
                Text("Started")
            }
            .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 8).frame(height: 20)
            .accessibilityHidden(true)
            ForEach(Array(links(session).enumerated()), id: \.offset) { ChainRow(number: $0.offset + 1, link: $0.element) }
        }
        .padding(4)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 12)
    }

    private func name(_ session: LocalSession) -> String {
        (showTitles ? session.title : nil) ?? "Session " + session.uuid.uuidString.prefix(8)
    }

    @ViewBuilder private func actions(_ session: LocalSession, title: String, state: RowState) -> some View {
        switch state {
        case .unavailable, .duplicate:
            EmptyView()
        case .opening:
            ProgressView().controlSize(.small).accessibilityLabel("Opening")
        case .waiting:
            Button { queue.cancel(session.id) } label: { Text("Cancel").frame(maxWidth: .infinity) }.controlSize(.small)
                .help("Stop waiting for this turn").accessibilityLabel("Cancel continuing \(title)")
        case .ready, .running:
            let destination: Client = session.home.client == .codex ? .claude : .codex
            let wait = state == .running ? " when the current turn ends" : ""
            VStack(spacing: 4) {
                Button { continueSession(session) } label: { Text("Continue").frame(maxWidth: .infinity) }
                    .controlSize(.small)
                    .help("Open this conversation in \(session.home.client.agentName)\(wait)")
                    .accessibilityLabel("Continue \(title)")
                Button { continueSession(session, destination: destination) } label: { OpenInLabel(destination: destination) }
                    .buttonStyle(QuietButtonStyle()).font(.caption)
                    .help("Bring this conversation into \(destination.title) Desktop as earlier turns" + wait)
                    .accessibilityLabel("Open in \(destination.title), \(title)")
            }
            .disabled(isOpening)
        }
    }

    // A session waiting for its turn to end must not block the others.
    private var isOpening: Bool { opening.keys.contains { queue.pending[$0] == nil } }

    private func continueSession(_ session: LocalSession, destination: Client? = nil) {
        guard !isOpening, opening[session.id] == nil else { return }
        opening[session.id] = destination ?? session.home.client
        error = ""
        Task {
            defer { opening[session.id] = nil }
            do {
                try await queue.request(session, destination: destination) {
                    if let destination {
                        let task = try tasks.begin(from: session)
                        try await session.handoff(to: destination, task: task.id)
                    } else {
                        try await session.resume(openClaudeSession: openClaudeSession)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct ChainLink {
    let client: Client
    let title: String
    // The time it was last used is on the session’s own row, and would not follow this order.
    var started: Date?
    var isMissing = false
    // The session whose row opened the list.
    var isSelected = false
}

private struct ChainRow: View {
    let number: Int
    let link: ChainLink
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = link.client.tint(scheme)
        HStack(spacing: 8) {
            Text("\(number)").monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 10, alignment: .trailing)
            Text(link.client.title).fontWeight(.semibold).foregroundStyle(tint).frame(width: 44, alignment: .leading)
            Text(link.title).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(link.isMissing ? .secondary : .primary)
            if number == 1 {
                Text("Original").fontWeight(.medium).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(tint.opacity(0.16), in: Capsule())
            }
            Spacer(minLength: 0)
            if let started = link.started {
                Text(started.relativeOrDateLabel).foregroundStyle(.secondary).fixedSize()
                    .help(started.formatted(date: .complete, time: .shortened))
            }
        }
        .font(.caption).padding(.horizontal, 8).frame(height: 24)
        .background(.primary.opacity(link.isSelected ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(link.isSelected ? .isSelected : [])
    }
}
