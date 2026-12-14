import SwiftUI
import ServiceManagement

enum ProcTab: String { case projects, memory, cpu, energy }

/// The popover shows one of these below the metric tiles; it remembers the last one.
enum PopTab: String { case summary, processes, agents, dev }

struct PopoverView: View {
    @EnvironmentObject var store: Store
    @AppStorage("theme") private var themeID: ThemeID = .grafite
    @Environment(\.colorScheme) private var scheme
    @AppStorage("procTab") private var procTab: ProcTab = .projects  // remembers the last tab
    @AppStorage("popoverTab") private var tab: PopTab = .summary
    @AppStorage("textSize") private var textSize: TextSize = .standard
    private var zoom: CGFloat { textSize.factor }
    @AppStorage("language") private var language = AppLanguage.system.rawValue
    @AppStorage("cpuAlerts") private var cpuAlerts = true
    @AppStorage("cpuAlertLine") private var cpuAlertLine = 85
    // `-expand <name>` launch argument pre-opens a row (used for screenshots).
    @State private var expanded: String? = UserDefaults.standard.string(forKey: "expand")
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("aiSpend") private var aiSpendOn = true

    private var t: Theme { Theme.resolve(themeID, systemDark: scheme == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * zoom) {
            header
            if searching { searchView } else {
                tiles
                insightView
                tabBar
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8 * zoom) { tabContent }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: bodyHeight)
                footer
            }
        }
        .padding(14 * zoom)
        .frame(width: 360 * zoom)
        .background(t.bg)
        .foregroundStyle(t.text)
        .font(.system(size: 12 * zoom))
        .environment(\.theme, t)
        .environment(\.zoom, zoom)
        .onReceive(NotificationCenter.default.publisher(for: .devmonFocusSearch)) { _ in
            searching = true
            search = ""
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: procTab) { _, tab in if tab == .energy { store.loadEnergy() } }
        .onChange(of: aiSpendOn) { _, _ in store.refreshAISpend() }
        .id(language)   // rebuild every string when the language changes
        .onChange(of: language) { _, _ in store.languageChanged() }
    }

    /// The Agents card stays out of the way on Macs with no coding agents running.
    private var showAgents: Bool { !store.agentSessions.isEmpty || !store.leftovers.isEmpty }

    /// Fixed, so the popover keeps one size across tabs; shorter only on small screens. Each tab scrolls inside it.
    private var bodyHeight: CGFloat {
        let screen = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        return min(340 * zoom, max(200, screen - 320 * zoom))
    }

    // MARK: Tiles

    private var tiles: some View {
        let s = store.system
        let mem = memColor(s)
        return HStack(spacing: 6 * zoom) {
            MetricTile(label: "CPU", value: "\(Int((s.cpuUsage * 100).rounded()))%",
                       color: s.cpuUsage >= 0.9 ? t.danger : t.text, footer: .spark(store.cpuHistory, t.accent),
                       help: L("Load %@ on %ld cores", String(format: "%.1f", s.loadAvg), cores)) {
                tab = .processes; procTab = .cpu
            }
            MetricTile(label: L("Memory"), value: "\(Int((s.memFraction * 100).rounded()))%",
                       color: mem == t.ok ? t.text : mem, footer: .spark(store.memHistory, mem),
                       help: L("%@ of %@ · swap %@", Format.bytes(s.memUsed), Format.bytes(s.memTotal), Format.shortBytes(s.swapUsed))) {
                tab = .processes; procTab = .memory
            }
            MetricTile(label: L("Disk"), value: Format.shortBytes(s.diskFree),
                       color: s.diskFraction >= 0.9 ? t.danger : t.text,
                       footer: .bar(s.diskFraction, t.level(s.diskFraction, warn: 0.8, danger: 0.9)),
                       help: L("%@ free of %@", Format.bytes(s.diskFree), Format.bytes(s.diskTotal))) {
                openCleanup()
            }
            if let r = store.aiSpend {
                MetricTile(label: L("AI today"), value: AISpend.dollars(r.today), color: r.overBudget ? t.danger : t.text,
                           footer: r.dailyBudget.map { .bar(r.today / $0, r.overBudget ? t.danger : r.today / $0 >= 0.8 ? t.warn : t.ok) }
                               ?? .caption(L("%@ this month", AISpend.dollars(r.month))),
                           help: L("%@ this month", AISpend.dollars(r.month))) {
                    tab = .agents
                }
            } else {
                MetricTile(label: "GPU", value: s.gpuUsage.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", color: t.text,
                           footer: .caption("swap " + Format.shortBytes(s.swapUsed)), help: nil) {
                    tab = .processes; procTab = .cpu
                }
            }
        }
    }

    // MARK: Tabs

    private var tabBar: some View {
        let devPorts = store.portGroups.filter(\.isDev).reduce(0) { $0 + $1.ports.count }
        let items: [(PopTab, String, Int)] = [
            (.summary, L("Summary"), 0),
            (.processes, L("Processes"), 0),
            (.agents, L("Agents"), store.agentSessions.count),
            (.dev, "Dev", devPorts),
        ]
        return HStack(spacing: 2 * zoom) {
            ForEach(items, id: \.0) { id, title, count in
                Button { tab = id } label: {
                    HStack(spacing: 3 * zoom) {
                        Text(title)
                        if count > 0 { Text("\(count)").foregroundStyle(t.muted).font(.system(size: 10 * zoom)).monospacedDigit() }
                    }
                    .font(.system(size: 11.5 * zoom, weight: tab == id ? .medium : .regular))
                    .foregroundStyle(tab == id ? t.text : t.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 4 * zoom)
                    .background(tab == id ? t.line : .clear, in: RoundedRectangle(cornerRadius: 6 * zoom))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2 * zoom)
        .background(t.card, in: RoundedRectangle(cornerRadius: 8 * zoom))
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .summary:
            sectionTitle(L("Most memory"))
            Card(padding: 10) {
                appRows(store.apps.sorted { $0.rss > $1.rss }, limit: 3, value: { Format.bytes($0.rss) },
                        fraction: { $0.rss / max(1, store.system.memTotal) },
                        hint: L("Bar = share of the %@ of RAM. Red above 25%%.", Format.bytes(store.system.memTotal)))
            }
            sectionTitle(L("Worth a look"))
            Card(padding: 10) { worthALook }
            detailCard
        case .processes:
            processesCard
        case .agents:
            AISpendCard()
            if showAgents { AgentsCard() }
            else if store.aiSpend == nil { Card(padding: 10) { empty(L("No agent sessions running")) } }
        case .dev:
            Card(padding: 10) {
                sectionHeader(L("Ports"), "\(store.portGroups.filter(\.isDev).reduce(0) { $0 + $1.ports.count })")
                portsList
            }
            if !store.emulators.isEmpty {
                Card(padding: 10) { sectionHeader(L("Emulators"), "\(store.emulators.count)"); emulatorsList }
            }
            if !store.orphans.isEmpty {
                Card(padding: 10) { sectionHeader(L("Orphans"), "\(store.orphans.count)"); orphansList }
            }
            Card(padding: 10) {
                sectionHeader(L("Cleanup"), store.cleanScanning && store.cleanItems.isEmpty ? "…" : Format.shortBytes(store.cleanTotal))
                cleanupList
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 10 * zoom, weight: .medium)).kerning(0.6 * zoom)
            .foregroundStyle(t.muted).padding(.horizontal, 4 * zoom).padding(.top, 2 * zoom)
    }

    private func sectionHeader(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(t.muted)
            Spacer()
            Text(value).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
        }
        .padding(.bottom, 4 * zoom)
    }

    // MARK: Worth a look

    private struct Look: Identifiable {
        let id: String
        let color: Color
        let text: String
        let value: String
        let action: () -> Void
    }

    /// Things that need a decision, most urgent first. Each row jumps to where it can be dealt with.
    private var looks: [Look] {
        var out: [Look] = []
        for d in store.health.bluetooth where d.lowest <= 15 {
            out.append(Look(id: "bt-" + d.name, color: t.danger, text: L("%@ battery low", d.name), value: d.levels) {})
        }
        let left = store.leftovers
        if !left.isEmpty {
            out.append(Look(id: "left", color: t.warn, text: L("Left behind by agents · %ld", left.reduce(0) { $0 + $1.count }),
                            value: Format.bytes(left.reduce(0) { $0 + $1.rss })) { tab = .agents })
        }
        if !store.orphans.isEmpty {
            out.append(Look(id: "orphans", color: t.warn, text: L("Orphan processes · %ld", store.orphans.count),
                            value: Format.bytes(store.orphans.reduce(0) { $0 + $1.proc.rss })) { tab = .dev })
        }
        for g in store.portGroups where g.isDev && g.isExposed {
            out.append(Look(id: "port-\(g.pid)", color: t.warn, text: L("Port %@ open to the network", ":\(g.ports[0].port)"),
                            value: g.name) { tab = .dev })
        }
        if !store.emulators.isEmpty {
            // iOS simulators have no process of their own to measure, so their size can be 0.
            let emuRSS = store.emulators.reduce(0) { $0 + $1.rss }
            out.append(Look(id: "emu", color: t.muted, text: L("Emulators running · %ld", store.emulators.count),
                            value: emuRSS > 0 ? Format.bytes(emuRSS) : "") { tab = .dev })
        }
        if !store.health.sleepBlockers.isEmpty {
            out.append(Look(id: "sleep", color: t.muted, text: L("Preventing sleep: %@", store.health.sleepBlockers.prefix(2).joined(separator: ", ")),
                            value: "") {})
        }
        if store.cleanTotal > 0 {
            out.append(Look(id: "clean", color: t.ok, text: L("Space to clean"), value: Format.bytes(store.cleanTotal)) { openCleanup() })
        }
        return out
    }

    @ViewBuilder private var worthALook: some View {
        let items = looks
        if items.isEmpty {
            Label(L("All clear"), systemImage: "checkmark.circle").foregroundStyle(t.ok).padding(.vertical, 4 * zoom)
        }
        ForEach(Array(items.enumerated()), id: \.element.id) { i, l in
            if i > 0 { Divider().overlay(t.line) }
            Button(action: l.action) {
                HStack(spacing: 8 * zoom) {
                    Circle().fill(l.color).frame(width: 6 * zoom, height: 6 * zoom)
                    Text(l.text).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 6 * zoom)
                    Text(l.value).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1).monospacedDigit()
                }
                .padding(.vertical, 5 * zoom)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1 * zoom) {
                Text("MacBook").font(.system(size: 14 * zoom, weight: .medium))
                Text(L("%@ · up %@", store.system.model, Format.duration(store.system.uptime)))
                    .font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1).fixedSize()
            }
            Spacer(minLength: 6 * zoom)
            VStack(alignment: .trailing, spacing: 0 * zoom) {
                Text("↓\(Format.rate(store.system.netIn))")
                Text("↑\(Format.rate(store.system.netOut))")
            }
            .font(.system(size: 9 * zoom, design: .monospaced)).foregroundStyle(t.muted)
            Button { searching.toggle(); search = ""; searchFocused = searching } label: {
                Image(systemName: searching ? "xmark" : "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(t.muted).help(L("Search processes (⌥M)"))
            settingsMenu
        }
    }

    private var settingsMenu: some View {
        Menu {
            Picker(L("Text size"), selection: $textSize) {
                ForEach(TextSize.allCases) { Text($0.label).tag($0) }
            }
            Picker(L("Theme"), selection: $themeID) {
                ForEach(ThemeID.allCases) { Text($0.label).tag($0) }
            }
            Picker(L("Language"), selection: $language) {
                ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Toggle(L("CPU alerts"), isOn: Binding(get: { cpuAlerts }, set: { on in
                cpuAlerts = on
                if on { store.cpuAlerts?.requestPermission() }
            }))
            Picker(L("Alert when CPU stays above"), selection: $cpuAlertLine) {
                ForEach(CPUAlerts.lines, id: \.self) { Text(verbatim: "\($0)%").tag($0) }
            }
            .disabled(!cpuAlerts)
            Button(L("Open cleanup…")) { openCleanup() }
            if store.aiSpendScript != nil {
                Toggle(L("AI spend"), isOn: $aiSpendOn)
            }
            // SMAppService.status is an XPC call; read it once, not on every render.
            Toggle(L("Open at login"), isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
            ))
            Divider()
            Button(L("Copy diagnostics")) { copyDiagnostics() }
            Button(L("Quit DevMon")) { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(t.muted)
    }

    // MARK: Search

    private var searchView: some View {
        let q = search.lowercased()
        let rows = store.apps
            .filter { q.isEmpty || $0.name.lowercased().contains(q) }
            .sorted { $0.rss > $1.rss }
            .prefix(12)
        return VStack(alignment: .leading, spacing: 8 * zoom) {
            TextField(L("Process name"), text: $search)
                .textFieldStyle(.plain)
                .padding(8 * zoom)
                .background(t.card, in: RoundedRectangle(cornerRadius: 8 * zoom))
                .focused($searchFocused)
                .onExitCommand { searching = false }
            Card {
                ForEach(Array(rows)) { a in
                    KillableRow(confirmText: a.pids.count > 1 ? L("Quit %@ (%ld processes)?", a.name, a.pids.count) : L("Quit %@?", a.name), onKill: { store.terminate(pids: a.pids, force: $0) }) {
                        Text(a.name).lineLimit(1)
                        Spacer()
                        Text("\(Format.bytes(a.rss)) · \(Int(a.cpu))%").foregroundStyle(t.muted).font(.system(size: 11 * zoom))
                    }
                }
                if rows.isEmpty { Text(L("No process found")).foregroundStyle(t.muted) }
            }
        }
    }

    // MARK: Insight

    @ViewBuilder private var insightView: some View {
        if let msg = store.resolvedMessage {
            HStack(spacing: 6 * zoom) {
                Image(systemName: "checkmark.circle").foregroundStyle(t.ok)
                Text(msg)
            }
            .padding(10 * zoom).frame(maxWidth: .infinity, alignment: .leading)
            .background(t.ok.opacity(0.14), in: RoundedRectangle(cornerRadius: 10 * zoom))
        } else if let i = store.insight {
            let color = i.level == .danger ? t.danger : t.warn
            VStack(alignment: .leading, spacing: 3 * zoom) {
                HStack {
                    Label(i.title, systemImage: "exclamationmark.triangle").font(.system(size: 12 * zoom, weight: .medium))
                        .foregroundStyle(t.text)
                    Spacer()
                    if !i.actionLabel.isEmpty {
                        Pill(label: i.actionLabel, destructive: i.level == .danger) {
                            if i.action == .openCleanup { openCleanup() } else { store.runInsightAction() }
                        }
                    }
                }
                Text(i.detail).foregroundStyle(t.muted).font(.system(size: 11 * zoom))
            }
            .padding(10 * zoom)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10 * zoom))
        }
    }

    // MARK: Full

    /// Per-core load and where memory goes, for people who want the Activity Monitor view.
    private var detailCard: some View {
        let s = store.system
        let segments: [(String, Double, Color)] = [
            (L("Apps"), s.memApp, t.accent),
            (L("Wired"), s.memWired, t.warn),
            (L("Compressed"), s.memCompressed, t.danger),
            (L("Cache"), s.memCached, t.muted),
        ]
        return Card(padding: 10) {
            VStack(alignment: .leading, spacing: 8 * zoom) {
                HStack {
                    Text(L("Cores")).foregroundStyle(t.muted)
                    Spacer()
                    Text(L("%ld performance · %ld efficiency", s.perfCores, s.effCores)).font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                }
                HStack(alignment: .bottom, spacing: 3 * zoom) {
                    ForEach(Array(s.coreUsage.enumerated()), id: \.offset) { _, v in
                        GeometryReader { g in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 2 * zoom).fill(t.line)
                                RoundedRectangle(cornerRadius: 2 * zoom).fill(t.level(v, warn: 0.7, danger: 0.9) == t.ok ? t.accent : t.level(v, warn: 0.7, danger: 0.9))
                                    .frame(height: g.size.height * max(0.02, min(1, v)))
                            }
                        }
                    }
                }
                .frame(height: 28 * zoom)
                Divider().overlay(t.line)
                HStack {
                    Text(L("Memory")).foregroundStyle(t.muted)
                    Spacer()
                    Text(L("%@ of %@", Format.bytes(s.memUsed), Format.bytes(s.memTotal))).font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                }
                GeometryReader { g in
                    HStack(spacing: 1 * zoom) {
                        ForEach(segments, id: \.0) { _, v, c in
                            Rectangle().fill(c).frame(width: g.size.width * min(1, v / max(1, s.memTotal)))
                        }
                        Spacer(minLength: 0 * zoom)
                    }
                    .background(t.line)
                    .clipShape(Capsule())
                }
                .frame(height: 6 * zoom)
                HStack(spacing: 10 * zoom) {
                    ForEach(segments, id: \.0) { name, v, c in
                        HStack(spacing: 3 * zoom) {
                            Circle().fill(c).frame(width: 6 * zoom, height: 6 * zoom)
                            Text("\(name) \(Format.shortBytes(v))")
                        }
                    }
                }
                .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
            }
        }
    }

    private func memColor(_ s: SystemSnapshot) -> Color {
        if s.memPressureLevel >= 4 || s.swapFraction > 0.6 { return t.danger }
        if s.memPressureLevel == 2 || s.memFraction > 0.8 { return t.warn }
        return t.ok
    }

    // MARK: Processes

    private var processesCard: some View {
        Card {
            HStack {
                Text(L("Processes")).foregroundStyle(t.muted)
                Spacer()
                Segmented(options: [(.projects, L("Projects")), (.memory, L("Memory")), (.cpu, "CPU"), (.energy, L("Energy"))],
                          selection: $procTab)
            }
            .padding(.bottom, 4 * zoom)
            switch procTab {
            case .projects: projectRows
            case .memory: appRows(store.apps.sorted { $0.rss > $1.rss }, value: { Format.bytes($0.rss) },
                                  fraction: { $0.rss / max(1, store.system.memTotal) },
                                  hint: L("Bar = share of the %@ of RAM. Red above 25%%.", Format.bytes(store.system.memTotal)))
            case .cpu: appRows(store.apps.sorted { $0.cpu > $1.cpu }, value: { "\(Int($0.cpu))%" },
                               fraction: { $0.cpu / Double(max(1, cores) * 100) },
                               hint: L("100%% = 1 core. Bar = share of all %ld cores.", cores))
            case .energy:
                let rows = store.apps.filter { $0.energy != nil }.sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }
                if rows.isEmpty { Text(L("Measuring…")).foregroundStyle(t.muted).padding(.vertical, 4 * zoom) }
                appRows(rows, value: { energyLabel($0.energy ?? 0) }, fraction: { ($0.energy ?? 0) / 100 },
                        hint: L("Energy impact as measured by macOS."))
            }
        }
    }

    private func energyLabel(_ e: Double) -> String { e > 40 ? L("high") : e > 10 ? L("medium") : L("low") }

    private var projectRows: some View {
        let groups = store.projects.prefix(10)
        return VStack(spacing: 0 * zoom) {
            if groups.isEmpty { Text(L("No project processes running")).foregroundStyle(t.muted).padding(.vertical, 4 * zoom) }
            ForEach(Array(groups)) { g in
                VStack(spacing: 3 * zoom) {
                    KillableRow(confirmText: L("Quit everything in %@?", g.name),
                                onKill: { store.terminate(pids: g.procs.map(\.pid), force: $0) }) {
                        Image(systemName: g.isWorktree ? "arrow.triangle.branch" : "folder")
                            .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                        Text(g.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(projectDetail(g)).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1)
                    }
                    Bar(fraction: g.rss / max(1, store.system.memTotal), color: barColor(g.rss / max(1, store.system.memTotal)))
                }
            }
        }
    }

    private func projectDetail(_ g: ProjectGroup) -> String {
        var parts = [L("%ld proc", g.procs.count)]
        if let p = g.ports.sorted().first { parts.append(":\(p)") }
        parts.append(Format.bytes(g.rss))
        return parts.joined(separator: " · ")
    }

    private func appRows(_ rows: [AppRow], limit: Int = 10, value: @escaping (AppRow) -> String,
                         fraction: @escaping (AppRow) -> Double, hint: String) -> some View {
        VStack(spacing: 0 * zoom) {
            ForEach(Array(rows.prefix(limit))) { a in
                VStack(spacing: 3 * zoom) {
                    KillableRow(confirmText: a.pids.count > 1 ? L("Quit %@ (%ld processes)?", a.name, a.pids.count) : L("Quit %@?", a.name), onKill: { store.terminate(pids: a.pids, force: $0) }) {
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) { expanded = expanded == a.name ? nil : a.name }
                        } label: {
                            HStack(spacing: 6 * zoom) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8 * zoom, weight: .bold)).foregroundStyle(t.muted)
                                    .rotationEffect(.degrees(expanded == a.name ? 90 : 0))
                                Text(a.name).lineLimit(1)
                                if a.pids.count > 1 { Text(L("%ld proc", a.pids.count)).font(.system(size: 10 * zoom)).foregroundStyle(t.muted) }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Show each process"))
                        Text(value(a)).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit()
                            .help(hint)
                    }
                    Bar(fraction: fraction(a), color: barColor(fraction(a))).help(hint)
                    if expanded == a.name { detailRows(a) }
                }
            }
        }
    }

    /// The processes behind an aggregated row: what each one runs and which project it belongs to.
    private func detailRows(_ a: AppRow) -> some View {
        let items = store.details(of: a)
        return VStack(spacing: 0 * zoom) {
            ForEach(items.prefix(8)) { d in
                KillableRow(confirmText: L("Quit %@ (pid %d)?", d.what, d.pid),
                            onKill: { store.terminate(pids: [d.pid], force: $0) }) {
                    Text(d.what).font(.system(size: 11 * zoom)).lineLimit(1).truncationMode(.middle)
                    if !d.project.isEmpty {
                        Text(d.project).font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4 * zoom)
                    Text(Format.bytes(d.rss)).font(.system(size: 10 * zoom)).foregroundStyle(t.muted).monospacedDigit()
                }
                .help("pid \(d.pid) · \(Int(d.cpu))% CPU")
            }
            if items.count > 8 {
                Text(L("+%ld smaller", items.count - 8)).font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2 * zoom)
            }
        }
        .padding(.leading, 14 * zoom)
        .padding(.top, 2 * zoom)
        .overlay(alignment: .leading) { Rectangle().fill(t.line).frame(width: 1 * zoom).padding(.leading, 4 * zoom) }
    }

    /// Red only when one row holds more than a quarter of the resource.
    private func barColor(_ fraction: Double) -> Color { fraction > 0.25 ? t.danger : t.muted.opacity(0.6) }

    private var cores: Int { store.system.perfCores + store.system.effCores }

    // MARK: Dev

    private func devRow<Trailing: View>(_ title: String, _ detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0 * zoom) {
            Divider().overlay(t.line)
            HStack(spacing: 6 * zoom) {
                Text(title).font(.system(size: 12 * zoom, design: .monospaced)).lineLimit(1)
                Text(detail).foregroundStyle(t.muted).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4 * zoom)
                trailing()
            }
            .padding(.vertical, 5 * zoom)
            .contentShape(Rectangle())
            .revealsActionsOnHover()
        }
    }

    /// One row per process. Dev listeners first; everything else folds into "System and apps".
    @ViewBuilder private var portsList: some View {
        let dev = store.portGroups.filter(\.isDev)
        let other = store.portGroups.filter { !$0.isDev }
        if store.portGroups.isEmpty { empty(L("No listening ports")) }
        else if dev.isEmpty { empty(L("No dev ports listening")) }
        ForEach(dev.prefix(showAllPorts ? 30 : 5)) { portRow($0) }
        if dev.count > 5 {
            Divider().overlay(t.line)
            Button(showAllPorts ? L("Show less") : L("Show all (+%ld)", dev.count - 5)) { showAllPorts.toggle() }
                .buttonStyle(.plain).foregroundStyle(t.accent).font(.system(size: 11 * zoom)).padding(.top, 5 * zoom)
        }
        if !other.isEmpty {
            Divider().overlay(t.line)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { showSystemPorts.toggle() }
            } label: {
                HStack(spacing: 6 * zoom) {
                    chevron(open: showSystemPorts)
                    Text(L("System and apps · %ld", other.count))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(t.muted).font(.system(size: 11 * zoom))
            .padding(.vertical, 5 * zoom)
            .accessibilityValue(showSystemPorts ? L("expanded") : L("collapsed"))
            if showSystemPorts { ForEach(other) { portRow($0) } }
        }
    }

    private func chevron(open: Bool) -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8 * zoom, weight: .bold)).foregroundStyle(t.muted)
            .rotationEffect(.degrees(open ? 90 : 0))
            .frame(width: 8 * zoom)
    }

    private var exposureIcon: some View {
        Image(systemName: "exclamationmark.triangle")
            .font(.system(size: 10 * zoom)).foregroundStyle(t.warn)
            .help(L("Listening on all network interfaces, so other devices on your network can reach it"))
            .accessibilityLabel(L("Exposed to the network"))
    }

    /// One process: `:3000  node · app` for a single port, or `› OpenCode  ×10 ports` that expands to every port.
    private func portRow(_ g: PortGroup) -> some View {
        let open = expandedPorts.contains(g.pid)
        return VStack(spacing: 0) {
            Divider().overlay(t.line)
            HStack(spacing: 6 * zoom) {
                if g.ports.count > 1 {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            if open { expandedPorts.remove(g.pid) } else { expandedPorts.insert(g.pid) }
                        }
                    } label: {
                        HStack(spacing: 6 * zoom) {
                            chevron(open: open)
                            Text(g.name).lineLimit(1).truncationMode(.middle)
                            if !g.project.isEmpty {
                                Text(g.project).foregroundStyle(t.muted).lineLimit(1).truncationMode(.middle)
                            }
                            Text(L("×%ld ports", g.ports.count))
                                .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
                                .padding(.horizontal, 5 * zoom).padding(.vertical, 1 * zoom)
                                .background(t.line, in: RoundedRectangle(cornerRadius: 4 * zoom))
                                .fixedSize().layoutPriority(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L("Show each port"))
                    .accessibilityLabel(L("%@, %ld ports", g.name, g.ports.count))
                    .accessibilityValue(open ? L("expanded") : L("collapsed"))
                } else {
                    Text(verbatim: ":\(g.ports[0].port)").font(.system(size: 12 * zoom, design: .monospaced)).lineLimit(1)
                    Text(g.project.isEmpty ? g.name : "\(g.name) · \(g.project)")
                        .foregroundStyle(t.muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4 * zoom)
                if g.isExposed { exposureIcon }
                ConfirmPill(label: L("Stop")) { store.terminate(pids: [g.pid], force: false) }
            }
            .padding(.vertical, 5 * zoom)
            .contentShape(Rectangle())
            .revealsActionsOnHover()
            if open && g.ports.count > 1 {
                VStack(spacing: 0) {
                    ForEach(g.ports) { p in
                        HStack(spacing: 6 * zoom) {
                            Text(verbatim: ":\(p.port)").font(.system(size: 11 * zoom, design: .monospaced)).lineLimit(1)
                            Text(p.host).font(.system(size: 10 * zoom)).foregroundStyle(t.muted).lineLimit(1)
                            Spacer(minLength: 4 * zoom)
                            if p.isExposed { exposureIcon }
                        }
                        .padding(.vertical, 2 * zoom)
                    }
                }
                .padding(.leading, 14 * zoom).padding(.bottom, 4 * zoom)
                .overlay(alignment: .leading) { Rectangle().fill(t.line).frame(width: 1).padding(.leading, 4 * zoom) }
            }
        }
        // Screenshot hook: `-expandPort <name>` opens that group on launch.
        .onAppear {
            if UserDefaults.standard.string(forKey: "expandPort") == g.name { expandedPorts.insert(g.pid) }
        }
    }

    @State private var showAllPorts = false
    @State private var showSystemPorts = UserDefaults.standard.bool(forKey: "showSystemPorts")
    @State private var expandedPorts: Set<pid_t> = []

    @ViewBuilder private var emulatorsList: some View {
        if store.emulators.isEmpty { empty(L("No simulator or emulator running")) }
        ForEach(store.emulators) { e in
            devRow(e.name, "\(e.kind.rawValue)\(e.rss > 0 ? " · " + Format.bytes(e.rss) : "")") {
                ConfirmPill(label: L("Shut down")) { store.shutdown(e) }
            }
        }
    }

    @ViewBuilder private var orphansList: some View {
        if store.orphans.isEmpty { empty(L("No orphan processes")) }
        ForEach(store.orphans.prefix(6)) { o in
            devRow(o.proc.name, "\(Format.bytes(o.proc.rss)) · \(o.reason)") {
                ConfirmPill(label: L("Quit")) { store.terminate(pids: [o.proc.pid], force: false) }
            }
        }
        if store.orphans.count > 1 {
            devRow(L("All"), L("%ld processes", store.orphans.count)) {
                ConfirmPill(label: L("Quit all")) { store.terminate(pids: store.orphans.map(\.proc.pid), force: false) }
            }
        }
    }

    /// The popover only previews; the checklist lives in the cleanup window.
    @ViewBuilder private var cleanupList: some View {
        if store.cleanItems.isEmpty { empty(store.cleanScanning ? L("Measuring folders…") : L("Nothing to clean")) }
        let byCategory = CleanCategory.allCases.compactMap { cat -> (CleanCategory, Double)? in
            let total = store.cleanItems.filter { $0.category == cat }.reduce(0) { $0 + $1.size }
            return total > 0 ? (cat, total) : nil
        }.sorted { $0.1 > $1.1 }
        ForEach(byCategory.prefix(5), id: \.0) { cat, total in
            devRow(cat.title, Format.bytes(total)) { EmptyView() }
        }
        if !store.cleanItems.isEmpty {
            Divider().overlay(t.line)
            HStack {
                Text(L("%@ of safe items already selected", Format.bytes(store.cleanSelectedTotal))).foregroundStyle(t.muted)
                Spacer()
                Pill(label: L("Open cleanup…")) { openCleanup() }
            }
            .font(.system(size: 11 * zoom)).padding(.top, 6 * zoom)
        }
    }

    private func openCleanup() { CleanupWindow.shared.show(store: store) }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(t.muted).padding(.vertical, 6 * zoom).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Footer (health)

    private func batteryText(_ b: BatteryInfo) -> String {
        var parts = ["\(b.percent)%"]
        if let m = b.minutesLeft { parts.append("\(m / 60)h\(String(format: "%02d", m % 60))") }
        else { parts.append(b.charging ? L("charging") : L("plugged in")) }
        if let c = b.cycles { parts.append(L("%ld cycles", c)) }
        if let h = b.health { parts.append(L("health %ld%%", h)) }
        return parts.joined(separator: " · ")
    }

    private var thermalText: String {
        switch store.system.thermal {
        case .nominal: L("· thermal ok")
        case .fair: L("· warm")
        case .serious: L("· hot")
        case .critical: L("· critical")
        @unknown default: ""
        }
    }

    /// Keep-awake and the machine's health in one line; Bluetooth and sleep blockers surface under Worth a look.
    private var footer: some View {
        let h = store.health
        return HStack(spacing: 8 * zoom) {
            Toggle("", isOn: Binding(get: { store.caffeinated }, set: { _ in store.toggleCaffeinate() }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(t.ok)
            Text(L("Keep awake")).foregroundStyle(t.muted)
            Spacer(minLength: 6 * zoom)
            Group {
                if let b = h.battery {
                    Label("\(b.percent)%", systemImage: b.onAC ? "battery.100.bolt" : "battery.75").help(batteryText(b))
                }
                if let ok = h.ssdOK {
                    Text("SSD ") + Text(ok ? L("ok") : L("failing")).foregroundStyle(ok ? t.muted : t.danger)
                }
                Text(thermalText).foregroundStyle(store.system.thermal.rawValue >= 2 ? t.warn : t.muted)
            }
            .foregroundStyle(t.muted).lineLimit(1)
        }
        .font(.system(size: 11 * zoom))
        .padding(.horizontal, 2 * zoom)
    }

    private func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(store.diagnosticsText(), forType: .string)
    }
}

struct MutedIcon: LabelStyle {
    @Environment(\.zoom) private var zoom
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5 * zoom) {
            configuration.icon.foregroundStyle(color).frame(width: 14 * zoom)
            configuration.title
        }
    }
}

extension Notification.Name {
    static let devmonFocusSearch = Notification.Name("devmonFocusSearch")
    static let devmonShowPopover = Notification.Name("devmonShowPopover")
}
