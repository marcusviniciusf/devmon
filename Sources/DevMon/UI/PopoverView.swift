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
        .onReceive(NotificationCenter.default.publisher(for: .devmonFocusSearch)) { _ in startSearch() }
        .onChange(of: procTab) { _, tab in if tab == .energy { store.loadEnergy() } }
        .onChange(of: aiSpendOn) { _, _ in store.refreshAISpend() }
        .id(language)   // rebuild every string when the language changes
        .onChange(of: language) { _, _ in store.languageChanged() }
    }

    /// The Agents tab says so when no coding agent is running.
    private var showAgents: Bool { !store.agentSessions.isEmpty || !store.leftovers.isEmpty }

    /// Fixed, so the popover keeps one size across tabs; shorter only on small screens. Each tab scrolls inside it.
    private var bodyHeight: CGFloat {
        let screen = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        return min(272 * zoom, max(180, screen - 300 * zoom))
    }

    // MARK: Tiles

    private var tiles: some View {
        MetricTiles { target in
            switch target {
            case .cpu: tab = .processes; procTab = .cpu
            case .memory: tab = .processes; procTab = .memory
            case .disk: openCleanup()
            case .ai: tab = .agents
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
            sectionTitle(L("Heaviest now"))
            ProcessList(tab: .memory, limit: 3, bars: false)
            sectionTitle(L("Worth a look")).padding(.top, 6 * zoom)
            LooksList { open($0) }
        case .processes:
            HStack(spacing: 6 * zoom) {
                Segmented(options: [(.projects, L("Projects")), (.memory, L("Memory")), (.cpu, "CPU"), (.energy, L("Energy"))],
                          selection: $procTab)
                Spacer()
                Button { startSearch() } label: { Label(L("Search"), systemImage: "magnifyingglass") }
                    .buttonStyle(.plain).foregroundStyle(t.accent).font(.system(size: 11 * zoom))
            }
            .padding(.bottom, 2 * zoom)
            ProcessList(tab: procTab, limit: 8)
        case .agents:
            AISpendCard()
            if showAgents { AgentsCard() }
            else if store.aiSpend == nil { empty(L("No agent sessions running")) }
        case .dev:
            sectionTitle(L("Ports") + " · \(store.portGroups.filter(\.isDev).reduce(0) { $0 + $1.ports.count })")
            DevList(kind: .ports)
            if !store.emulators.isEmpty {
                sectionTitle(L("Emulators") + " · \(store.emulators.count)").padding(.top, 6 * zoom)
                DevList(kind: .emulators)
            }
            if !store.orphans.isEmpty {
                sectionTitle(L("Orphans") + " · \(store.orphans.count)").padding(.top, 6 * zoom)
                DevList(kind: .orphans)
            }
            cleanupLine.padding(.top, 8 * zoom)
        }
    }

    private func open(_ target: LookTarget) {
        switch target {
        case .agents: tab = .agents
        case .dev: tab = .dev
        case .cleanup: openCleanup()
        case .updates:
            UserDefaults.standard.set(AppsTab.updates.rawValue, forKey: "appsTab")
            MainWindow.shared.show(store: store, page: .apps)
        case .none: break
        }
    }

    private func startSearch() {
        searching = true
        search = ""
        DispatchQueue.main.async { searchFocused = true }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 10 * zoom, weight: .medium)).kerning(0.6 * zoom)
            .foregroundStyle(t.muted).padding(.top, 2 * zoom)
    }

    /// The popover only points at the cleanup; the checklist lives in the window.
    private var cleanupLine: some View {
        Button { openCleanup() } label: {
            HStack(spacing: 6 * zoom) {
                Circle().fill(t.ok).frame(width: 6 * zoom, height: 6 * zoom)
                Text(store.cleanItems.isEmpty
                     ? (store.cleanScanning ? L("Measuring folders…") : L("Nothing to clean"))
                     : L("%@ to clean · %ld items", Format.shortBytes(store.cleanTotal), store.cleanItems.count))
                Spacer()
                Text(L("Open cleanup") + " ›").foregroundStyle(t.ok)
            }
            .font(.system(size: 11 * zoom))
            .padding(.horizontal, 10 * zoom).padding(.vertical, 7 * zoom)
            .background(t.ok.opacity(0.12), in: RoundedRectangle(cornerRadius: 8 * zoom))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * zoom) {
            Text("MacBook").font(.system(size: 14 * zoom, weight: .semibold))
            Text(L("%@ · up %@", store.system.model, Format.duration(store.system.uptime)))
                .font(.system(size: 11 * zoom)).foregroundStyle(t.muted).lineLimit(1)
                .help("↓\(Format.rate(store.system.netIn))  ↑\(Format.rate(store.system.netOut))")
            Spacer(minLength: 6 * zoom)
            HStack(spacing: 10 * zoom) {
                Button { searching ? (searching = false) : startSearch() } label: {
                    Image(systemName: searching ? "xmark" : "magnifyingglass")
                }
                .buttonStyle(.plain).help(L("Search processes (⌥M)"))
                Button { MainWindow.shared.show(store: store) } label: { Image(systemName: "macwindow") }
                    .buttonStyle(.plain).help(L("Open DevMon window"))
                settingsMenu
            }
            .font(.system(size: 12 * zoom)).foregroundStyle(t.muted)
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
            Button(L("Open DevMon window")) { MainWindow.shared.show(store: store) }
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

    /// One problem at a time, with the fix on the right. The detail line names the process.
    @ViewBuilder private var insightView: some View {
        if let msg = store.resolvedMessage {
            Label(msg, systemImage: "checkmark.circle").labelStyle(MutedIcon(color: t.ok))
                .padding(.horizontal, 10 * zoom).padding(.vertical, 8 * zoom).frame(maxWidth: .infinity, alignment: .leading)
                .background(t.ok.opacity(0.14), in: RoundedRectangle(cornerRadius: 10 * zoom))
        } else if let i = store.insight {
            let color = i.level == .danger ? t.danger : t.warn
            HStack(spacing: 8 * zoom) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color).font(.system(size: 12 * zoom))
                VStack(alignment: .leading, spacing: 1 * zoom) {
                    Text(i.title).font(.system(size: 12 * zoom, weight: .semibold))
                    Text(i.detail).foregroundStyle(t.muted).font(.system(size: 11 * zoom)).lineLimit(2).truncationMode(.middle)
                }
                Spacer(minLength: 4 * zoom)
                if !i.actionLabel.isEmpty {
                    Pill(label: i.actionLabel, destructive: i.level == .danger) {
                        if i.action == .openCleanup { openCleanup() } else { store.runInsightAction() }
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 10 * zoom).padding(.vertical, 8 * zoom)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10 * zoom))
        }
    }

    private func openCleanup() { MainWindow.shared.show(store: store, page: .cleanup) }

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
                if let ok = h.disk.smartOK {
                    (Text("SSD ") + Text(ok ? L("ok") : L("failing")).foregroundStyle(ok ? t.muted : t.danger))
                        .help(h.disk.meaning)
                }
                Text(thermalText).foregroundStyle(store.system.thermal.rawValue >= 2 ? t.warn : t.muted)
                    .help(store.system.thermal.meaning)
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
