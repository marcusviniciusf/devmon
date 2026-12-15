import Foundation

/// `--demo` fills the app with made-up data and stops sampling, for screenshots that show
/// no real repo, process or device names.
extension Store {
    static let isDemo = CommandLine.arguments.contains("--demo")

    func loadDemo() {
        let gb = 1_073_741_824.0
        let now = Date()
        func proc(_ pid: pid_t, _ name: String, _ cwd: String, _ rss: Double, _ cpu: Double) -> ProcInfo {
            ProcInfo(pid: pid, ppid: 1, name: name, path: "/usr/local/bin/\(name)", cwd: cwd, rss: rss * gb, cpu: cpu,
                     startTime: now.addingTimeInterval(-7200))
        }

        var s = SystemSnapshot()
        s.model = "M4 Pro · 32 GB"
        s.cpuUsage = 0.34
        s.perfCores = 10
        s.effCores = 4
        s.coreUsage = [0.22, 0.18, 0.25, 0.12, 0.71, 0.64, 0.58, 0.33, 0.41, 0.29, 0.52, 0.19, 0.27, 0.36]
        s.loadAvg = 6.4
        s.memTotal = 32 * gb
        s.memUsed = 27.5 * gb
        s.memApp = 15.8 * gb
        s.memWired = 4.6 * gb
        s.memCompressed = 7.1 * gb
        s.memCached = 3.2 * gb
        s.memPressureLevel = 2
        s.swapTotal = 8 * gb
        s.swapUsed = 5.6 * gb
        s.diskTotal = 994 * gb
        s.diskFree = 182 * gb
        s.gpuUsage = 0.22
        s.netIn = 1_450_000
        s.netOut = 96_000
        s.uptime = 6 * 86_400 + 4 * 3600
        system = s
        // Typed steps: as one expression, older compilers (Xcode 16 in CI) give up type-checking it.
        cpuHistory = (0..<Store.historyLength).map { (i: Int) -> Double in
            let x = Double(i)
            let wave: Double = 0.12 * sin(x / 3)
            let ripple: Double = 0.05 * cos(x * 1.7)
            return 0.3 + wave + ripple
        }
        memHistory = (0..<Store.historyLength).map { (i: Int) -> Double in
            0.78 + 0.08 * Double(i) / Double(Store.historyLength)
        }

        let web = "/Users/demo/code/acme-web", mobile = "/Users/demo/code/acme-mobile", api = "/Users/demo/code/api-server"
        let emulator = proc(4101, "qemu-system-aarch64", "/", 6.2, 38)
        let demoProcs: [ProcInfo] = [
            emulator,
            proc(4201, "node", mobile, 1.4, 12), proc(4202, "node", mobile, 0.6, 3),
            proc(4203, "node", web, 0.9, 6), proc(4204, "node", web, 0.3, 1),
            proc(4205, "node", api, 0.4, 2), proc(4206, "node", "/Users/demo/code/old-prototype", 0.2, 0),
            proc(4207, "node", web, 0.1, 0),
            proc(4301, "Xcode", "/", 1.9, 4),
        ]
        procs = demoProcs

        apps = [
            AppRow(name: L("Android Emulator"), pids: [4101], rss: 6.2 * gb, cpu: 38),
            AppRow(name: "Google Chrome", pids: Array(5000..<5024), rss: 3.1 * gb, cpu: 14),
            AppRow(name: "node", pids: [4201, 4202, 4203, 4204, 4205, 4206], rss: 3.8 * gb, cpu: 24),
            AppRow(name: "Xcode", pids: [4301], rss: 1.9 * gb, cpu: 4),
            AppRow(name: "Slack", pids: Array(5100..<5106), rss: 0.9 * gb, cpu: 1),
            AppRow(name: "Docker", pids: [5200, 5201], rss: 0.8 * gb, cpu: 2),
            AppRow(name: "watchman", pids: [5300], rss: 0.5 * gb, cpu: 0),
            AppRow(name: "Figma", pids: Array(5400..<5404), rss: 0.7 * gb, cpu: 3),
        ]
        projects = [
            ProjectGroup(root: mobile, name: "acme-mobile", isWorktree: false, procs: demoProcs.filter { $0.cwd == mobile }, ports: [8081]),
            ProjectGroup(root: web, name: "acme-web", isWorktree: false, procs: demoProcs.filter { $0.cwd == web }, ports: [3000]),
            ProjectGroup(root: api, name: "api-server", isWorktree: true, procs: demoProcs.filter { $0.cwd == api }, ports: [4000]),
        ]
        // A dev server, a global daemon whose cwd happens to sit in a repo, and a multi-port app, to exercise grouping.
        func listener(_ port: Int, _ pid: pid_t, _ command: String, host: String = "127.0.0.1") -> PortInfo {
            PortInfo(port: port, pid: pid, command: command, host: host, isExposed: !DevSampler.isLoopback(host))
        }
        ports = [
            listener(3000, 4203, "node"),
            listener(4000, 4205, "node", host: "*"),
            listener(8081, 4201, "node"),
            listener(8097, 4207, "node", host: "*"),
            listener(5554, 4101, "qemu-system-aarch64"),
            listener(5037, 4101, "adb"),
            listener(5432, 6001, "postgres"),
            listener(6379, 6002, "redis-server"),
            listener(5000, 6020, "ControlCenter", host: "*"),
            listener(7000, 6020, "ControlCenter", host: "*"),
            listener(49205, 6021, "rapportd", host: "*"),
        ] + [50917, 52015, 52022, 52029, 52036].map { listener($0, 6010, "Acme Browser") }
        portScripts = [
            4203: ScriptInfo(name: "vite", path: web + "/node_modules/vite/bin/vite.js"),
            4207: ScriptInfo(name: "acme-devtools", path: "/Users/demo/.nvm/lib/node_modules/acme-devtools/dist/daemon.js"),
        ]
        rebuildPortGroups()
        emulators = [
            Emulator(kind: .android, name: "Pixel 9", identifier: "4101", rss: 6.2 * gb),
            Emulator(kind: .ios, name: "iPhone 17 Pro · 26.3", identifier: "demo-udid", rss: 1.2 * gb),
        ]
        let mb = 1_048_576.0
        agents = [
            AgentSession(pid: 7001, harness: "Claude Code", title: "Checkout retries", model: "opus-5-5", host: "Terminal",
                         home: "acme-web", homePath: web, sessionID: "demo", ephemeral: false,
                         startTime: now.addingTimeInterval(-5400),
                         work: [AgentWork(project: "acme-web", commands: ["vitest", "tsc"], pids: [7004, 7005], rss: 640 * mb, cpu: 35),
                                AgentWork(project: "api-server", commands: ["jest"], pids: [7006], rss: 310 * mb, cpu: 12)],
                         mcps: [AgentChild(pid: 7002, name: "github", pids: [7002], rss: 120 * mb, cpu: 0),
                                AgentChild(pid: 7003, name: "context7-mcp", pids: [7003], rss: 90 * mb, cpu: 0)],
                         pids: Array(7001...7006), ports: [5173], rss: 1_580 * mb, cpu: 51),
            AgentSession(pid: 7101, harness: "Codex", title: nil, model: "gpt-5", host: "Cursor",
                         home: "acme-mobile", homePath: mobile, sessionID: nil, ephemeral: false,
                         startTime: now.addingTimeInterval(-1500),
                         work: [AgentWork(project: "acme-mobile", commands: ["expo"], pids: [7102], rss: 420 * mb, cpu: 8)],
                         mcps: [], pids: [7101, 7102], ports: [8082], rss: 610 * mb, cpu: 9),
            AgentSession(pid: 7151, harness: "Claude Code", title: nil, model: "haiku-5-5", host: "T3 Code", home: "~",
                         homePath: "/Users/demo", sessionID: nil, ephemeral: true, startTime: now.addingTimeInterval(-20),
                         work: [], mcps: [], pids: [7151], ports: [], rss: 180 * mb, cpu: 2),
        ]
        leftovers = [
            AgentLeftover(name: "jest-worker", worktree: "fix-login-timeout", harness: "OpenCode", pids: [7201, 7202],
                          rss: 376 * mb, oldest: now.addingTimeInterval(-4 * 86_400), count: 1),
            AgentLeftover(name: "upload-symbols", worktree: "crash-symbols", harness: "Claude Code", pids: [7301, 7302, 7303],
                          rss: 29 * mb, oldest: now.addingTimeInterval(-3 * 86_400), count: 3),
        ]
        orphans = [Orphan(proc: demoProcs[6], reason: L("folder deleted · %@ ago", Format.duration(3 * 86_400)))]

        var h = HealthSnapshot()
        var b = BatteryInfo()
        b.percent = 87; b.onAC = true; b.cycles = 142; b.health = 94; b.maxMAh = 4_382; b.designMAh = 4_654
        h.battery = b
        h.sleepBlockers = ["Xcode"]
        h.bluetooth = [BTDevice(name: "AirPods Pro", levels: "\(L("L")) 80% \(L("R")) 75% \(L("case")) 60%", lowest: 60)]
        h.disk = DiskHealth(smartOK: true, wearPercent: 3, bytesWritten: 41e12, powerOnHours: 1_210, smartctl: "/opt/homebrew/bin/smartctl")
        health = h

        func item(_ cat: CleanCategory, _ title: String, _ detail: String, _ size: Double, risk: CleanItem.Risk = .safe,
                  command: Bool = false, inUse: String? = nil, preselect: Bool = true) -> CleanItem {
            let path = "/Users/demo/" + title
            return CleanItem(category: cat, title: title, detail: detail, path: path, measure: [path], size: size * gb,
                             risk: risk, method: command ? .command("/usr/bin/true", []) : .trash([path]),
                             inUse: inUse, preselect: preselect && inUse == nil)
        }
        cleanItems = [
            item(.xcode, "DerivedData", L("%ld projects · rebuilt on the next build", 7), 14.2),
            item(.xcode, L("Old %@ DeviceSupport", "iOS"), L("%ld versions · keeps the newest", 4), 9.6),
            item(.xcode, L("Unavailable simulators"), L("%ld from runtimes that no longer exist", 6), 5.1, command: true),
            item(.android, "AVD Pixel 9", L("used %@ · deletes the emulator's apps and data", L("today")), 12.4,
                 risk: .review, inUse: L("running"), preselect: false),
            item(.android, L("Image %@ %@", "android-34", "google_apis"), L("no AVD uses it · SDK Manager downloads it again"), 7.8,
                 risk: .review, preselect: false),
            item(.android, L("Gradle: old versions"), L("%ld folders · keeps the newest version", 3), 2.3),
            item(.packages, "pnpm store", L("removes only packages no project uses (pnpm store prune)"), 6.4, command: true),
            item(.packages, "npm cache", L("packages downloaded by npm"), 3.2),
            item(.packages, "CocoaPods cache", L("downloaded pods; pod install fetches them again"), 1.1),
            item(.projects, "old-prototype", "node_modules, Pods · " + L("idle for %ld days", 94), 2.9),
            item(.projects, "landing-2023", "node_modules, .next · " + L("idle for %ld days", 212), 1.6),
            item(.projects, "acme-web", "node_modules, .turbo · " + L("touched today"), 2.2, inUse: L("process running")),
            item(.system, "Google Chrome", L("cache · the app rebuilds it on launch"), 1.8, inUse: L("app open")),
            item(.system, "Spotify", L("cache · the app rebuilds it on launch"), 1.3),
            item(.system, L("Logs"), L("app logs and crash reports"), 0.6),
            item(.downloads, "Xcode_26.xip", L("installer") + " · " + L("downloaded %@", L("%ld days ago", 41)), 11.2,
                 risk: .review, preselect: false),
        ]
        cleanSelection = Set(cleanItems.filter { $0.preselect && $0.inUse == nil }.map(\.id))
        trashSize = 0
        aiSpend = AISpend.decode("""
        {"globalBudget": {"amount": 60, "period": "daily"}, "tools": [
          {"id": "claude", "name": "Claude Code", "mode": "cost", "today": 31.4, "month": 402.7,
           "chats": [{"name": "checkout redesign", "cost": 48.2}, {"name": "flaky e2e tests", "cost": 21.9}]},
          {"id": "cursor", "name": "Cursor", "mode": "cost", "today": 6.85, "month": 118.3},
          {"id": "opencode", "name": "OpenCode", "mode": "cost", "today": 2.1, "month": 37.6},
          {"id": "codex", "name": "Codex", "mode": "quota", "quotas": [
            {"id": "p", "label": "5 horas", "windowMins": 300, "usedPercent": 62, "resetsAt": \(Int(now.timeIntervalSince1970) + 7800)},
            {"id": "s", "label": "Semanal", "windowMins": 10080, "usedPercent": 18}]}]}
        """)
        installedApps = demoApps(gb: gb, now: now)
        appUpdates = demoUpdates()
        updatesCheckedAt = now.addingTimeInterval(-2 * 3600)
        updateJobs = ["/Applications/LocalSend.app": .running]
        recomputeInsight()
    }

    /// Common apps, so the Apps page has rows to show. Icons come from the bundle when it exists on this Mac.
    private func demoApps(gb: Double, now: Date) -> [InstalledApp] {
        func app(_ name: String, _ id: String, _ version: String, _ size: Double, days: Int?, cask: String? = nil,
                 running: Bool = false, _ leftovers: [(String, AppLeftover.Kind, Double)]) -> InstalledApp {
            var a = InstalledApp(path: "/Applications/\(name).app", name: name, bundleID: id, version: version)
            a.appSize = size * gb
            a.lastUsed = days.map { now.addingTimeInterval(-Double($0) * 86_400) }
            a.brewCask = cask
            a.running = running
            a.leftovers = leftovers.map { AppLeftover(path: "/Users/demo/Library/" + $0.0, kind: $0.1, size: $0.2 * gb) }
            return a
        }
        return [
            app("Android Studio", "com.google.android.studio", "2026.1", 3.2, days: 94, cask: "android-studio", [
                ("Caches/Google/AndroidStudio2026.1", .cache, 1.9), ("Logs/Google/AndroidStudio2026.1", .log, 0.2),
                ("Application Support/Google/AndroidStudio2026.1", .data, 0.6)]),
            app("Slack", "com.tinyspeck.slackmacgap", "4.53.3", 0.5, days: 0, running: true, [
                ("Application Support/Slack", .data, 1.6), ("Caches/com.tinyspeck.slackmacgap", .cache, 0.1)]),
            app("Google Chrome", "com.google.Chrome", "159.0", 0.75, days: 0, running: true, [
                ("Caches/Google/Chrome", .cache, 0.9), ("Application Support/Google/Chrome", .data, 2.1)]),
            app("Cursor", "com.todesktop.230313mzl4w4u92", "3.32.2", 1.1, days: 2, cask: "cursor", running: true, [
                ("Application Support/Cursor", .data, 6.8), ("Caches/com.todesktop.230313mzl4w4u92", .cache, 0.3),
                ("Logs/Cursor", .log, 0.05)]),
            app("LocalSend", "org.localsend.localsendApp", "1.18.2", 0.14, days: 34, cask: "localsend", [
                ("Containers/org.localsend.localsendApp", .data, 0.0001)]),
            app("zoom.us", "us.zoom.xos", "7.2.5", 0.86, days: nil, [
                ("Caches/us.zoom.xos", .cache, 0.05), ("Logs/zoom.us", .log, 0.01),
                ("Saved Application State/us.zoom.xos.savedState", .state, 0.001)]),
        ].sorted { $0.total > $1.total }
    }

    private func demoUpdates() -> [AppUpdate] {
        func update(_ name: String, _ id: String, _ from: String, _ to: String, _ route: AppUpdate.Route,
                    _ size: AppUpdate.Size, _ home: String) -> AppUpdate {
            AppUpdate(path: "/Applications/\(name).app", name: name, bundleID: id, installed: from, latest: to,
                      homepage: home, route: route, size: size)
        }
        return [
            update("LocalSend", "org.localsend.localsendApp", "1.18.2", "1.19.1", .brew("localsend"), .minor, "https://localsend.org/"),
            update("Android Studio", "com.google.android.studio", "2026.1", "2026.2.3.6", .brew("android-studio"), .minor,
                   "https://developer.android.com/studio/"),
            update("Cursor", "com.todesktop.230313mzl4w4u92", "3.32.2", "4.0.1", .brew("cursor"), .major, "https://www.cursor.com/"),
            update("Google Chrome", "com.google.Chrome", "159.0", "160.0.8201.12", .selfUpdating, .major, "https://www.google.com/chrome/"),
            update("Rectangle", "com.knollsoft.Rectangle", "2.0.5", "2.0.6", .selfUpdating, .patch, "https://rectangleapp.com/"),
        ]
    }
}
