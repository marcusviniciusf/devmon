import SwiftUI

// Lists shared by the popover and the main window, so both show the same rows and actions.

// MARK: Tiles

/// CPU, memory, disk and AI spend today (GPU when AI Usage is not installed). A click opens what explains the number.
struct MetricTiles: View {
    enum Target { case cpu, memory, disk, ai }
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom
    let open: (Target) -> Void

    var body: some View {
        let s = store.system
        let mem = memColor(s)
        return HStack(spacing: 6 * zoom) {
            MetricTile(label: "CPU", value: "\(Int((s.cpuUsage * 100).rounded()))%",
                       color: s.cpuUsage >= 0.9 ? t.danger : t.text, footer: .spark(store.cpuHistory, t.accent),
                       help: L("Load %@ on %ld cores", String(format: "%.1f", s.loadAvg), cores)) {
                open(.cpu)
            }
            MetricTile(label: L("Memory"), value: "\(Int((s.memFraction * 100).rounded()))%",
                       color: mem == t.ok ? t.text : mem, footer: .spark(store.memHistory, mem),
                       help: L("%@ of %@ · swap %@", Format.bytes(s.memUsed), Format.bytes(s.memTotal), Format.shortBytes(s.swapUsed))) {
                open(.memory)
            }
            MetricTile(label: L("Disk"), value: Format.shortBytes(s.diskFree),
                       color: s.diskFraction >= 0.9 ? t.danger : t.text,
                       footer: .bar(s.diskFraction, t.level(s.diskFraction, warn: 0.8, danger: 0.9)),
                       help: L("%@ free of %@", Format.bytes(s.diskFree), Format.bytes(s.diskTotal))) {
                open(.disk)
            }
            if let r = store.aiSpend {
                MetricTile(label: L("AI today"), value: AISpend.dollars(r.today), color: r.overBudget ? t.danger : t.text,
                           footer: r.dailyBudget.map { .bar(r.today / $0, r.overBudget ? t.danger : r.today / $0 >= 0.8 ? t.warn : t.ok) }
                               ?? .caption(L("%@ this month", AISpend.dollars(r.month))),
                           help: L("%@ this month", AISpend.dollars(r.month))) {
                    open(.ai)
                }
            } else {
                MetricTile(label: "GPU", value: s.gpuUsage.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", color: t.text,
                           footer: .caption("swap " + Format.shortBytes(s.swapUsed)), help: nil) {
                    open(.cpu)
                }
            }
        }
    }

    private func memColor(_ s: SystemSnapshot) -> Color {
        if s.memPressureLevel >= 4 || s.swapFraction > 0.6 { return t.danger }
        if s.memPressureLevel == 2 || s.memFraction > 0.8 { return t.warn }
        return t.ok
    }

    private var cores: Int { store.system.perfCores + store.system.effCores }
}

// MARK: Worth a look

/// Where an item under "Worth a look" can be dealt with.
enum LookTarget { case agents, dev, cleanup, updates, none }

struct LookItem: Identifiable {
    enum Level { case danger, warn, info, ok }
    let id: String
    let level: Level
    let text: String
    let value: String
    let target: LookTarget
}

extension Store {
    /// Things that need a decision, most urgent first.
    var looks: [LookItem] {
        var out: [LookItem] = []
        for d in health.bluetooth where d.lowest <= 15 {
            out.append(LookItem(id: "bt-" + d.name, level: .danger, text: L("%@ battery low", d.name), value: d.levels, target: .none))
        }
        if !leftovers.isEmpty {
            out.append(LookItem(id: "left", level: .warn, text: L("Left behind by agents · %ld", leftovers.reduce(0) { $0 + $1.count }),
                                value: Format.bytes(leftovers.reduce(0) { $0 + $1.rss }), target: .agents))
        }
        if !orphans.isEmpty {
            out.append(LookItem(id: "orphans", level: .warn, text: L("Orphan processes · %ld", orphans.count),
                                value: Format.bytes(orphans.reduce(0) { $0 + $1.proc.rss }), target: .dev))
        }
        for g in portGroups where g.isDev && g.isExposed {
            out.append(LookItem(id: "port-\(g.pid)", level: .warn, text: L("Port %@ open to the network", ":\(g.ports[0].port)"),
                                value: g.name, target: .dev))
        }
        if !emulators.isEmpty {
            // iOS simulators have no process of their own to measure, so their size can be 0.
            let rss = emulators.reduce(0) { $0 + $1.rss }
            out.append(LookItem(id: "emu", level: .info, text: L("Emulators running · %ld", emulators.count),
                                value: rss > 0 ? Format.bytes(rss) : "", target: .dev))
        }
        if !health.sleepBlockers.isEmpty {
            out.append(LookItem(id: "sleep", level: .info, text: L("Preventing sleep: %@", health.sleepBlockers.prefix(2).joined(separator: ", ")),
                                value: "", target: .none))
        }
        if !appUpdates.isEmpty {
            let brew = brewUpdates.count
            out.append(LookItem(id: "updates", level: .info,
                                text: appUpdates.count == 1 ? L("1 app update") : L("%ld app updates", appUpdates.count),
                                value: brew > 0 ? L("%ld with brew", brew) : "", target: .updates))
        }
        if cleanTotal > 0 {
            out.append(LookItem(id: "clean", level: .ok, text: L("Space to clean"), value: Format.bytes(cleanTotal), target: .cleanup))
        }
        return out
    }
}

struct LooksList: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom
    var rowPadding: CGFloat = 5
    let open: (LookTarget) -> Void

    var body: some View {
        let items = store.looks
        VStack(spacing: 0) {
            if items.isEmpty {
                Label(L("All clear"), systemImage: "checkmark.circle").foregroundStyle(t.ok)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, rowPadding * zoom)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, l in
                if i > 0 { Divider().overlay(t.line) }
                Button { open(l.target) } label: {
                    HStack(spacing: 8 * zoom) {
                        Circle().fill(color(l.level)).frame(width: 6 * zoom, height: 6 * zoom)
                        Text(l.text).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 6 * zoom)
                        Text(l.value).font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1).monospacedDigit()
                        if l.target != .none {
                            Image(systemName: "chevron.right").font(.system(size: 8 * zoom, weight: .bold)).foregroundStyle(t.muted)
                        }
                    }
                    .padding(.vertical, rowPadding * zoom)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func color(_ level: LookItem.Level) -> Color {
        switch level {
        case .danger: t.danger
        case .warn: t.warn
        case .info: t.muted
        case .ok: t.ok
        }
    }
}

// MARK: Processes

/// Projects, or apps by memory, CPU or energy. Rows expand to each process; hover shows Quit.
struct ProcessList: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom
    let tab: ProcTab
    var limit = 10
    var bars = true
    var query = ""
    // `-expand <name>` launch argument pre-opens a row (used for screenshots).
    @State private var expanded: String? = UserDefaults.standard.string(forKey: "expand")

    var body: some View {
        switch tab {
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

    private func matches(_ name: String) -> Bool { query.isEmpty || name.localizedCaseInsensitiveContains(query) }

    private func energyLabel(_ e: Double) -> String { e > 40 ? L("high") : e > 10 ? L("medium") : L("low") }

    private var projectRows: some View {
        let groups = store.projects.filter { matches($0.name) }.prefix(limit)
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
                    if bars { Bar(fraction: g.rss / max(1, store.system.memTotal), color: barColor(g.rss / max(1, store.system.memTotal))) }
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

    private func appRows(_ rows: [AppRow], value: @escaping (AppRow) -> String,
                         fraction: @escaping (AppRow) -> Double, hint: String) -> some View {
        VStack(spacing: 0 * zoom) {
            ForEach(Array(rows.filter { matches($0.name) }.prefix(limit))) { a in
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
                    if bars { Bar(fraction: fraction(a), color: barColor(fraction(a))).help(hint) }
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
}

// MARK: Dev

/// Listening ports by process, running emulators, or orphan processes.
struct DevList: View {
    enum Kind { case ports, emulators, orphans }
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom
    let kind: Kind
    /// Dev ports shown before "Show all".
    var visiblePorts = 5

    var body: some View {
        switch kind {
        case .ports: portsList
        case .emulators: emulatorsList
        case .orphans: orphansList
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(t.muted).padding(.vertical, 6 * zoom).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func devRow<Trailing: View>(_ title: String, _ detail: String, first: Bool = false,
                                        @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0 * zoom) {
            if !first { Divider().overlay(t.line) }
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
        ForEach(Array(dev.prefix(showAllPorts ? 30 : visiblePorts).enumerated()), id: \.element.id) { i, g in portRow(g, first: i == 0) }
        if dev.count > visiblePorts {
            Divider().overlay(t.line)
            Button(showAllPorts ? L("Show less") : L("Show all (+%ld)", dev.count - visiblePorts)) { showAllPorts.toggle() }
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
    private func portRow(_ g: PortGroup, first: Bool = false) -> some View {
        let open = expandedPorts.contains(g.pid)
        return VStack(spacing: 0) {
            if !first { Divider().overlay(t.line) }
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
            devRow(e.name, "\(e.kind.rawValue)\(e.rss > 0 ? " · " + Format.bytes(e.rss) : "")", first: e.id == store.emulators.first?.id) {
                ConfirmPill(label: L("Shut down")) { store.shutdown(e) }
            }
        }
    }

    @ViewBuilder private var orphansList: some View {
        if store.orphans.isEmpty { empty(L("No orphan processes")) }
        ForEach(store.orphans.prefix(6)) { o in
            devRow(o.proc.name, "\(Format.bytes(o.proc.rss)) · \(o.reason)", first: o.id == store.orphans.first?.id) {
                ConfirmPill(label: L("Quit")) { store.terminate(pids: [o.proc.pid], force: false) }
            }
        }
        if store.orphans.count > 1 {
            devRow(L("All"), L("%ld processes", store.orphans.count)) {
                ConfirmPill(label: L("Quit all")) { store.terminate(pids: store.orphans.map(\.proc.pid), force: false) }
            }
        }
    }

}

// MARK: System detail

/// Per-core load and where memory goes, for people who want the Activity Monitor view.
struct SystemDetail: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom

    var body: some View {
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

}

// MARK: Health

/// Plain-language meaning of the thermal and disk states, shared by the popover footer's tooltips and the Health card.
extension ProcessInfo.ThermalState {
    var title: String {
        switch self {
        case .nominal: L("Normal")
        case .fair: L("Warm")
        case .serious: L("Hot")
        case .critical: L("Critical")
        @unknown default: "?"
        }
    }

    var meaning: String {
        switch self {
        case .nominal: L("Cool enough to run at full speed.")
        case .fair: L("Warm: the fans may speed up, but performance is not limited yet.")
        case .serious: L("Hot: macOS is slowing the processor down to cool off.")
        case .critical: L("Critical: macOS is slowing the Mac down hard. Close heavy apps and let it breathe.")
        @unknown default: ""
        }
    }
}

extension DiskHealth {
    var meaning: String {
        switch smartOK {
        case true?: L("The drive passed its SMART self-test: it reports no failure.")
        case false?: L("The drive failed its SMART self-test and may stop working. Back up now.")
        case nil: L("This drive does not report a SMART status.")
        }
    }
}

/// What "SSD ok" and "thermal ok" stand for, with the numbers behind them.
struct HealthCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom

    var body: some View {
        let s = store.system
        let h = store.health
        Card(padding: 0) {
            VStack(spacing: 0) {
                diskRow(h.disk, s)
                if let b = h.battery {
                    Divider().overlay(t.line)
                    batteryRow(b)
                }
                Divider().overlay(t.line)
                row("thermometer.medium", L("Temperature"),
                    status: s.thermal.title, color: s.thermal.rawValue >= 2 ? t.danger : s.thermal == .fair ? t.warn : t.ok,
                    detail: s.thermal == .nominal ? s.thermal.meaning
                        : s.thermal.meaning + " " + L("For %@.", Format.duration(Date().timeIntervalSince(store.thermalSince))),
                    note: L("macOS reports a level, not degrees: Normal, Warm, Hot or Critical."))
                Divider().overlay(t.line)
                row("clock.arrow.circlepath", L("Uptime"), status: Format.duration(s.uptime), color: t.muted,
                    detail: L("Running since %@.", Self.since(s.uptime)),
                    note: s.uptime > 14 * 86_400 ? L("A restart now and then clears leaked memory and stuck processes.") : nil)
            }
        }
    }

    private func diskRow(_ d: DiskHealth, _ s: SystemSnapshot) -> some View {
        var detail = d.meaning
        if s.diskTotal > 0 { detail += " " + L("%@ free of %@.", Format.bytes(s.diskFree), Format.bytes(s.diskTotal)) }
        var wear: [String] = []
        if let w = d.wearPercent { wear.append(L("%ld%% of its rated writes used", w)) }
        if let b = d.bytesWritten { wear.append(L("%@ written", Format.bytes(b))) }
        if let hrs = d.powerOnHours { wear.append(L("%ld hours on", hrs)) }
        let note = d.smartctl == nil
            ? L("Install smartmontools (brew install smartmontools) to see wear and data written.")
            : wear.isEmpty ? nil : wear.joined(separator: " · ")
        let failing = d.smartOK == false
        return row("internaldrive", L("Internal SSD"),
                   status: d.smartOK == nil ? "—" : failing ? L("Failing") : L("OK"),
                   color: failing ? t.danger : d.smartOK == nil ? t.muted : (d.wearPercent ?? 0) >= 80 ? t.warn : t.ok,
                   detail: detail, note: note)
    }

    private func batteryRow(_ b: BatteryInfo) -> some View {
        var parts: [String] = []
        if let hp = b.health {
            parts.append(b.maxMAh.flatMap { m in b.designMAh.map { L("Holds %ld%% of its original charge (%ld of %ld mAh).", hp, m, $0) } }
                         ?? L("Holds %ld%% of its original charge.", hp))
        }
        if let c = b.cycles { parts.append(L("%ld charge cycles.", c)) }
        let worn = (b.health ?? 100) < 80
        return row(b.onAC ? "battery.100.bolt" : "battery.75", L("Battery"),
                   status: b.health.map { "\($0)%" } ?? "\(b.percent)%",
                   color: worn ? t.warn : t.ok,
                   detail: parts.isEmpty ? L("%ld%% charged.", b.percent) : parts.joined(separator: " "),
                   note: worn ? L("Below 80%: Apple recommends a battery service.") : L("Apple recommends a battery service below 80%."))
    }

    private func row(_ icon: String, _ title: String, status: String, color: Color, detail: String, note: String?) -> some View {
        HStack(alignment: .top, spacing: 10 * zoom) {
            Image(systemName: icon).frame(width: 18 * zoom).foregroundStyle(t.muted).padding(.top, 1 * zoom)
            VStack(alignment: .leading, spacing: 2 * zoom) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(status).font(.system(size: 11 * zoom, weight: .semibold)).foregroundStyle(color)
                        .padding(.horizontal, 6 * zoom).padding(.vertical, 1 * zoom)
                        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4 * zoom))
                }
                Text(detail).font(.system(size: 11 * zoom)).foregroundStyle(t.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).font(.system(size: 10 * zoom)).foregroundStyle(t.muted.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 12 * zoom).padding(.vertical, 9 * zoom)
    }

    private static func since(_ uptime: TimeInterval) -> String {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate("EEEMMMdHHmm")
        return f.string(from: Date().addingTimeInterval(-uptime))
    }
}
