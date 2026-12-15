import AppKit
import SwiftUI

struct AppRow: Identifiable, Hashable {
    let name: String
    let pids: [pid_t]
    let rss: Double
    let cpu: Double
    var energy: Double? = nil
    var id: String { name }
}

struct Insight: Equatable {
    enum Level { case danger, warning, ok }
    enum Action: Equatable { case terminate(name: String, pids: [pid_t]), shutdown(Emulator), openCleanup, none }
    let level: Level
    let title: String
    let detail: String
    let actionLabel: String
    let action: Action
}

/// Single source of truth. Fast tick (2s open / 5s closed) for system + processes,
/// slow tick (10s open / 60s closed) for shell-based dev data, very slow (5 min) for Bluetooth and SSD,
/// and a cleanup scan at launch, every 2h, and when the cleanup window opens.
@MainActor
final class Store: ObservableObject {
    @Published var system = SystemSnapshot()
    /// When the thermal state last changed; DevMon's launch until it first does.
    private(set) var thermalSince = Date()
    @Published var apps: [AppRow] = []
    @Published var projects: [ProjectGroup] = []
    @Published var ports: [PortInfo] = []
    @Published var portGroups: [PortGroup] = []
    @Published var emulators: [Emulator] = []
    @Published var orphans: [Orphan] = []
    @Published var agents: [AgentSession] = []
    @Published var leftovers: [AgentLeftover] = []
    /// Sessions you started; helpers (no saved history) fold into one line.
    var agentSessions: [AgentSession] { agents.filter { !$0.ephemeral } }
    var agentHelpers: [AgentSession] { agents.filter(\.ephemeral) }
    @Published var cleanItems: [CleanItem] = []
    @Published var cleanSelection: Set<String> = []
    @Published var cleanScanning = false
    @Published var cleanRunning = false
    @Published var cleanResult: String?
    @Published var cleanFailed = false
    @Published var trashSize: Double?
    @Published var installedApps: [InstalledApp] = []
    @Published var appsScanning = false
    @Published var uninstalling: String?   // path of the app being removed
    // App updates (opt-in; logic in StoreUpdates.swift)
    @Published var appUpdates: [AppUpdate] = []
    @Published var updatesChecking = false
    @Published var updatesError: String?
    @Published var updatesCheckedAt = UserDefaults.standard.object(forKey: "appUpdatesCheckedAt") as? Date
    /// App path -> where its `brew upgrade` stands. No entry: nothing running for it.
    @Published var updateJobs: [String: UpdateJob] = [:]
    var caskIndex: [String: CaskInfo]?
    var updateQueue: [AppUpdate] = []
    var updateRunning = false
    var updateCancelled: Set<String> = []
    let updateProcess = ProcessBox()
    var updateBatch: (done: [(name: String, version: String)], failed: [String]) = ([], [])
    @Published var health = HealthSnapshot()
    @Published var insight: Insight?
    @Published var resolvedMessage: String?
    @Published var caffeinated = false
    @Published var popoverOpen = false { didSet { reschedule(); if popoverOpen { refreshAISpend(maxAge: 120) } } }
    /// The main window samples as fast as the popover while it is on screen.
    @Published var windowOpen = false { didSet { reschedule(); if windowOpen { refreshAISpend(maxAge: 120) } } }
    private var watching: Bool { popoverOpen || windowOpen }
    /// The whole Mac has stayed over the CPU alert line for the full window; the menu bar turns the number orange.
    @Published var cpuHot = false
    private(set) var cpuAlerts: CPUAlerts?
    /// AI tools' spend from the `ai-usage` script; nil when the script is missing, failed, or the card is off.
    @Published var aiSpend: AISpendReport?
    /// The last two minutes or so of CPU and memory use (0...1), oldest first, for the popover's sparklines.
    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    let aiSpendScript = AISpend.locate()
    private var aiSpendFetchedAt: Date?
    private var aiSpendRunning = false

    private let systemSampler = SystemSampler()
    private let processSampler = ProcessSampler()
    private let agentCache = AgentCache()
    private let queue = DispatchQueue(label: "devmon.sampler", qos: .utility)
    private var fastTimer: Timer?
    private var slowTimer: Timer?
    private var verySlowTimer: Timer?
    var procs: [ProcInfo] = []
    var portScripts: [pid_t: ScriptInfo] = [:]
    private var caffeinateProcess: Process?
    /// Shell-based readers wait on child processes; keep them off the fast queue so the rings never stall.
    private let slowQueue = DispatchQueue(label: "devmon.slow", qos: .utility)
    private var slowTicks = 0
    private var fastTicks = 0
    private var verySlowTicks = 0

    init() {
        if Self.isDemo { loadDemo(); return }   // no sampling, no timers
        cpuAlerts = CPUAlerts()
        cpuAlerts?.onQuit = { [weak self] pids in self?.terminate(pids: pids, force: false) }
        cpuAlerts?.onOpen = { NotificationCenter.default.post(name: .devmonShowPopover, object: nil) }
        cpuAlerts?.onOpenPage = { [weak self] page in
            guard let self else { return }
            if page == .apps { UserDefaults.standard.set(AppsTab.updates.rawValue, forKey: "appsTab") }
            MainWindow.shared.show(store: self, page: page)
        }
        tickFast()
        tickSlow()
        tickVerySlow()
        reschedule()
        // lsof is the expensive part: every 10s while open, every 60s while closed.
        slowTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.slowTicks += 1
                if self.watching || self.slowTicks % 6 == 0 { self.tickSlow() }
            }
        }
        verySlowTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickVerySlow() }
        }
    }

    private func reschedule() {
        guard !Self.isDemo else { return }
        fastTimer?.invalidate()
        let interval: TimeInterval = watching ? 2 : 5
        fastTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickFast() }
        }
        if watching { tickSlow() }
    }

    // MARK: Ticks

    /// System metrics every tick (2s open, 5s closed); the process table every 4s open, 15s closed.
    func tickFast(forceProcs: Bool = false) {
        guard !Self.isDemo else { return }
        fastTicks += 1
        let wantProcs = forceProcs || procs.isEmpty || fastTicks % (watching ? 2 : 3) == 0
        guard wantProcs else {
            queue.async { [systemSampler] in
                let sys = systemSampler.sample()
                DispatchQueue.main.async { self.setSystem(sys) }
            }
            return
        }
        let ports = self.ports
        queue.async { [systemSampler, processSampler, agentCache] in
            let sys = systemSampler.sample()
            let procs = processSampler.sample()
            let groups = processSampler.groupByProject(procs, ports: ports)
            let apps = Self.aggregate(procs)
            let agents = agentCache.sample(procs: procs, ports: ports, projects: processSampler)
            DispatchQueue.main.async {
                let energy = Dictionary(uniqueKeysWithValues: self.apps.compactMap { a in a.energy.map { (a.name, $0) } })
                self.setSystem(sys)
                self.procs = procs
                self.apps = apps.map { var a = $0; a.energy = energy[a.name]; return a }
                self.projects = groups
                self.agents = agents.sessions
                self.leftovers = agents.leftovers
                self.orphans = self.orphansOutsideAgents(self.orphans)
                self.rebuildPortGroups()
                self.recomputeInsight()
                self.checkCPU()
            }
        }
    }

    func tickSlow() {
        guard !Self.isDemo else { return }
        let procs = self.procs
        slowQueue.async {
            let ports = DevSampler.ports()
            let scripts = DevSampler.scripts(for: ports, cwds: Dictionary(procs.map { ($0.pid, $0.cwd) }, uniquingKeysWith: { a, _ in a }))
            let emus = DevSampler.emulators(procs: procs)
            let orphans = DevSampler.orphans(procs: procs, ports: ports)
            let blockers = HealthSampler.sleepBlockers()
            let battery = HealthSampler.battery()
            DispatchQueue.main.async {
                self.ports = ports
                self.portScripts = scripts
                self.rebuildPortGroups()
                self.emulators = emus
                self.orphans = self.orphansOutsideAgents(orphans)
                self.health.sleepBlockers = blockers.filter { $0 != "caffeinate" || !self.caffeinated }
                self.health.battery = battery
                self.recomputeInsight()
            }
        }
    }

    /// A process an agent left in its worktree shows under Agents, not twice.
    private func orphansOutsideAgents(_ list: [Orphan]) -> [Orphan] {
        let left = Set(leftovers.flatMap(\.pids))
        return list.filter { !left.contains($0.proc.pid) }
    }

    /// In-memory only: the same `lsof` output, regrouped whenever ports or projects change.
    func rebuildPortGroups() {
        portGroups = DevSampler.groups(ports: ports, scripts: portScripts, projects: projects)
    }

    func tickVerySlow() {
        guard !Self.isDemo else { return }
        // du over node_modules is heavy (~15s, several cores): launch, every 2h, and when the window opens.
        if verySlowTicks % 24 == 0 { scanCleanup() }
        verySlowTicks += 1
        refreshAISpend()
        checkUpdates()
        DispatchQueue.global(qos: .background).async {
            let bt = HealthSampler.bluetooth()
            let disk = HealthSampler.disk()
            DispatchQueue.main.async {
                self.health.bluetooth = bt
                self.health.disk = disk
            }
        }
    }

    static let historyLength = 40

    private func setSystem(_ sys: SystemSnapshot) {
        if sys.thermal != system.thermal { thermalSince = Date() }
        system = sys
        cpuHistory = Array((cpuHistory + [sys.cpuUsage]).suffix(Self.historyLength))
        memHistory = Array((memHistory + [sys.memFraction]).suffix(Self.historyLength))
    }

    // MARK: AI spend

    static var aiSpendEnabled: Bool { UserDefaults.standard.object(forKey: "aiSpend") as? Bool ?? true }

    /// Runs the script every 5 minutes and when the popover opens on stale data. One run at a time:
    /// a slow dashboard call must not stack runs.
    func refreshAISpend(maxAge: TimeInterval = 0) {
        guard !Self.isDemo, let script = aiSpendScript else { return }
        guard Self.aiSpendEnabled else { aiSpend = nil; return }
        if let at = aiSpendFetchedAt, Date().timeIntervalSince(at) < maxAge { return }
        guard !aiSpendRunning else { return }
        aiSpendRunning = true
        DispatchQueue.global(qos: .utility).async {
            let report = AISpend.collect(script: script)
            DispatchQueue.main.async {
                self.aiSpendRunning = false
                self.aiSpendFetchedAt = Date()
                // Keep the last good report when one run fails (a dashboard timeout, a locked database).
                if let report, Self.aiSpendEnabled { self.aiSpend = report }
            }
        }
    }

    // MARK: Cleanup

    var cleanTotal: Double { cleanItems.reduce(0) { $0 + $1.size } }
    var cleanSelectedTotal: Double { cleanItems.filter { cleanSelection.contains($0.id) }.reduce(0) { $0 + $1.size } }

    private var ignoredPaths: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "cleanupIgnored") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "cleanupIgnored") }
    }

    func scanCleanup() {
        guard !Self.isDemo else { return }
        guard !cleanScanning else { return }
        // The scan needs running processes to protect repos in use; wait for the first process sample.
        if procs.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.scanCleanup() }
            return
        }
        cleanScanning = true
        var ctx = Cleaner.Context()
        ctx.busyDirs = procs.map(\.cwd).filter { !$0.isEmpty && $0 != "/" }
        ctx.runningAVDs = Set(emulators.filter { $0.kind == .android }.map(\.name))
        ctx.processNames = Array(Set(apps.map { $0.name.lowercased() }))
        let ignored = ignoredPaths
        DispatchQueue.global(qos: .utility).async {
            let items = Cleaner.scan(ctx).filter { !ignored.contains($0.path) }
            let trash = Cleaner.trashSize()
            DispatchQueue.main.async {
                // Keep the user's picks across rescans; new items get their default.
                let known = Set(self.cleanItems.map(\.id))
                let picked = self.cleanSelection
                self.cleanItems = items
                self.cleanSelection = Set(items.filter { known.contains($0.id) ? picked.contains($0.id) : ($0.preselect && $0.inUse == nil) }.map(\.id))
                self.trashSize = trash
                self.cleanScanning = false
                self.recomputeInsight()
            }
        }
    }

    func ignore(_ item: CleanItem) {
        ignoredPaths.insert(item.path)
        cleanItems.removeAll { $0.path == item.path }
        cleanSelection.remove(item.id)
    }

    func resetIgnored() { ignoredPaths = []; scanCleanup() }

    func runCleanup(_ only: [CleanItem]? = nil) {
        let items = only ?? cleanItems.filter { cleanSelection.contains($0.id) }
        guard !items.isEmpty, !cleanRunning, !Self.isDemo else { return }   // demo paths are fake
        cleanRunning = true
        cleanResult = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var moved = 0.0, pruned = 0.0
            var errors: [String] = []
            for item in items {
                if let err = Cleaner.clean(item) { errors.append("\(item.title): \(err)"); continue }
                if case .command = item.method { pruned += item.size } else { moved += item.size }
            }
            DispatchQueue.main.async {
                var parts: [String] = []
                if moved > 0 { parts.append(L("%@ moved to the Trash. The space comes back when you empty the Trash.", Format.bytes(moved))) }
                if pruned > 0 { parts.append(L("Tool cleanup ran on %@ of caches.", Format.bytes(pruned))) }
                if !errors.isEmpty { parts.append(L("Failed: %@", errors.prefix(3).joined(separator: "; "))) }
                self.cleanFailed = !errors.isEmpty
                self.cleanResult = parts.joined(separator: " ")
                self.cleanRunning = false
                self.scanCleanup()
            }
        }
    }

    // MARK: Uninstall

    func scanApps() {
        guard !Self.isDemo, !appsScanning else { return }
        appsScanning = true
        DispatchQueue.global(qos: .utility).async {
            let apps = Uninstaller.scan()
            DispatchQueue.main.async {
                self.installedApps = apps
                self.appsScanning = false
            }
        }
    }

    func uninstall(_ app: InstalledApp, leftovers: [AppLeftover]) {
        guard !Self.isDemo, uninstalling == nil else { return }
        uninstalling = app.path
        cleanResult = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let err = Uninstaller.uninstall(app, leftovers: leftovers)
            let freed = app.appSize + leftovers.reduce(0) { $0 + $1.size }
            let trash = Cleaner.trashSize()
            DispatchQueue.main.async {
                self.cleanFailed = err != nil
                self.cleanResult = err.map { L("%@: %@", app.name, $0) }
                    ?? (app.brewCask != nil
                        ? L("%@ uninstalled with Homebrew. Its leftovers went to the Trash.", app.name)
                        : L("%@ moved to the Trash (%@). The space comes back when you empty the Trash.", app.name, Format.bytes(freed)))
                self.uninstalling = nil
                self.trashSize = trash
                self.scanApps()
            }
        }
    }

    func emptyTrash() {
        guard !Self.isDemo else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let err = Cleaner.emptyTrash()
            DispatchQueue.main.async {
                self.cleanResult = err.map { L("Couldn't empty the Trash: %@", $0) } ?? L("Trash emptied.")
                self.cleanFailed = err != nil
                self.trashSize = err == nil ? 0 : self.trashSize
                self.system = self.system   // nudge the disk ring
            }
        }
    }

    func loadEnergy() {
        guard !Self.isDemo else { return }
        queue.async {
            // top needs two samples to compute the power column.
            let out = Shell.run("/usr/bin/top", ["-l", "2", "-n", "15", "-o", "power", "-stats", "pid,power"])
            var power: [pid_t: Double] = [:]
            let blocks = out.components(separatedBy: "PID ")
            for line in (blocks.last ?? "").split(separator: "\n").dropFirst() {
                let cols = line.split(separator: " ", omittingEmptySubsequences: true)
                if cols.count >= 2, let pid = pid_t(cols[0]), let p = Double(cols[1]) { power[pid] = p }
            }
            DispatchQueue.main.async {
                self.apps = self.apps.map { row in
                    var r = row
                    let e = row.pids.compactMap { power[$0] }.reduce(0, +)
                    r.energy = e
                    return r
                }
            }
        }
    }

    // MARK: Derived

    /// One process inside an aggregated row, described so you can tell the 25 `node`s apart.
    struct ProcDetail: Identifiable {
        let pid: pid_t
        let what: String      // e.g. "metro start", "jest --watch", "Renderer"
        let project: String   // repo or worktree name, or the cwd folder
        let rss: Double
        let cpu: Double
        var id: pid_t { pid }
    }

    private var commandCache: [pid_t: String] = [:]

    func details(of row: AppRow) -> [ProcDetail] {
        let pids = Set(row.pids)
        return procs.filter { pids.contains($0.pid) }.map { p in
            let what = commandCache[p.pid] ?? {
                let c = Self.describe(p, args: ProcessSampler.arguments(p.pid))
                commandCache[p.pid] = c
                return c
            }()
            let project = projects.first { $0.procs.contains { $0.pid == p.pid } }?.name
                ?? (p.cwd.isEmpty || p.cwd == "/" ? "" : (p.cwd as NSString).lastPathComponent)
            return ProcDetail(pid: p.pid, what: what, project: project, rss: p.rss, cpu: p.cpu)
        }
        .sorted { $0.rss > $1.rss }
    }

    /// Short human label for a process: the script a runtime is running, or the helper role of an app.
    nonisolated static func describe(_ p: ProcInfo, args allArgs: [String]) -> String {
        let exe = (p.path as NSString).lastPathComponent
        // App helpers: "Brave Browser Helper (Renderer)" -> "Renderer"
        if let open = exe.firstIndex(of: "("), let close = exe.lastIndex(of: ")"), open < close {
            return String(exe[exe.index(after: open)..<close])
        }
        let args = allArgs.dropFirst()
        var parts: [String] = []
        for a in args {
            if a.hasPrefix("--type=") { return String(a.dropFirst(7)) }
            if a.hasPrefix("-") { if parts.isEmpty { continue } else { parts.append(a); break } }
            // Paths become their meaningful tail: ".../node_modules/.bin/metro" -> "metro"
            var name = a.contains("/") ? (a as NSString).lastPathComponent : a
            // A script deep inside a package is named after the package: ".../jest-worker/build/workers/processChild.js" -> "jest-worker"
            if let pkg = packageName(a), [".js", ".mjs", ".cjs"].contains(where: { name.hasSuffix($0) }) {
                parts.append(pkg)
                if parts.count == 2 { break } else { continue }
            }
            if ["index.js", "cli.js", "main.js", "index.mjs", "cli.mjs"].contains(name) {
                name = ((a as NSString).deletingLastPathComponent as NSString).lastPathComponent
                if name == "bin" || name == "dist" || name == "build" {
                    name = (((a as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent as NSString).lastPathComponent
                }
            }
            parts.append(name)
            if parts.count == 2 { break }
        }
        let text = parts.joined(separator: " ")
        return text.isEmpty ? (exe.isEmpty ? p.name : exe) : String(text.prefix(40))
    }

    /// "/x/node_modules/@scope/pkg/dist/a.js" -> "@scope/pkg"; nil outside node_modules.
    nonisolated private static func packageName(_ path: String) -> String? {
        guard let r = path.range(of: "/node_modules/", options: .backwards) else { return nil }
        let parts = path[r.upperBound...].split(separator: "/")
        guard let first = parts.first, first != ".bin" else { return nil }
        if first.hasPrefix("@"), parts.count > 1 { return "\(first)/\(parts[1])" }
        return String(first)
    }

    nonisolated private static func aggregate(_ procs: [ProcInfo]) -> [AppRow] {
        var byName: [String: (pids: [pid_t], rss: Double, cpu: Double)] = [:]
        for p in procs {
            byName[p.name, default: ([], 0, 0)].pids.append(p.pid)
            byName[p.name]!.rss += p.rss
            byName[p.name]!.cpu += p.cpu
        }
        return byName.map { AppRow(name: $0.key, pids: $0.value.pids, rss: $0.value.rss, cpu: $0.value.cpu) }
    }

    // MARK: CPU alerts

    /// Runtimes whose name says nothing: blame the script and project instead.
    nonisolated static let generic: Set<String> = ["node", "java", "python3", "ruby", "bun", "deno"]

    private func checkCPU() {
        guard let alerts = cpuAlerts else { return }
        let culprits = apps.sorted { $0.cpu > $1.cpu }.prefix(1).map { a -> (name: String, pids: [pid_t], cpu: Double) in
            let mine = Set(a.pids)
            if Self.generic.contains(a.name), let top = procs.filter({ mine.contains($0.pid) }).max(by: { $0.cpu < $1.cpu }) {
                return (blame(top), [top.pid], top.cpu)
            }
            return (a.name, a.pids, a.cpu)
        }
        cpuHot = alerts.check(total: system.cpuUsage, procs: procs, culprits: Array(culprits)) { a in
            switch a.kind {
            case .system:
                return (L("CPU at %ld%% for %@", Int(a.total), Self.short(a.since)),
                        L("%@ uses %ld%% CPU.", a.culprit, Int(a.cpu)))
            case .stuck:
                let who = procs.first { $0.pid == a.pids.first }.map(blame) ?? a.culprit
                return (L("%@ may be stuck", who),
                        L("%ld%% CPU for %@ without a break.", Int(a.cpu), Self.short(a.since)))
            }
        }
    }

    /// "jest-worker (acme-web · Claude Code)": what runs, where, and which agent session started it.
    private func blame(_ p: ProcInfo) -> String {
        let what = Self.generic.contains(p.name) ? Self.describe(p, args: ProcessSampler.arguments(p.pid)) : p.name
        var place: [String] = []
        if let proj = projects.first(where: { $0.procs.contains { $0.pid == p.pid } })?.name { place.append(proj) }
        if let agent = agents.first(where: { $0.pids.contains(p.pid) }) { place.append(agent.title ?? agent.harness) }
        return place.isEmpty ? what : "\(what) (\(place.joined(separator: " · ")))"
    }

    nonisolated static func short(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds))s" : Format.duration(seconds)
    }

    func recomputeInsight() {
        let s = system
        // "node" or "java" summed across every repo is not one thing you can safely kill.
        // For generic runtimes, point at the heaviest project instead.
        var topMem = apps.filter { !Self.generic.contains($0.name) }.max { $0.rss < $1.rss }
        if let proj = projects.first, proj.rss > (topMem?.rss ?? 0) {
            topMem = AppRow(name: proj.name, pids: proj.procs.map(\.pid), rss: proj.rss, cpu: proj.cpu)
        }
        let idleAndroid = emulators.first { $0.kind == .android }

        if s.swapFraction > 0.6 || s.memPressureLevel >= 4 {
            let swap = Format.bytes(s.swapUsed)
            if let emu = idleAndroid, emu.rss > 2 * 1_073_741_824 {
                insight = Insight(level: .danger, title: L("Out of memory"),
                                  detail: L("Swap %@. Emulator %@ uses %@.", swap, emu.name, Format.bytes(emu.rss)),
                                  actionLabel: L("Shut down"), action: .shutdown(emu))
            } else if let top = topMem {
                insight = Insight(level: .danger, title: L("Out of memory"),
                                  detail: L("Swap %@. %@ uses %@.", swap, top.name, Format.bytes(top.rss)),
                                  actionLabel: L("Quit"), action: .terminate(name: top.name, pids: top.pids))
            }
            return
        }
        if s.diskTotal > 0, s.diskFree / s.diskTotal < 0.1 {
            let total = cleanTotal
            insight = Insight(level: .warning, title: L("Disk almost full"),
                              detail: L("%@ free. Dev caches add up to %@.", Format.bytes(s.diskFree), Format.bytes(total)),
                              actionLabel: L("Open cleanup"), action: .openCleanup)
            return
        }
        if s.thermal == .serious || s.thermal == .critical {
            let top = apps.max { $0.cpu < $1.cpu }
            insight = Insight(level: .warning, title: L("Mac is heating up"),
                              detail: L("macOS is throttling. %@ at %ld%% CPU.", top?.name ?? "", Int(top?.cpu ?? 0)),
                              actionLabel: "", action: .none)
            return
        }
        if s.memPressureLevel == 2, let top = topMem {
            insight = Insight(level: .warning, title: L("Memory under pressure"),
                              detail: L("%@ uses %@.", top.name, Format.bytes(top.rss)),
                              actionLabel: L("Quit"), action: .terminate(name: top.name, pids: top.pids))
            return
        }
        insight = nil
    }

    // MARK: Actions

    func terminate(pids: [pid_t], force: Bool) {
        guard !Self.isDemo else { return }
        Actions.terminate(pids, force: force)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tickFast(forceProcs: true); self.tickSlow() }
    }

    func shutdown(_ emu: Emulator) {
        guard !Self.isDemo else { return }
        emulators.removeAll { $0.id == emu.id }
        queue.async {
            Actions.shutdown(emu)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.tickSlow(); self.tickFast(forceProcs: true) }
        }
    }

    func runInsightAction() {
        guard let i = insight else { return }
        switch i.action {
        case .terminate(let name, let pids):
            terminate(pids: pids, force: false)
            resolvedMessage = L("%@ quit.", name)
        case .shutdown(let emu):
            let freed = Format.bytes(emu.rss)
            shutdown(emu)
            resolvedMessage = L("Emulator shut down. %@ freed.", freed)
        case .openCleanup, .none:
            break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.resolvedMessage = nil }
    }

    func toggleCaffeinate() {
        caffeinated.toggle()
        Actions.setCaffeinate(caffeinated, process: &caffeinateProcess)
    }

    /// Generated text (cleanup items, orphan reasons, insight) is built in the old language; rebuild it.
    func languageChanged() {
        recomputeInsight()
        tickSlow()
        scanCleanup()
    }

    /// Always English: it gets pasted into tickets and threads.
    func diagnosticsText() -> String {
        let s = system
        var lines = [
            "DevMon · \(s.model) · up \(Format.duration(s.uptime))",
            "CPU \(Int(s.cpuUsage * 100))% · load \(String(format: "%.1f", s.loadAvg))",
            "Memory \(Format.bytes(s.memUsed)) / \(Format.bytes(s.memTotal)) · swap \(Format.bytes(s.swapUsed)) · pressure \(s.memPressureLevel)",
            "Disk \(Format.bytes(s.diskFree)) free of \(Format.bytes(s.diskTotal))",
            "",
            "Top memory:",
        ]
        for a in apps.sorted(by: { $0.rss > $1.rss }).prefix(5) {
            lines.append("  \(a.name): \(Format.bytes(a.rss)), \(Int(a.cpu))% CPU")
        }
        lines.append("Top CPU:")
        for a in apps.sorted(by: { $0.cpu > $1.cpu }).prefix(5) {
            lines.append("  \(a.name): \(Int(a.cpu))%")
        }
        if !ports.isEmpty {
            lines.append("Ports: " + ports.map { ":\($0.port) \($0.command)" }.joined(separator: ", "))
        }
        for a in agents {
            let work = a.work.map(\.project).filter { $0 != a.home }
            lines.append("Agent: \(a.harness)\(a.model.map { " \($0)" } ?? "") in \(a.home)\(work.isEmpty ? "" : " -> " + work.joined(separator: ", ")): \(Format.bytes(a.rss)), \(a.pids.count) processes, \(a.mcps.count) MCP servers")
        }
        if !leftovers.isEmpty {
            lines.append("Left behind by agents: " + leftovers.map { "\($0.name) ×\($0.count) in \($0.worktree) (\(Format.bytes($0.rss)))" }.joined(separator: ", "))
        }
        if !emulators.isEmpty {
            lines.append("Emulators: " + emulators.map { "\($0.name) (\(Format.bytes($0.rss)))" }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}
