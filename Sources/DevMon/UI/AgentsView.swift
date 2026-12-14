import SwiftUI

/// Coding-agent sessions: what each one is, which projects it touches, and what its tree costs.
struct AgentsCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    // `-expandAgent <title or harness>` opens a session on launch (screenshots).
    // Keyed by session, not pid: T3 Code relaunches the `claude` process every turn.
    @State private var expanded: Set<String> = []
    @State private var showLeftovers = UserDefaults.standard.bool(forKey: "showLeftovers")
    @State private var showAll = false
    private let visible = 4

    var body: some View {
        let sessions = store.agentSessions
        Card(padding: 10) {
            HStack {
                Text(L("Agents")).foregroundStyle(t.muted)
                Spacer()
                Text(summary).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
            }
            .padding(.bottom, 2 * zoom)
            // Left-behind processes first: they are the part you act on.
            if !store.leftovers.isEmpty { leftoversSection }
            if sessions.isEmpty {
                Text(L("No agent sessions running")).foregroundStyle(t.muted).padding(.vertical, 4 * zoom)
            }
            ForEach(sessions.prefix(showAll ? sessions.count : visible), id: \.key) { sessionRow($0) }
            if sessions.count > visible {
                Divider().overlay(t.line)
                Button(showAll ? L("Show less") : L("Show all (+%ld)", sessions.count - visible)) {
                    withAnimation(.easeOut(duration: 0.15)) { showAll.toggle() }
                }
                .buttonStyle(.plain).foregroundStyle(t.accent).font(.system(size: 11 * zoom)).padding(.vertical, 5 * zoom)
            }
            if !store.agentHelpers.isEmpty { helpersRow }
        }
    }

    private var summary: String {
        let sessions = store.agentSessions
        let rss = sessions.reduce(0) { $0 + $1.rss }
        return sessions.isEmpty ? "" : "\(L("%ld sessions", sessions.count)) · \(Format.bytes(rss))"
    }

    /// Processes a host app starts with no saved history (T3 Code naming a chat, for example): one quiet line.
    private var helpersRow: some View {
        let helpers = store.agentHelpers
        return VStack(spacing: 0) {
            Divider().overlay(t.line)
            HStack(spacing: 6 * zoom) {
                Text(L("Helpers without history · %ld", helpers.count))
                Spacer(minLength: 4 * zoom)
                Text(Format.bytes(helpers.reduce(0) { $0 + $1.rss })).monospacedDigit()
                ConfirmPill(label: L("Quit")) { store.terminate(pids: helpers.flatMap { $0.pids.reversed() }, force: false) }
            }
            .font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
            .padding(.vertical, 5 * zoom)
            .contentShape(Rectangle())
            .revealsActionsOnHover()
            .help(L("Short-lived agent processes a host app starts, for example to name a chat. They keep no history."))
        }
    }

    // MARK: Session

    private func sessionRow(_ s: AgentSession) -> some View {
        let open = expanded.contains(s.key)
        return VStack(alignment: .leading, spacing: 2 * zoom) {
            Divider().overlay(t.line)
            KillableRow(confirmText: L("Stop this %@ session (%ld processes)?", s.harness, s.pids.count),
                        onKill: { store.terminate(pids: s.pids.reversed(), force: $0) }) {
                Button { toggle(s.key) } label: {
                    HStack(spacing: 6 * zoom) {
                        chevron(open: open)
                        Text(s.title ?? s.harness).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4 * zoom)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Show what this session runs"))
                .accessibilityValue(open ? L("expanded") : L("collapsed"))
                Text(Format.bytes(s.rss)).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
            }
            Group {
                Text(meta(s)).lineLimit(1).truncationMode(.middle)
                projectsLine(s)
            }
            .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
            .padding(.leading, 14 * zoom)
            if open { details(s) }
        }
        .padding(.bottom, 3 * zoom)
        .onAppear {
            if let want = UserDefaults.standard.string(forKey: "expandAgent"), want == s.title || want == s.harness { expanded.insert(s.key) }
        }
    }

    /// "Claude Code · opus-5-5 · T3 Code · 2h 10m"
    private func meta(_ s: AgentSession) -> String {
        var parts = [s.harness]
        if let m = s.model { parts.append(m) }
        if let h = s.host { parts.append(h) }
        parts.append(Format.duration(Date().timeIntervalSince(s.startTime)))
        return parts.joined(separator: " · ")
    }

    /// Where the session opened, then where its commands run right now: "veho → devmon, api".
    private func projectsLine(_ s: AgentSession) -> some View {
        let elsewhere = s.work.map(\.project).filter { $0 != s.home }
        return HStack(spacing: 4 * zoom) {
            Image(systemName: "folder").font(.system(size: 9 * zoom))
            Text(s.home).lineLimit(1)
            if !elsewhere.isEmpty {
                Image(systemName: "arrow.right").font(.system(size: 8 * zoom))
                Text(elsewhere.joined(separator: ", ")).foregroundStyle(t.text).lineLimit(1).truncationMode(.tail)
            }
        }
        .help(s.homePath)
    }

    private func details(_ s: AgentSession) -> some View {
        VStack(alignment: .leading, spacing: 2 * zoom) {
            if !s.work.isEmpty {
                label(L("Working in"))
                ForEach(s.work) { w in
                    HStack(spacing: 6 * zoom) {
                        Text(w.project).lineLimit(1)
                        Text(w.commands.prefix(3).joined(separator: ", ")).foregroundStyle(t.muted).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4 * zoom)
                        Text(Format.bytes(w.rss)).foregroundStyle(t.muted).monospacedDigit()
                    }
                    .help(L("pids %@ · %ld%% CPU", w.pids.map(String.init).joined(separator: ", "), Int(w.cpu)))
                }
            }
            if !s.mcps.isEmpty {
                label(L("MCP servers"))
                ForEach(s.mcps) { m in
                    HStack(spacing: 6 * zoom) {
                        Text(m.name).lineLimit(1)
                        Spacer(minLength: 4 * zoom)
                        Text(Format.bytes(m.rss)).foregroundStyle(t.muted).monospacedDigit()
                        ConfirmPill(label: L("Stop")) { store.terminate(pids: m.pids.reversed(), force: false) }
                            .help(L("The session loses this server's tools until it restarts it."))
                    }
                    .contentShape(Rectangle())
                    .revealsActionsOnHover()
                }
            }
            if !s.ports.isEmpty {
                HStack(spacing: 6 * zoom) {
                    label(L("Ports"))
                    Text(verbatim: s.ports.map { ":\($0)" }.joined(separator: " ")).font(.system(size: 11 * zoom, design: .monospaced))
                }
            }
        }
        .font(.system(size: 11 * zoom))
        .padding(.leading, 14 * zoom).padding(.top, 2 * zoom)
        .overlay(alignment: .leading) { Rectangle().fill(t.line).frame(width: 1).padding(.leading, 4 * zoom) }
    }

    // MARK: Leftovers

    private var leftoversSection: some View {
        let rss = store.leftovers.reduce(0) { $0 + $1.rss }
        let count = store.leftovers.reduce(0) { $0 + $1.count }
        return VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(t.line)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { showLeftovers.toggle() }
            } label: {
                HStack(spacing: 6 * zoom) {
                    chevron(open: showLeftovers)
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 10 * zoom)).foregroundStyle(t.warn)
                    Text(L("Left behind by agents · %ld", count))
                    Spacer(minLength: 4 * zoom)
                    Text(Format.bytes(rss)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(t.muted).font(.system(size: 11 * zoom))
            .padding(.vertical, 5 * zoom)
            .help(L("Processes still running in an agent's worktree after the session that started them ended."))
            .accessibilityValue(showLeftovers ? L("expanded") : L("collapsed"))
            if showLeftovers {
                ForEach(store.leftovers) { l in
                    HStack(spacing: 6 * zoom) {
                        VStack(alignment: .leading, spacing: 1 * zoom) {
                            (Text(l.count > 1 ? "\(l.name) ×\(l.count)" : l.name)
                             + Text(" · \(l.harness)").font(.system(size: 10 * zoom)).foregroundStyle(t.muted)).lineLimit(1)
                            HStack(spacing: 0) {
                                Text(l.worktree).lineLimit(1).truncationMode(.tail)
                                Text(" · \(L("%@ ago", Format.duration(Date().timeIntervalSince(l.oldest))))")
                                    .lineLimit(1).fixedSize()
                            }
                            .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                            .help(l.worktree)
                        }
                        Spacer(minLength: 4 * zoom)
                        Text(Format.bytes(l.rss)).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
                        ConfirmPill(label: L("Quit")) { store.terminate(pids: l.pids.reversed(), force: false) }
                    }
                    .padding(.vertical, 3 * zoom)
                    .contentShape(Rectangle())
                    .revealsActionsOnHover()
                    .help(L("pids %@", l.pids.map(String.init).joined(separator: ", ")))
                }
                if store.leftovers.count > 1 {
                    HStack {
                        Spacer()
                        ConfirmPill(label: L("Quit all")) { store.terminate(pids: store.leftovers.flatMap(\.pids).reversed(), force: false) }
                    }
                    .padding(.vertical, 3 * zoom)
                }
            }
        }
    }

    // MARK: Bits

    private func toggle(_ key: String) {
        withAnimation(.easeOut(duration: 0.15)) {
            if expanded.contains(key) { expanded.remove(key) } else { expanded.insert(key) }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10 * zoom)).foregroundStyle(t.muted).padding(.top, 3 * zoom)
    }

    private func chevron(open: Bool) -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8 * zoom, weight: .bold)).foregroundStyle(t.muted)
            .rotationEffect(.degrees(open ? 90 : 0))
            .frame(width: 8 * zoom)
    }
}

/// Compact mode: one line, so a glance tells you agents are running and what they cost.
struct AgentsSummaryRow: View {
    @EnvironmentObject var store: Store
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t

    var body: some View {
        let sessions = store.agentSessions
        let rss = sessions.reduce(0) { $0 + $1.rss }
        let left = store.leftovers.reduce(0) { $0 + $1.count }
        Card(padding: 10) {
            HStack(spacing: 6 * zoom) {
                Text(L("Agents")).frame(width: 58 * zoom, alignment: .leading)
                Text("\(L("%ld sessions", sessions.count)) · \(Format.bytes(rss))").foregroundStyle(t.muted).monospacedDigit()
                Spacer(minLength: 4 * zoom)
                if left > 0 {
                    Label(L("%ld left behind", left), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(t.warn).font(.system(size: 11 * zoom))
                }
            }
        }
    }
}
