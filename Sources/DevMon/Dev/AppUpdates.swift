import AppKit

/// What Homebrew's public cask list says about one app.
struct CaskInfo: Codable, Equatable {
    let token: String
    let version: String
    let homepage: String?
    let autoUpdates: Bool
}

/// An installed app with a newer version in Homebrew's list, and the way to get it.
struct AppUpdate: Identifiable, Equatable {
    /// How the new version gets installed: brew does it, the app does it, the App Store does it, or the user does.
    enum Route: Equatable { case brew(String), selfUpdating, appStore, website }
    enum Size: String { case major, minor, patch }

    let path: String
    let name: String
    let bundleID: String
    let installed: String
    let latest: String
    let homepage: String?
    let route: Route
    let size: Size
    var id: String { path }
    var cask: String? { if case .brew(let token) = route { token } else { nil } }
}

/// Opt-in update check. The one place DevMon goes online: it downloads Homebrew's public cask list
/// (https://formulae.brew.sh/api/cask.json, the same file for everyone, so nothing about this Mac is sent),
/// keeps a small app-name index of it, and compares it with the versions of the apps in /Applications.
enum AppUpdates {
    static let catalogURL = URL(string: "https://formulae.brew.sh/api/cask.json")!
    static let maxAge: TimeInterval = 86_400
    private static let fm = FileManager.default

    static var enabled: Bool { UserDefaults.standard.bool(forKey: "appUpdates") }

    static var caskroom: String? {
        ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"].first { fm.fileExists(atPath: $0) }
    }

    private static var indexURL: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("DevMon/cask-index.json")
    }

    // MARK: Index

    /// App file name ("Google Chrome.app") -> its cask. Casks installed with a .pkg have no app name and are left out.
    /// When two casks ship the same app name, the plain one wins over a variant ("firefox" over "firefox@beta").
    static func index(catalog data: Data) -> [String: CaskInfo]? {
        guard let casks = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var map: [String: CaskInfo] = [:]
        for c in casks {
            guard let token = c["token"] as? String, let version = c["version"] as? String, version != "latest" else { continue }
            let info = CaskInfo(token: token, version: version, homepage: c["homepage"] as? String,
                                autoUpdates: c["auto_updates"] as? Bool ?? false)
            for artifact in c["artifacts"] as? [[String: Any]] ?? [] {
                for a in artifact["app"] as? [Any] ?? [] {
                    let path = (a as? String) ?? ((a as? [String: Any])?["target"] as? String)
                    guard let path else { continue }
                    let name = (path as NSString).lastPathComponent
                    if let old = map[name], !(old.token.contains("@") && !token.contains("@")) { continue }
                    map[name] = info
                }
            }
        }
        return map
    }

    static func loadIndex() -> [String: CaskInfo]? {
        guard let data = try? Data(contentsOf: indexURL) else { return nil }
        return try? JSONDecoder().decode([String: CaskInfo].self, from: data)
    }

    private static func saveIndex(_ index: [String: CaskInfo]) {
        try? fm.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }

    /// Downloads the list (about 2 MB compressed) unless the server says it has not changed since the last time.
    static func download() async throws -> [String: CaskInfo] {
        var request = URLRequest(url: catalogURL, timeoutInterval: 60)
        let cached = loadIndex()
        // Last-Modified, not the ETag: the server weakens the ETag when it compresses, and then never answers 304.
        if cached != nil, let since = UserDefaults.standard.string(forKey: "caskLastModified") {
            request.setValue(since, forHTTPHeaderField: "If-Modified-Since")
        }
        // Ephemeral: the 19 MB answer should not also land in a disk cache.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        if http?.statusCode == 304, let cached { return cached }
        guard http?.statusCode == 200, let index = index(catalog: data) else {
            throw URLError(.badServerResponse)
        }
        saveIndex(index)
        UserDefaults.standard.set(http?.value(forHTTPHeaderField: "Last-Modified"), forKey: "caskLastModified")
        return index
    }

    // MARK: Matching

    /// Digit runs: "6.7.2 (72191)" -> [6, 7, 2, 72191].
    static func numbers(_ version: String) -> [Int] {
        version.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }

    /// How much newer `latest` is, or nil when it is not newer. Only the parts both versions have count:
    /// "2026.1" against "2026.1.2.6" is the same version written shorter, not an update. Casks add build
    /// details after a comma ("2026.2.3.6,rabbit3"); those are dropped.
    static func compare(installed: String, latest: String) -> AppUpdate.Size? {
        let a = numbers(installed)
        let b = numbers(String(latest.split(separator: ",").first ?? ""))
        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
            guard b[i] > a[i] else { return nil }
            return i == 0 ? .major : i == 1 ? .minor : .patch
        }
        return nil
    }

    /// Read from disk each time: `Bundle` caches its Info.plist, so it would still report the version from before an update.
    private static func info(_ path: String) -> [String: Any]? {
        NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any]
    }

    static func version(at path: String) -> String {
        info(path)?["CFBundleShortVersionString"] as? String ?? ""
    }

    /// Apps with a newer version in the index, by name.
    static func find(index: [String: CaskInfo], dirs: [String] = ["/Applications", NSHomeDirectory() + "/Applications"],
                     caskroom: String? = caskroom) -> [AppUpdate] {
        var out: [AppUpdate] = []
        for dir in dirs {
            for url in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "app" {
                guard let cask = index[url.lastPathComponent], let plist = info(url.path),
                      let id = plist["CFBundleIdentifier"] as? String, !id.hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier
                else { continue }
                let installed = plist["CFBundleShortVersionString"] as? String ?? ""
                guard let size = compare(installed: installed, latest: cask.version) else { continue }
                let route: AppUpdate.Route
                if let caskroom, fm.fileExists(atPath: caskroom + "/" + cask.token) { route = .brew(cask.token) }
                else if fm.fileExists(atPath: url.path + "/Contents/_MASReceipt") { route = .appStore }
                else if cask.autoUpdates { route = .selfUpdating }
                else { route = .website }
                out.append(AppUpdate(path: url.path, name: url.deletingPathExtension().lastPathComponent, bundleID: id,
                                     installed: installed, latest: String(cask.version.split(separator: ",").first ?? ""),
                                     homepage: cask.homepage, route: route, size: size))
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Updating

    /// `--greedy` because brew otherwise skips casks whose app updates itself, even when named.
    static func command(_ cask: String) -> String { "brew upgrade --cask --greedy \(cask)" }

    /// Runs the upgrade and hands the process out first, so the caller can cancel it. No terminal: a cask that
    /// needs the admin password fails instead of waiting for input nobody can type.
    static func upgrade(cask: String, started: (Process) -> Void) -> (status: Int32, output: String) {
        guard let brew = Uninstaller.brewPath else { return (-1, L("Homebrew is not installed.")) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: brew)
        process.arguments = ["upgrade", "--cask", "--greedy", cask]
        process.standardInput = FileHandle.nullDevice
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        started(process)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1800) { if process.isRunning { process.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// The line of brew's output worth showing: its error, or its last words.
    static func reason(_ output: String) -> String {
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let line = lines.last { $0.hasPrefix("Error") || $0.contains("sudo") || $0.contains("password") } ?? lines.last
        return String((line ?? "").prefix(200))
    }
}
