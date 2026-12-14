import AppKit

/// A file an app leaves in ~/Library. Personal data (settings, documents, sign-ins) is listed but never pre-selected.
struct AppLeftover: Identifiable, Hashable {
    enum Kind: String { case cache, log, state, launchAgent, prefs, data }
    let path: String
    let kind: Kind
    var size: Double = 0
    var personal: Bool { kind == .prefs || kind == .data }
    var id: String { path }

    var label: String {
        switch kind {
        case .cache: L("cache")
        case .log: L("logs")
        case .state: L("window state")
        case .launchAgent: L("login item")
        case .prefs: L("settings")
        case .data: L("app data")
        }
    }
}

struct InstalledApp: Identifiable, Hashable {
    let path: String
    let name: String
    let bundleID: String
    let version: String
    var appSize: Double = 0
    var lastUsed: Date?
    var running = false
    var brewCask: String?
    var leftovers: [AppLeftover] = []
    var id: String { path }
    var total: Double { appSize + leftovers.reduce(0) { $0 + $1.size } }
}

/// Finds installed apps and what each one keeps in ~/Library, the way `mo uninstall` and AppCleaner do:
/// folders named after the bundle id or the app's name. Uninstalling moves everything to the Trash.
enum Uninstaller {
    private static let fm = FileManager.default
    private static let home = NSHomeDirectory()

    static func scan() -> [InstalledApp] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let casks = brewCasks()
        var apps: [InstalledApp] = []
        for dir in ["/Applications", home + "/Applications"] {
            for url in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "app" {
                guard let app = describe(url, running: running, casks: casks) else { continue }
                apps.append(app)
            }
        }
        // A folder two apps claim belongs to neither for sure (APFS ignores case: "claude" is "Claude"). Leave it.
        var claims: [String: Int] = [:]
        for a in apps { for l in a.leftovers { claims[l.path.lowercased(), default: 0] += 1 } }
        for i in apps.indices { apps[i].leftovers.removeAll { claims[$0.path.lowercased(), default: 0] > 1 } }

        // du is the slow part; measure every bundle and leftover in parallel.
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let size = Cleaner.duSize(apps[i].path)
            let left = apps[i].leftovers.map { l -> AppLeftover in var l = l; l.size = Cleaner.duSize(l.path); return l }
            lock.lock(); apps[i].appSize = size; apps[i].leftovers = left; lock.unlock()
        }
        return apps.sorted { $0.total > $1.total }
    }

    private static func describe(_ url: URL, running: Set<String>, casks: [String: String]) -> InstalledApp? {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        // Apple's apps are part of macOS (and SIP-protected); DevMon does not remove itself from here.
        guard !id.hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier else { return nil }
        let info = bundle.infoDictionary ?? [:]
        // The file name, as in /Applications: a localized display name can differ (Cursor.app shows another brand).
        let name = url.deletingPathExtension().lastPathComponent
        // Not the executable: a URL handler whose executable is `claude` would claim Claude's folders.
        let names = Set([name, info["CFBundleName"] as? String].compactMap { $0 })
        var app = InstalledApp(path: url.path, name: name, bundleID: id,
                               version: info["CFBundleShortVersionString"] as? String ?? "")
        app.lastUsed = lastUsed(url)
        app.running = running.contains(id)
        app.brewCask = casks[url.lastPathComponent]
        app.leftovers = leftovers(bundleID: id, names: names)
        return app
    }

    /// Folders and files named after the bundle id anywhere they usually live, and after the app's name where apps
    /// commonly use it (Application Support/Slack, Caches/Slack). Names shorter than 3 letters never match.
    static func leftovers(bundleID id: String, names: Set<String>, library: String = NSHomeDirectory() + "/Library") -> [AppLeftover] {
        var out: [AppLeftover] = []
        var seen = Set<String>()
        func add(_ rel: String, _ kind: AppLeftover.Kind) {
            let p = library + "/" + rel
            guard !seen.contains(p), fm.fileExists(atPath: p) else { return }
            seen.insert(p)
            out.append(AppLeftover(path: p, kind: kind))
        }
        // Generic executable names (Electron apps ship as "Electron") would match other apps' folders.
        let generic: Set<String> = ["Electron", "electron", "app", "App", "stable", "Launcher", "Application", "Helper", "Runner"]
        let byName = names.filter { $0.count >= 3 && !generic.contains($0) }
        add("Caches/\(id)", .cache)
        add("HTTPStorages/\(id)", .cache)
        add("HTTPStorages/\(id).binarycookies", .cache)
        add("WebKit/\(id)", .cache)
        add("Logs/\(id)", .log)
        add("Saved Application State/\(id).savedState", .state)
        add("Preferences/\(id).plist", .prefs)
        add("Application Support/\(id)", .data)
        add("Application Scripts/\(id)", .data)
        add("Containers/\(id)", .data)
        for n in byName {
            add("Caches/\(n)", .cache)
            add("Logs/\(n)", .log)
            add("Application Support/\(n)", .data)
        }
        for f in (try? fm.contentsOfDirectory(atPath: library + "/LaunchAgents")) ?? [] where f.hasPrefix(id + ".") {
            add("LaunchAgents/\(f)", .launchAgent)
        }
        for f in (try? fm.contentsOfDirectory(atPath: library + "/Preferences/ByHost")) ?? [] where f.hasPrefix(id + ".") {
            add("Preferences/ByHost/\(f)", .prefs)
        }
        // "group.com.tinyspeck.slackmacgap", "UBF8T346G9.com.microsoft.office" style shared containers.
        for f in (try? fm.contentsOfDirectory(atPath: library + "/Group Containers")) ?? []
        where f == "group.\(id)" || f.hasSuffix("." + id) {
            add("Group Containers/\(f)", .data)
        }
        return out
    }

    /// Spotlight's "last opened" date; nil for apps never opened since Spotlight indexed them.
    private static func lastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// App bundle name -> Homebrew cask token, so a cask app is removed with brew and brew's list stays right.
    private static func brewCasks() -> [String: String] {
        guard let brew = brewPath else { return [:] }
        let out = Shell.run(brew, ["info", "--json=v2", "--installed", "--cask"], timeout: 30)
        guard let data = out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]] else { return [:] }
        var map: [String: String] = [:]
        for c in casks {
            guard let token = c["token"] as? String else { continue }
            for artifact in c["artifacts"] as? [[String: Any]] ?? [] {
                for a in artifact["app"] as? [Any] ?? [] {
                    if let s = a as? String { map[(s as NSString).lastPathComponent] = token }
                    else if let d = a as? [String: Any], let target = d["target"] as? String { map[(target as NSString).lastPathComponent] = token }
                }
            }
        }
        return map
    }

    static var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: { fm.isExecutableFile(atPath: $0) })
    }

    /// Moves the app and the chosen leftovers to the Trash. A Homebrew cask goes through `brew uninstall --cask`,
    /// which deletes the app itself (no Trash) and keeps brew's list right. No `--zap`: zap also deletes settings and
    /// data the user left unticked. If brew fails (a cask that needs the admin password, say), nothing is touched.
    /// Apps owned by root (installed with a .pkg or the App Store) fall back to Finder, which asks for the password.
    /// Returns an error message, or nil on success.
    static func uninstall(_ app: InstalledApp, leftovers: [AppLeftover]) -> String? {
        if let cask = app.brewCask, let brew = brewPath {
            let r = Shell.runStatus(brew, ["uninstall", "--cask", cask], timeout: 300)
            if r.status != 0 {
                let reason = r.output.split(separator: "\n").last(where: { $0.contains("Error") }).map(String.init)
                    ?? r.output.split(separator: "\n").last.map(String.init) ?? "exit \(r.status)"
                return L("Homebrew could not uninstall it (%@). Run brew uninstall --cask %@ in Terminal.", reason, cask)
            }
        }
        if fm.fileExists(atPath: app.path) {
            do { try fm.trashItem(at: URL(fileURLWithPath: app.path), resultingItemURL: nil) }
            catch {
                var err: NSDictionary?
                let path = app.path.replacingOccurrences(of: "\"", with: "\\\"")
                NSAppleScript(source: "tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)")?.executeAndReturnError(&err)
                if let err { return (err[NSAppleScript.errorMessage] as? String) ?? error.localizedDescription }
            }
        }
        var failed: [String] = []
        for l in leftovers where fm.fileExists(atPath: l.path) {
            if (try? fm.trashItem(at: URL(fileURLWithPath: l.path), resultingItemURL: nil)) == nil {
                failed.append((l.path as NSString).lastPathComponent)
            }
        }
        return failed.isEmpty ? nil : L("Could not move: %@", failed.prefix(3).joined(separator: ", "))
    }
}
