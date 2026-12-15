import SwiftUI
import AppKit
import ServiceManagement

/// Pages of the main window, grouped in the sidebar as Monitor, Maintain and DevMon.
enum MainPage: String, CaseIterable, Identifiable {
    case overview, processes, agents, dev, cleanup, apps, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: L("Overview")
        case .processes: L("Processes")
        case .agents: L("Agents & AI")
        case .dev: "Dev"
        case .cleanup: L("Cleanup")
        case .apps: L("Apps")
        case .settings: L("Settings")
        }
    }

    var icon: String {
        switch self {
        case .overview: "gauge.with.dots.needle.33percent"
        case .processes: "list.bullet"
        case .agents: "sparkles"
        case .dev: "powerplug"
        case .cleanup: "paintbrush"
        case .apps: "square.grid.2x2"
        case .settings: "slider.horizontal.3"
        }
    }
}

/// The main window: everything the popover shows, with room for long lists, plus cleanup, apps and settings.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    static let shared = MainWindow()
    private var window: NSWindow?
    private weak var store: Store?

    func show(store: Store, page: MainPage? = nil) {
        self.store = store
        if let page { UserDefaults.standard.set(page.rawValue, forKey: "windowPage") }
        if window == nil {
            let host = NSHostingController(rootView: MainView().environmentObject(store))
            let w = NSWindow(contentViewController: host)
            w.title = "DevMon"
            w.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            let zoom = TextSize(rawValue: UserDefaults.standard.string(forKey: "textSize") ?? "")?.factor ?? 1
            w.setContentSize(NSSize(width: 860 * zoom, height: 620 * zoom))
            w.minSize = NSSize(width: 720, height: 480)
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("DevMonMain")
            w.delegate = self
            if !w.setFrameUsingName("DevMonMain") { w.center() }
            window = w
        }
        let dark = ["grafite", "meiaNoite", "oled", "musgo"].contains(UserDefaults.standard.string(forKey: "theme") ?? "grafite")
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        store.windowOpen = true
        if store.cleanItems.isEmpty { store.scanCleanup() }
        store.tickFast(forceProcs: true)
    }

    func windowWillClose(_ notification: Notification) {
        store?.windowOpen = false
    }
}

struct MainView: View {
    @EnvironmentObject var store: Store
    @AppStorage("theme") private var themeID: ThemeID = .grafite
    @AppStorage("language") private var language = AppLanguage.system.rawValue
    @AppStorage("textSize") private var textSize: TextSize = .standard
    @AppStorage("windowPage") private var page: MainPage = .overview
    @AppStorage("procTab") private var procTab: ProcTab = .projects
    @AppStorage("appsTab") private var appsTab: AppsTab = .all
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    private var zoom: CGFloat { textSize.factor }
    private var t: Theme { Theme.resolve(themeID, systemDark: scheme == .dark) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(t.line).frame(width: 1)
            content
        }
        .frame(minWidth: 720 * zoom, minHeight: 480 * zoom)
        .background(t.bg)
        .foregroundStyle(t.text)
        .font(.system(size: 12.5 * zoom))
        .environment(\.theme, t)
        .environment(\.zoom, zoom)
        .ignoresSafeArea()
        .id(language)
        .onChange(of: procTab) { _, tab in if tab == .energy { store.loadEnergy() } }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2 * zoom) {
            Color.clear.frame(height: 30 * zoom)   // traffic lights
            group(L("Monitor"))
            nav(.overview, nil)
            nav(.processes, store.procs.isEmpty ? nil : "\(store.procs.count)")
            nav(.agents, store.aiSpend.map { AISpend.dollars($0.today) } ?? (store.agentSessions.isEmpty ? nil : "\(store.agentSessions.count)"))
            nav(.dev, devPorts > 0 ? "\(devPorts)" : nil)
            group(L("Maintain"))
            nav(.cleanup, store.cleanTotal > 0 ? Format.shortBytes(store.cleanTotal) : nil)
            // With updates waiting, the badge counts those, in green, instead of the installed apps.
            nav(.apps, store.appUpdates.isEmpty ? (store.installedApps.isEmpty ? nil : "\(store.installedApps.count)")
                                                : "\(store.appUpdates.count)", highlight: !store.appUpdates.isEmpty)
            group("DevMon")
            nav(.settings, nil)
            Spacer(minLength: 12 * zoom)
            live
            Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .font(.system(size: 10.5 * zoom)).foregroundStyle(t.muted).padding(.horizontal, 6 * zoom).padding(.top, 6 * zoom)
        }
        .padding(.horizontal, 8 * zoom).padding(.bottom, 12 * zoom)
        .frame(width: 196 * zoom)
        .background(t.isDark ? Color.black.opacity(0.25) : Color.black.opacity(0.03))
    }

    private var devPorts: Int { store.portGroups.filter(\.isDev).reduce(0) { $0 + $1.ports.count } }

    private func group(_ title: String) -> some View {
        let size: CGFloat = 10 * zoom
        let label = Text(title.uppercased()).font(.system(size: size, weight: .semibold)).kerning(0.5 * zoom)
        return label.foregroundStyle(t.muted.opacity(0.8))
            .padding(.horizontal, 9 * zoom).padding(.top, 10 * zoom).padding(.bottom, 2 * zoom)
    }

    private func nav(_ p: MainPage, _ badge: String?, highlight: Bool = false) -> some View {
        Button { page = p } label: {
            HStack(spacing: 9 * zoom) {
                Image(systemName: p.icon).frame(width: 16 * zoom)
                    .foregroundStyle(page == p ? t.accent : t.muted)
                Text(p.title).foregroundStyle(page == p ? t.text : t.text.opacity(0.85))
                Spacer(minLength: 4 * zoom)
                if let badge {
                    Text(badge).font(.system(size: 10.5 * zoom, weight: highlight ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(highlight ? t.ok : t.muted)
                        .padding(.horizontal, highlight ? 6 * zoom : 0).padding(.vertical, highlight ? 1 * zoom : 0)
                        .background(highlight ? t.ok.opacity(0.16) : .clear, in: Capsule())
                }
            }
            .padding(.horizontal, 9 * zoom).padding(.vertical, 6 * zoom)
            .background(page == p ? t.line : .clear, in: RoundedRectangle(cornerRadius: 7 * zoom))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// CPU and memory stay in sight on every page.
    private var live: some View {
        VStack(spacing: 5 * zoom) {
            liveRow("CPU", store.cpuHistory, store.system.cpuUsage, t.accent)
            liveRow("MEM", store.memHistory, store.system.memFraction, t.warn)
        }
        .padding(.horizontal, 9 * zoom).padding(.vertical, 8 * zoom)
        .background(t.card, in: RoundedRectangle(cornerRadius: 9 * zoom))
    }

    private func liveRow(_ label: String, _ values: [Double], _ now: Double, _ color: Color) -> some View {
        HStack(spacing: 6 * zoom) {
            Text(label).font(.system(size: 10 * zoom)).foregroundStyle(t.muted).frame(width: 28 * zoom, alignment: .leading)
            Sparkline(values: values).stroke(color, style: StrokeStyle(lineWidth: 1.3 * zoom, lineCap: .round, lineJoin: .round))
                .frame(height: 12 * zoom)
            Text("\(Int((now * 100).rounded()))%").font(.system(size: 10.5 * zoom, weight: .semibold)).monospacedDigit()
                .frame(width: 32 * zoom, alignment: .trailing)
        }
    }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch page {
        case .cleanup: CleanupView(page: .cleanup)
        case .apps: CleanupView(page: .apps)
        default:
            VStack(spacing: 0) {
                pageHeader
                ScrollView {
                    VStack(alignment: .leading, spacing: 10 * zoom) { pageBody }
                        .padding(.horizontal, 18 * zoom).padding(.vertical, 14 * zoom)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var pageHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(page.title).font(.system(size: 14 * zoom, weight: .semibold))
                Spacer()
                Text(subtitle).font(.system(size: 11.5 * zoom)).foregroundStyle(t.muted).lineLimit(1)
            }
            .padding(.horizontal, 18 * zoom).padding(.top, 14 * zoom).padding(.bottom, 10 * zoom)
            Rectangle().fill(t.line).frame(height: 1)
        }
    }

    private var subtitle: String {
        let s = store.system
        switch page {
        case .overview: return L("%@ · up %@", s.model, Format.duration(s.uptime))
        case .processes: return L("%ld processes · %@ used", store.procs.count, Format.bytes(s.memUsed))
        case .agents:
            guard let r = store.aiSpend else { return L("%ld sessions", store.agentSessions.count) }
            return "\(AISpend.dollars(r.today)) \(L("today")) · \(AISpend.dollars(r.month)) \(L("this month"))"
        case .dev: return L("%ld ports · %ld emulators", devPorts, store.emulators.count)
        default: return ""
        }
    }

    @ViewBuilder private var pageBody: some View {
        switch page {
        case .overview:
            MetricTiles { target in
                switch target {
                case .cpu: procTab = .cpu; page = .processes
                case .memory: procTab = .memory; page = .processes
                case .disk: page = .cleanup
                case .ai: page = .agents
                }
            }
            heading(L("Worth a look"))
            Card(padding: 10) {
                LooksList(rowPadding: 6) { target in
                    switch target {
                    case .agents: page = .agents
                    case .dev: page = .dev
                    case .cleanup: page = .cleanup
                    case .updates: appsTab = .updates; page = .apps
                    case .none: break
                    }
                }
            }
            heading(L("Most memory"))
            Card(padding: 10) { ProcessList(tab: .memory, limit: 5) }
            SystemDetail()
            heading(L("Health"))
            HealthCard()
        case .processes:
            HStack(spacing: 8 * zoom) {
                HStack(spacing: 6 * zoom) {
                    Image(systemName: "magnifyingglass").foregroundStyle(t.muted)
                    TextField(L("Search processes and projects"), text: $query).textFieldStyle(.plain)
                }
                .padding(.horizontal, 10 * zoom).padding(.vertical, 6 * zoom)
                .background(t.card, in: RoundedRectangle(cornerRadius: 8 * zoom))
                Segmented(options: [(.projects, L("Projects")), (.memory, L("Memory")), (.cpu, "CPU"), (.energy, L("Energy"))],
                          selection: $procTab)
            }
            Card(padding: 10) { ProcessList(tab: procTab, limit: 60, query: query) }
        case .agents:
            AISpendCard()
            if !store.agentSessions.isEmpty || !store.leftovers.isEmpty { AgentsCard() }
            else { Card(padding: 10) { Text(L("No agent sessions running")).foregroundStyle(t.muted) } }
        case .dev:
            heading(L("Ports"))
            Card(padding: 10) { DevList(kind: .ports, visiblePorts: 30) }
            heading(L("Emulators"))
            Card(padding: 10) { DevList(kind: .emulators) }
            if !store.orphans.isEmpty {
                heading(L("Orphans"))
                Card(padding: 10) { DevList(kind: .orphans) }
            }
        case .settings:
            SettingsPage()
        case .cleanup, .apps:
            EmptyView()
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 12 * zoom, weight: .medium)).foregroundStyle(t.muted).padding(.top, 4 * zoom)
    }
}

// MARK: Settings

/// The gear menu's settings as grouped rows.
struct SettingsPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.theme) private var t
    @Environment(\.zoom) private var zoom
    @AppStorage("theme") private var themeID: ThemeID = .grafite
    @AppStorage("language") private var language = AppLanguage.system.rawValue
    @AppStorage("textSize") private var textSize: TextSize = .standard
    @AppStorage("cpuAlerts") private var cpuAlerts = true
    @AppStorage("cpuAlertLine") private var cpuAlertLine = 85
    @AppStorage("aiSpend") private var aiSpendOn = true
    @AppStorage("appUpdates") private var appUpdatesOn = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * zoom) {
            group {
                row("globe", L("Language")) {
                    Picker("", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .onChange(of: language) { _, _ in store.languageChanged() }
                }
                row("paintpalette", L("Theme")) {
                    Picker("", selection: $themeID) { ForEach(ThemeID.allCases) { Text($0.label).tag($0) } }
                }
                row("textformat.size", L("Text size")) {
                    Picker("", selection: $textSize) { ForEach(TextSize.allCases) { Text($0.label).tag($0) } }
                }
            }
            heading(L("Alerts"))
            group {
                row("bell", L("CPU alerts"), L("When the whole Mac stays busy, or one process looks stuck")) {
                    Toggle("", isOn: Binding(get: { cpuAlerts }, set: { on in
                        cpuAlerts = on
                        if on { store.cpuAlerts?.requestPermission() }
                    }))
                    .toggleStyle(.switch).tint(t.ok)
                }
                row("gauge.with.dots.needle.67percent", L("Alert when CPU stays above")) {
                    Picker("", selection: $cpuAlertLine) {
                        ForEach(CPUAlerts.lines, id: \.self) { Text(verbatim: "\($0)%").tag($0) }
                    }
                    .disabled(!cpuAlerts)
                }
            }
            heading(L("General"))
            group {
                if store.aiSpendScript != nil {
                    row("sparkles", L("AI spend"), L("Reads the AI Usage app every 5 minutes")) {
                        Toggle("", isOn: $aiSpendOn).toggleStyle(.switch).tint(t.ok)
                            .onChange(of: aiSpendOn) { _, _ in store.refreshAISpend() }
                    }
                }
                row("arrow.down.circle", L("Check for app updates"),
                    L("Downloads Homebrew's public app list (about 2 MB) once a day. Nothing about your Mac is sent.")) {
                    Toggle("", isOn: $appUpdatesOn).toggleStyle(.switch).tint(t.ok)
                        .onChange(of: appUpdatesOn) { _, on in
                            if on { store.cpuAlerts?.requestPermission() }
                            store.checkUpdates(force: on)
                        }
                }
                row("keyboard", L("Search processes")) {
                    Text("⌥ M").font(.system(size: 11 * zoom))
                        .padding(.horizontal, 6 * zoom).padding(.vertical, 1 * zoom)
                        .overlay(RoundedRectangle(cornerRadius: 5 * zoom).stroke(t.muted.opacity(0.5)))
                }
                row("power", L("Open at login")) {
                    // SMAppService.status is an XPC call; read it once, not on every render.
                    Toggle("", isOn: Binding(get: { launchAtLogin }, set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                    .toggleStyle(.switch).tint(t.ok)
                }
                row("doc.on.doc", L("Copy diagnostics"), L("System, processes and ports as text, for a bug report")) {
                    Button(copied ? L("Copied") : L("Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.diagnosticsText(), forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    }
                }
                row("xmark.circle", L("Quit DevMon")) {
                    Button(L("Quit")) { NSApp.terminate(nil) }
                }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 12 * zoom, weight: .medium)).foregroundStyle(t.muted).padding(.top, 4 * zoom)
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            _VariadicView.Tree(DividedRows(line: t.line)) { content() }
        }
        .background(t.card, in: RoundedRectangle(cornerRadius: 10 * zoom))
        .overlay(RoundedRectangle(cornerRadius: 10 * zoom).stroke(t.line))
    }

    private func row<Control: View>(_ icon: String, _ title: String, _ subtitle: String? = nil,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 11 * zoom) {
            Image(systemName: icon).foregroundStyle(t.muted).frame(width: 18 * zoom)
            VStack(alignment: .leading, spacing: 1 * zoom) {
                Text(title)
                if let subtitle { Text(subtitle).font(.system(size: 11 * zoom)).foregroundStyle(t.muted) }
            }
            Spacer(minLength: 8 * zoom)
            control().fixedSize()
        }
        .padding(.horizontal, 12 * zoom).padding(.vertical, 9 * zoom)
    }
}

/// Puts a hairline between rows of a settings group.
private struct DividedRows: _VariadicView_MultiViewRoot {
    let line: Color
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last { Rectangle().fill(line).frame(height: 1) }
        }
    }
}
