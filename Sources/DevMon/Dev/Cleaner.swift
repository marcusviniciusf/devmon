import AppKit

/// Cleanup groups, ordered by how much a dev Mac usually reclaims from each.
enum CleanCategory: String, CaseIterable, Identifiable {
    case xcode, android, packages, projects, system, downloads
    var id: String { rawValue }

    var title: String {
        switch self {
        case .xcode: L("Xcode and iOS")
        case .android: "Android"
        case .packages: L("Packages and builds")
        case .projects: L("Stale projects")
        case .system: L("App caches and logs")
        case .downloads: L("Large downloads")
        }
    }

    var icon: String {
        switch self {
        case .xcode: "hammer"
        case .android: "iphone.gen3"
        case .packages: "shippingbox"
        case .projects: "folder"
        case .system: "internaldrive"
        case .downloads: "arrow.down.circle"
        }
    }

    var blurb: String {
        switch self {
        case .xcode: L("Rebuilt on the next build or when a device connects.")
        case .android: L("Emulators and images hold emulator data. Review first.")
        case .packages: L("Downloaded again on the next install.")
        case .projects: L("node_modules, Pods and builds of repos with no recent commit. An install brings them back.")
        case .system: L("Caches of closed apps, and logs. Open apps are left out.")
        case .downloads: L("Large files and old installers. Never pre-selected.")
        }
    }
}

struct CleanItem: Identifiable, Hashable {
    enum Risk: Hashable { case safe, review }
    enum Method: Hashable {
        case trash([String])            // move these paths to the Trash
        case trashContents(String)      // empty a folder into the Trash, keep the folder
        case command(String, [String])  // the tool's own cleanup (simctl, pnpm, brew)
    }

    let category: CleanCategory
    let title: String
    var detail: String
    let path: String                    // what "Mostrar no Finder" reveals; also the ignore key
    var measure: [String]               // paths whose size is reported
    var size: Double = 0
    let risk: Risk
    let method: Method
    var inUse: String? = nil            // why it should not be touched right now
    var preselect: Bool
    var id: String { "\(category.rawValue)|\(path)|\(measure.first ?? "")" }
}

/// Finds reclaimable space the way Mole and CleanMyMac do: known cache locations, per-tool
/// cleanup commands, stale build artifacts inside repos, and large old downloads.
/// Scanning never changes anything; `clean` only moves to the Trash or runs the tool's own command.
enum Cleaner {
    private static let home = NSHomeDirectory()
    private static let fm = FileManager.default
    private static let day: TimeInterval = 86_400

    struct Context {
        var busyDirs: [String] = []         // cwd of every running process
        var runningAVDs: Set<String> = []
        var processNames: [String] = []     // lowercased, to spot apps whose cache folder is not a bundle id
    }

    static func scan(_ ctx: Context) -> [CleanItem] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var items: [CleanItem] = []
        items += xcode(running: running, compilerRunning: Set(ctx.processNames))
        items += android(ctx)
        items += packages()
        items += projects(ctx)
        items += system(running: running, ctx: ctx)
        items += downloads()

        // du is the slow part; measure everything in parallel.
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: items.count) { i in
            let size = items[i].measure.reduce(0.0) { $0 + duSize($1) }
            lock.lock(); items[i].size = size; lock.unlock()
        }
        return items.filter { $0.size >= 50 * 1_048_576 }.sorted { $0.size > $1.size }
    }

    // MARK: Xcode

    private static let busyCompilers = ["swift-frontend", "swift-build", "xcodebuild", "clang", "swiftc"]

    private static func xcode(running: Set<String>, compilerRunning: Set<String>) -> [CleanItem] {
        var out: [CleanItem] = []
        let xcodeOpen = running.contains("com.apple.dt.Xcode")
        let dd = home + "/Library/Developer/Xcode/DerivedData"
        let projects = children(dd).filter { $0.lastPathComponent != "ModuleCache.noindex" }.count
        out.append(CleanItem(category: .xcode, title: "DerivedData",
                             detail: L("%ld projects · rebuilt on the next build", projects),
                             path: dd, measure: [dd], risk: .safe, method: .trashContents(dd),
                             inUse: xcodeOpen ? L("Xcode open") : nil, preselect: !xcodeOpen))

        for platform in ["iOS", "watchOS", "tvOS", "visionOS"] {
            let dir = home + "/Library/Developer/Xcode/\(platform) DeviceSupport"
            let versions = children(dir).sorted { mtime($0) > mtime($1) }
            guard versions.count > 1 else { continue }
            let old = versions.dropFirst().map(\.path)
            out.append(CleanItem(category: .xcode, title: L("Old %@ DeviceSupport", platform),
                                 detail: L("%ld versions · keeps the newest", old.count),
                                 path: dir, measure: old, risk: .safe, method: .trash(old), preselect: true))
        }

        let archives = home + "/Library/Developer/Xcode/Archives"
        let oldArchives = children(archives).flatMap { children($0.path) }
            .filter { Date().timeIntervalSince(mtime($0)) > 90 * day }.map(\.path)
        if !oldArchives.isEmpty {
            out.append(CleanItem(category: .xcode, title: L("Old archives"),
                                 detail: L("%ld older than 90 days · they hold dSYMs of shipped builds", oldArchives.count),
                                 path: archives, measure: oldArchives, risk: .review, method: .trash(oldArchives), preselect: false))
        }

        let sims = simulators()
        let devicesDir = home + "/Library/Developer/CoreSimulator/Devices"
        let stale = sims.filter { $0.available && !$0.booted && Date().timeIntervalSince($0.lastBooted) > 60 * day }
        if !stale.isEmpty {
            out.append(CleanItem(category: .xcode, title: L("Unused simulators"),
                                 detail: L("%ld unused for over 60 days · deletes the apps and data in each", stale.count),
                                 path: devicesDir, measure: stale.map { devicesDir + "/" + $0.udid }, risk: .review,
                                 method: .command("/usr/bin/xcrun", ["simctl", "delete"] + stale.map(\.udid)), preselect: false))
        }
        let unavailable = sims.filter { !$0.available }.map(\.udid)
        if !unavailable.isEmpty {
            let devices = home + "/Library/Developer/CoreSimulator/Devices"
            out.append(CleanItem(category: .xcode, title: L("Unavailable simulators"),
                                 detail: L("%ld from runtimes that no longer exist", unavailable.count),
                                 path: devices, measure: unavailable.map { devices + "/" + $0 },
                                 risk: .safe, method: .command("/usr/bin/xcrun", ["simctl", "delete", "unavailable"]),
                                 preselect: true))
        }

        // Clang and Swift keep precompiled modules in the per-user cache dir (/var/folders/…/C), outside DerivedData.
        if let clang = clangModuleCache() {
            let building = xcodeOpen || busyCompilers.contains { compilerRunning.contains($0) }
            out.append(CleanItem(category: .xcode, title: L("Clang module cache"),
                                 detail: L("precompiled modules · rebuilt on the next build"),
                                 path: clang, measure: [clang], risk: .safe, method: .trashContents(clang),
                                 inUse: building ? L("build running") : nil, preselect: !building))
        }

        for (title, rel, detail) in [
            (L("Simulator caches"), "Library/Developer/CoreSimulator/Caches", L("dyld and shaders, rebuilt on launch")),
            (L("Xcode Previews"), "Library/Developer/Xcode/UserData/Previews", L("simulators used by SwiftUI Previews")),
        ] {
            let p = home + "/" + rel
            guard fm.fileExists(atPath: p) else { continue }
            out.append(CleanItem(category: .xcode, title: title, detail: detail, path: p, measure: [p],
                                 risk: .safe, method: .trashContents(p), preselect: true))
        }
        return out
    }

    private struct Sim { let udid: String; let available: Bool; let booted: Bool; let lastBooted: Date }

    private static func simulators() -> [Sim] {
        let json = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j"], timeout: 20)
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let byRuntime = obj["devices"] as? [String: [[String: Any]]] else { return [] }
        let iso = ISO8601DateFormatter()
        let devices = home + "/Library/Developer/CoreSimulator/Devices/"
        return byRuntime.values.flatMap { $0 }.compactMap { d in
            guard let udid = d["udid"] as? String else { return nil }
            // lastBootedAt is missing for sims never booted; fall back to when the device folder last changed.
            let last = (d["lastBootedAt"] as? String).flatMap { iso.date(from: $0) }
                ?? mtime(URL(fileURLWithPath: devices + udid))
            return Sim(udid: udid, available: d["isAvailable"] as? Bool ?? true,
                       booted: (d["state"] as? String) == "Booted", lastBooted: last)
        }
    }

    // MARK: Android

    private static func android(_ ctx: Context) -> [CleanItem] {
        var out: [CleanItem] = []
        let avdDir = home + "/.android/avd"
        var usedImages = Set<String>()
        for avd in children(avdDir) where avd.pathExtension == "avd" {
            let name = avd.deletingPathExtension().lastPathComponent
            let config = (try? String(contentsOf: avd.appendingPathComponent("config.ini"), encoding: .utf8)) ?? ""
            for line in config.split(separator: "\n") where line.hasPrefix("image.sysdir.1") {
                if let v = line.split(separator: "=").last {
                    usedImages.insert(v.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                }
            }
            // The emulator holds *.lock files inside the AVD while it runs; the newest file is the last use.
            let files = (try? fm.contentsOfDirectory(at: avd, includingPropertiesForKeys: nil)) ?? []
            let used = files.map(mtime).max() ?? mtime(avd)
            let running = files.contains { $0.pathExtension == "lock" }
                || ctx.runningAVDs.contains { $0.replacingOccurrences(of: " ", with: "_") == name }
            out.append(CleanItem(category: .android, title: "AVD \(name.replacingOccurrences(of: "_", with: " "))",
                                 detail: L("used %@ · deletes the emulator's apps and data", ago(used)),
                                 path: avd.path, measure: [avd.path], risk: .review,
                                 method: .trash([avd.path, avdDir + "/\(name).ini"]),
                                 inUse: running ? L("running") : nil, preselect: false))
        }

        let sdk = home + "/Library/Android/sdk"
        for api in children(sdk + "/system-images") {
            for tag in children(api.path) {
                for abi in children(tag.path) {
                    let rel = "system-images/\(api.lastPathComponent)/\(tag.lastPathComponent)/\(abi.lastPathComponent)"
                    let unused = !usedImages.contains(rel)
                    out.append(CleanItem(category: .android, title: L("Image %@ %@", api.lastPathComponent, tag.lastPathComponent),
                                         detail: unused ? L("no AVD uses it · SDK Manager downloads it again") : L("used by an AVD"),
                                         path: abi.path, measure: [abi.path], risk: .review, method: .trash([abi.path]),
                                         inUse: unused ? nil : L("used by AVD"), preselect: false))
                }
            }
        }

        // Gradle keeps one cache folder and one wrapper per Gradle version; only the newest matters.
        var oldGradle: [String] = []
        for dir in [home + "/.gradle/caches", home + "/.gradle/wrapper/dists"] {
            let versions = children(dir).filter { $0.lastPathComponent.first?.isNumber == true || $0.lastPathComponent.hasPrefix("gradle-") }
                .sorted { mtime($0) > mtime($1) }
            oldGradle += versions.dropFirst().map(\.path)
        }
        if !oldGradle.isEmpty {
            out.append(CleanItem(category: .android, title: L("Gradle: old versions"),
                                 detail: L("%ld folders · keeps the newest version", oldGradle.count),
                                 path: home + "/.gradle", measure: oldGradle, risk: .safe, method: .trash(oldGradle), preselect: true))
        }
        // The SDK Manager installs NDKs side by side and never removes the old ones.
        let ndks = children(sdk + "/ndk").sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
        if ndks.count > 1 {
            let old = ndks.dropFirst().map(\.path)
            out.append(CleanItem(category: .android, title: L("Old Android NDKs"),
                                 detail: L("%@ · keeps %@ · a project may pin an older one (ndkVersion)",
                                           ndks.dropFirst().map(\.lastPathComponent).joined(separator: ", "), ndks[0].lastPathComponent),
                                 path: sdk + "/ndk", measure: old, risk: .review, method: .trash(old), preselect: false))
        }

        let modules = home + "/.gradle/caches/modules-2"
        if fm.fileExists(atPath: modules) {
            out.append(CleanItem(category: .android, title: L("Gradle: dependencies"),
                                 detail: L("the next build downloads everything again (slow)"),
                                 path: modules, measure: [modules], risk: .review, method: .trash([modules]), preselect: false))
        }
        let cache = home + "/.android/cache"
        if fm.fileExists(atPath: cache) {
            out.append(CleanItem(category: .android, title: L("Android SDK cache"), detail: L("temporary downloads"),
                                 path: cache, measure: [cache], risk: .safe, method: .trashContents(cache), preselect: true))
        }
        return out
    }

    // MARK: Package managers

    private static func packages() -> [CleanItem] {
        var out: [CleanItem] = []
        func add(_ title: String, _ rel: String, _ detail: String, method: CleanItem.Method? = nil) {
            let p = rel.hasPrefix("/") ? rel : home + "/" + rel
            guard fm.fileExists(atPath: p) else { return }
            out.append(CleanItem(category: .packages, title: title, detail: detail, path: p, measure: [p],
                                 risk: .safe, method: method ?? .trashContents(p), preselect: true))
        }
        add("npm cache", ".npm/_cacache", L("packages downloaded by npm"))
        if let pnpm = which("pnpm") {
            add("pnpm store", "Library/pnpm/store", L("removes only packages no project uses (pnpm store prune)"),
                method: .command(pnpm, ["store", "prune"]))
        }
        add("Yarn cache", "Library/Caches/Yarn", L("packages downloaded by Yarn"))
        add("Bun cache", ".bun/install/cache", L("packages downloaded by Bun"))
        add("CocoaPods cache", "Library/Caches/CocoaPods", L("downloaded pods; pod install fetches them again"))
        if let brew = which("brew") {
            add("Homebrew", "Library/Caches/Homebrew", L("downloads and old versions (brew cleanup)"),
                method: .command(brew, ["cleanup", "--prune=all"]))
        } else {
            add("Homebrew cache", "Library/Caches/Homebrew", L("Homebrew downloads"))
        }
        add("pip cache", "Library/Caches/pip", L("downloaded Python packages"))
        add("Cargo registry", ".cargo/registry/cache", L("downloaded crates"))
        add("node-gyp", "Library/Caches/node-gyp", L("Node headers for native modules"))
        for dir in ["ms-playwright", "ms-playwright-mcp"] {
            let p = home + "/Library/Caches/" + dir
            guard fm.fileExists(atPath: p) else { continue }
            out.append(CleanItem(category: .packages, title: dir == "ms-playwright" ? L("Playwright browsers") : L("Playwright MCP browsers"),
                                 detail: L("npx playwright install downloads them again"), path: p, measure: [p],
                                 risk: .review, method: .trashContents(p), preselect: false))
        }

        // Metro and Jest leave haste maps and transform caches in $TMPDIR.
        let tmp = NSTemporaryDirectory()
        let metro = children(tmp).filter {
            let n = $0.lastPathComponent
            return n.hasPrefix("metro-") || n.hasPrefix("haste-map-") || n == "jest_dx" || n.hasPrefix("react-native-packager-cache")
        }.map(\.path)
        if !metro.isEmpty {
            out.append(CleanItem(category: .packages, title: L("Metro and Jest (temp)"), detail: L("%ld transform caches", metro.count),
                                 path: tmp, measure: metro, risk: .safe, method: .trash(metro), preselect: true))
        }
        return out
    }

    // MARK: Projects (like `mo purge`)

    private static let artifactNames = ["node_modules", "ios/Pods", "ios/build", "android/build", "android/app/build",
                                        "android/.gradle", ".expo", ".next", ".turbo", ".gradle", "Pods", "DerivedData"]

    private static func projects(_ ctx: Context) -> [CleanItem] {
        let roots = ["Documents", "Developer", "Projects", "code", "src", "dev", "repos", "workspace",
                     ".cursor/worktrees", ".local/share/opencode/worktree"].map { home + "/" + $0 }
        var repos: [String] = []
        for r in roots where fm.fileExists(atPath: r) { findRepos(r, depth: 4, into: &repos) }

        var out: [CleanItem] = []
        for repo in Set(repos) {
            var paths = artifactNames.map { repo + "/" + $0 }.filter { fm.fileExists(atPath: $0) }
            // Monorepos: one level of workspaces.
            for ws in ["apps", "packages", "libs"] {
                paths += children(repo + "/" + ws).map { $0.path + "/node_modules" }.filter { fm.fileExists(atPath: $0) }
            }
            guard !paths.isEmpty else { continue }
            let idle = Date().timeIntervalSince(lastActivity(repo))
            let busy = ctx.busyDirs.contains { $0 == repo || $0.hasPrefix(repo + "/") }
            let kinds = Array(Set(paths.map { ($0 as NSString).lastPathComponent })).sorted().joined(separator: ", ")
            let parent = ((repo as NSString).deletingLastPathComponent as NSString).lastPathComponent
            out.append(CleanItem(category: .projects, title: (repo as NSString).lastPathComponent,
                                 detail: "\(kinds) · \(idle < day ? L("touched today") : L("idle for %ld days", Int(idle / day))) · \(parent)",
                                 path: repo, measure: paths, risk: .safe, method: .trash(paths),
                                 inUse: busy ? L("process running") : nil, preselect: !busy && idle > 30 * day))
        }
        return out
    }

    private static func findRepos(_ dir: String, depth: Int, into repos: inout [String]) {
        if fm.fileExists(atPath: dir + "/.git") { repos.append(dir); return }
        guard depth > 0 else { return }
        let skip: Set<String> = ["node_modules", "Library", "Pods", "build", "dist", "vendor", "DerivedData"]
        for child in children(dir) where !skip.contains(child.lastPathComponent) && !child.lastPathComponent.hasPrefix(".") {
            findRepos(child.path, depth: depth - 1, into: &repos)
        }
    }

    /// Last commit or checkout: the git index and HEAD change on every add, commit and switch.
    private static func lastActivity(_ repo: String) -> Date {
        var gitDir = repo + "/.git"
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: gitDir, isDirectory: &isDir), !isDir.boolValue,
           let text = try? String(contentsOfFile: gitDir, encoding: .utf8),
           let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") }) {
            gitDir = line.dropFirst(7).trimmingCharacters(in: .whitespaces)   // worktree: .git is a file
        }
        return [gitDir + "/index", gitDir + "/HEAD", gitDir + "/logs/HEAD"]
            .map { mtime(URL(fileURLWithPath: $0)) }.max() ?? .distantPast
    }

    // MARK: App caches and logs

    private static func system(running: Set<String>, ctx: Context) -> [CleanItem] {
        var out: [CleanItem] = []
        let covered: Set<String> = ["Yarn", "CocoaPods", "Homebrew", "pip", "node-gyp", "ms-playwright", "ms-playwright-mcp"]
        let runningNames = Set(NSWorkspace.shared.runningApplications.compactMap { $0.localizedName?.lowercased() })
            .union(ctx.processNames)
        let caches = home + "/Library/Caches"
        for dir in children(caches) {
            let name = dir.lastPathComponent
            // Apple's own caches are tied to system services (and many are TCC-protected).
            guard !name.hasPrefix("com.apple."), !covered.contains(name) else { continue }
            // "BraveSoftware" -> "brave", "com.tinyspeck.slackmacgap" -> bundle id match.
            let isOpen = appOpen(name, running: running, runningNames: runningNames)
            out.append(CleanItem(category: .system, title: appName(bundleID: name),
                                 detail: L("cache · the app rebuilds it on launch"),
                                 path: dir.path, measure: [dir.path], risk: .safe, method: .trashContents(dir.path),
                                 inUse: isOpen ? L("app open") : nil, preselect: !isOpen))
        }
        // Electron and Chromium apps (Claude, Slack, Cursor, VS Code) keep their web caches in Application Support,
        // next to data that must stay: only these folders are rebuilt on launch.
        let support = home + "/Library/Application Support"
        for dir in children(support) where !dir.lastPathComponent.hasPrefix("com.apple.") {
            let found = electronCaches.map { dir.path + "/" + $0 }.filter { fm.fileExists(atPath: $0) }
            guard found.count >= 2 else { continue }   // one folder named Cache alone is not an Electron app
            let isOpen = chromiumRunning(dir.path) || appOpen(dir.lastPathComponent, running: running, runningNames: runningNames)
            out.append(CleanItem(category: .system, title: L("%@ (web cache)", dir.lastPathComponent),
                                 detail: L("cache · the app rebuilds it on launch"),
                                 path: dir.path, measure: found, risk: .safe, method: .trash(found),
                                 inUse: isOpen ? L("app open") : nil, preselect: !isOpen))
        }
        let logs = home + "/Library/Logs"
        out.append(CleanItem(category: .system, title: L("Logs"), detail: L("app logs and crash reports"),
                             path: logs, measure: [logs], risk: .safe, method: .trashContents(logs), preselect: true))
        return out
    }

    static let electronCaches = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache"]

    /// Matches a cache folder name to a running app: bundle id, or a name stem ("BraveSoftware" -> "brave").
    static func appOpen(_ name: String, running: Set<String>, runningNames: Set<String>) -> Bool {
        let stem = name.lowercased().replacingOccurrences(of: "software", with: "").replacingOccurrences(of: ".shipit", with: "")
        return running.contains(name) || running.contains { $0.lowercased().hasSuffix("." + name.lowercased()) }
            || (stem.count >= 4 && runningNames.contains { $0.contains(stem) || stem.contains($0.replacingOccurrences(of: " ", with: "")) })
            || runningNames.contains(String(stem.split(whereSeparator: { "-._@".contains($0) }).first ?? ""))
    }

    /// Chromium links `SingletonLock` to "<host>-<pid>" while the app runs. The folder name often differs
    /// from the app's (T3 Code uses "t3code-v2"), so this is the reliable signal.
    static func chromiumRunning(_ dir: String) -> Bool {
        guard let target = try? fm.destinationOfSymbolicLink(atPath: dir + "/SingletonLock"),
              let pid = Int32(target.split(separator: "-").last ?? "") else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    /// `$(getconf DARWIN_USER_CACHE_DIR)clang/ModuleCache`
    private static func clangModuleCache() -> String? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buf, buf.count) > 0 else { return nil }
        let p = String(cString: buf) + "clang/ModuleCache"
        return fm.fileExists(atPath: p) ? p : nil
    }

    private static func appName(bundleID: String) -> String {
        let updater = bundleID.hasSuffix(".ShipIt")
        let id = updater ? String(bundleID.dropLast(7)) : bundleID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return updater ? L("%@ (downloaded updates)", name) : name
        }
        return bundleID
    }

    // MARK: Downloads

    private static func downloads() -> [CleanItem] {
        let installers: Set<String> = ["dmg", "pkg", "zip", "xip", "ipa", "apk", "aab", "iso"]
        let dir = home + "/Downloads"
        return children(dir).compactMap { url in
            let age = Date().timeIntervalSince(mtime(url))
            let ext = url.pathExtension.lowercased()
            let isInstaller = installers.contains(ext) && age > 7 * day
            guard isInstaller || age > 30 * day else { return nil }
            return CleanItem(category: .downloads, title: url.lastPathComponent,
                             detail: (isInstaller ? L("installer") + " · " : "") + L("downloaded %@", ago(mtime(url))),
                             path: url.path, measure: [url.path], risk: .review, method: .trash([url.path]), preselect: false)
        }
    }

    // MARK: Clean

    /// Runs one item. Returns an error message, or nil on success.
    static func clean(_ item: CleanItem) -> String? {
        switch item.method {
        case .trash(let paths):
            for p in paths where fm.fileExists(atPath: p) {
                do { try fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil) }
                catch { return "\((p as NSString).lastPathComponent): \(error.localizedDescription)" }
            }
        case .trashContents(let dir):
            var failed = 0
            for child in children(dir) {
                if (try? fm.trashItem(at: child, resultingItemURL: nil)) == nil { failed += 1 }
            }
            if failed > 0 { return L("%ld items could not be moved", failed) }
        case .command(let tool, let args):
            _ = Shell.run(tool, args, timeout: 300)
        }
        return nil
    }

    /// Size of the Trash, or nil when macOS blocks reading it (no Full Disk Access).
    static func trashSize() -> Double? {
        let trash = home + "/.Trash"
        guard (try? fm.contentsOfDirectory(atPath: trash)) != nil else { return nil }
        return duSize(trash)
    }

    /// Finder empties every volume's Trash and handles locked items. Asks for Automation permission once.
    static func emptyTrash() -> String? {
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&err)
        return err.map { ($0[NSAppleScript.errorMessage] as? String) ?? L("Failed") }
    }

    // MARK: Helpers

    private static func children(_ dir: String) -> [URL] {
        ((try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.contentModificationDateKey],
                                       options: [.skipsHiddenFiles])) ?? [])
    }

    private static func mtime(_ url: URL) -> Date {
        ((try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date) ?? .distantPast
    }

    private static func ago(_ date: Date) -> String {
        let days = Int(Date().timeIntervalSince(date) / day)
        return days < 1 ? L("today") : days == 1 ? L("yesterday") : L("%ld days ago", days)
    }

    private static var whichCache: [String: String?] = [:]
    private static let whichLock = NSLock()

    /// Resolves a CLI from the user's login shell PATH (Homebrew, Volta, pnpm live outside the app's PATH).
    private static func which(_ tool: String) -> String? {
        whichLock.lock(); defer { whichLock.unlock() }
        if let hit = whichCache[tool] { return hit }
        let out = Shell.run("/bin/zsh", ["-lc", "command -v \(tool)"], timeout: 10)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let path = out.hasPrefix("/") ? out : nil
        whichCache[tool] = path
        return path
    }

    static func duSize(_ path: String) -> Double {
        let out = Shell.run("/usr/bin/du", ["-sk", path], timeout: 120)
        let kb = Double(out.split(separator: "\t").first ?? "0") ?? 0
        return kb * 1024
    }
}
