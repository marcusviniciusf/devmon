import Foundation

/// One listening socket, as `lsof` reports it.
struct PortInfo: Identifiable, Hashable {
    let port: Int
    let pid: pid_t
    let command: String      // raw executable name from lsof, not a display name
    var host: String = ""    // bind address: "127.0.0.1", "::1", "*", "0.0.0.0", "::"
    var isExposed = false    // reachable from other machines, so not loopback-only
    var id: String { "\(port)-\(pid)" }
}

/// The script a runtime was started with, read from the process arguments.
struct ScriptInfo: Hashable {
    let name: String         // package or script name: "agent-react-devtools", "vite", "dev-server"
    let path: String?        // absolute script path, nil for `-m module`
}

/// Every listening port of one process, shown as one row.
struct PortGroup: Identifiable, Hashable {
    let pid: pid_t
    let name: String         // honest display name, never inherited from a directory
    let project: String      // empty unless this process runs the project's own code
    let ports: [PortInfo]
    let isDev: Bool
    var isExposed: Bool { ports.contains(where: \.isExposed) }
    var id: pid_t { pid }
}

enum EmulatorKind: String { case ios = "iOS", android = "Android" }

struct Emulator: Identifiable, Hashable {
    let kind: EmulatorKind
    let name: String
    let identifier: String   // simulator UDID or qemu pid
    var rss: Double = 0
    var id: String { identifier }
}

struct Orphan: Identifiable, Hashable {
    let proc: ProcInfo
    let reason: String
    var id: pid_t { proc.pid }
}

/// Dev-specific readers: ports, emulators and orphans. These shell out, so they run on a slow cadence.
enum DevSampler {
    /// One `lsof` per call. Everything else (grouping, classification) works on this output in memory.
    static func ports() -> [PortInfo] {
        parseListeners(Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]))
    }

    /// Parses `lsof -Fpcn`: `p` starts a process, `c` is its command, `n` is `host:port` per socket.
    /// A port bound on both IPv4 and IPv6 yields one entry, exposed if either side is.
    static func parseListeners(_ output: String) -> [PortInfo] {
        var result: [PortInfo] = []
        var index: [String: Int] = [:]
        var pid: pid_t = 0
        var cmd = ""
        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = pid_t(value) ?? 0
            case "c": cmd = decodeLsof(value)
            case "n":
                guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let host = normalizeHost(String(value[..<colon]))
                let exposed = !isLoopback(host)
                let key = "\(port)-\(pid)"
                if let i = index[key] {
                    if exposed && !result[i].isExposed { result[i].host = host; result[i].isExposed = true }
                } else {
                    index[key] = result.count
                    result.append(PortInfo(port: port, pid: pid, command: cmd, host: host, isExposed: exposed))
                }
            default: break
            }
        }
        return result.sorted { $0.port < $1.port }
    }

    /// `[::1]` -> `::1`, `::ffff:127.0.0.1` -> `127.0.0.1`.
    private static func normalizeHost(_ raw: String) -> String {
        var host = raw
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.lowercased().hasPrefix("::ffff:") { host = String(host.dropFirst(7)) }
        return host
    }

    /// Wildcards (`*`, `0.0.0.0`, `::`) and LAN addresses are reachable from the network. Only loopback is private.
    static func isLoopback(_ host: String) -> Bool {
        host == "::1" || host == "localhost" || host.hasPrefix("127.")
    }

    /// lsof escapes spaces and punctuation in command names as `\xNN` ("T3\x20Code\x20\x28Beta\x29").
    static func decodeLsof(_ text: String) -> String {
        guard text.contains("\\x") else { return text }
        var bytes: [UInt8] = []
        let src = Array(text.utf8)
        var i = 0
        while i < src.count {
            if src[i] == 0x5C, i + 3 < src.count, src[i + 1] == 0x78,
               let byte = UInt8(String(decoding: src[(i + 2)...(i + 3)], as: UTF8.self), radix: 16) {
                bytes.append(byte)
                i += 4
            } else {
                bytes.append(src[i])
                i += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Port classification

    /// Names (lowercased, version digits stripped: "python3.12" -> "python") whose listeners a developer started on purpose.
    private static let devNames: Set<String> = [
        "node", "bun", "deno", "java", "ruby", "python", "php", "go", "dotnet", "cargo", "xcodebuild",
        "metro", "vite", "expo", "esbuild", "watchman", "adb",
        // Local services devs look for when a port is taken.
        "postgres", "redis-server", "mysqld", "mongod", "nginx", "php-fpm",
    ]

    /// Runtimes that execute project code. Shared daemons (adb, watchman, emulators, databases) are never "of" a project.
    private static let projectRuntimes: Set<String> = [
        "node", "bun", "deno", "java", "ruby", "python", "php", "go", "dotnet", "cargo", "xcodebuild", "metro", "vite", "expo", "esbuild",
    ]

    /// Runtimes whose useful name is the script, not the interpreter.
    private static let scriptRuntimes: Set<String> = ["node", "bun", "deno", "python", "ruby", "php"]

    static func nameKey(_ command: String) -> String {
        let lower = command.lowercased()
        if lower.hasPrefix("qemu-system") { return "qemu-system" }
        return String(lower.reversed().drop { $0.isNumber || $0 == "." }.reversed())
    }

    static func isDev(_ command: String) -> Bool {
        let key = nameKey(command)
        return key == "qemu-system" || devNames.contains(key)
    }

    static func canOwnProject(_ command: String) -> Bool { projectRuntimes.contains(nameKey(command)) }

    static func readsScript(_ command: String) -> Bool { scriptRuntimes.contains(nameKey(command)) }

    // MARK: Script names

    /// Reads the arguments of every script runtime that listens, so `node daemon.js` can be named after what it runs.
    /// One sysctl per such process, only for pids that already have a listening port.
    static func scripts(for ports: [PortInfo], cwds: [pid_t: String]) -> [pid_t: ScriptInfo] {
        var out: [pid_t: ScriptInfo] = [:]
        for p in ports where out[p.pid] == nil && readsScript(p.command) {
            if let info = scriptInfo(arguments: ProcessSampler.arguments(p.pid), cwd: cwds[p.pid] ?? "") { out[p.pid] = info }
        }
        return out
    }

    /// `arguments` is the full argv, interpreter first.
    static func scriptInfo(arguments: [String], cwd: String) -> ScriptInfo? {
        let takesValue: Set<String> = ["-r", "--require", "--loader", "--import", "--experimental-loader"]
        let inline: Set<String> = ["-e", "--eval", "-p", "--print", "-c"]
        var i = 1
        while i < arguments.count {
            let a = arguments[i]
            if a == "-m", i + 1 < arguments.count { return ScriptInfo(name: arguments[i + 1], path: nil) }
            if inline.contains(a) { return nil }
            if takesValue.contains(a) { i += 2; continue }
            if a.hasPrefix("-") { i += 1; continue }
            if i == 1, ["run", "serve", "task", "x"].contains(a) { i += 1; continue }   // deno run, bun run
            let absolute = a.hasPrefix("/") ? a : (cwd.isEmpty ? nil : (cwd as NSString).appendingPathComponent(a))
            return ScriptInfo(name: scriptName(a), path: absolute.map { ($0 as NSString).standardizingPath })
        }
        return nil
    }

    /// `.../node_modules/agent-react-devtools/dist/daemon.js` -> `agent-react-devtools`; `scripts/dev-server.js` -> `dev-server`.
    static func scriptName(_ arg: String) -> String {
        let parts = arg.split(separator: "/").map(String.init)
        if let nm = parts.lastIndex(of: "node_modules"), nm + 1 < parts.count {
            var name = parts[nm + 1]
            if name == ".bin", nm + 2 < parts.count { return parts[nm + 2] }
            if name.hasPrefix("@"), nm + 2 < parts.count { name += "/" + parts[nm + 2] }
            return name
        }
        return ((parts.last ?? arg) as NSString).deletingPathExtension
    }

    // MARK: Grouping

    /// One group per process. The project label is earned, not inherited:
    /// the runtime must run project code, its cwd must sit in a repo, and a script it runs must live in that repo.
    static func groups(ports: [PortInfo], scripts: [pid_t: ScriptInfo], projects: [ProjectGroup]) -> [PortGroup] {
        var byPid: [pid_t: [PortInfo]] = [:]
        for p in ports { byPid[p.pid, default: []].append(p) }
        let groups = byPid.map { pid, list -> PortGroup in
            let raw = list[0].command
            let script = scripts[pid]
            var project = ""
            if canOwnProject(raw), let repo = projects.first(where: { $0.procs.contains { $0.pid == pid } }) {
                let inside = script?.path.map { $0 == repo.root || $0.hasPrefix(repo.root + "/") } ?? true
                if inside { project = repo.name }
            }
            let name = raw.lowercased().hasPrefix("qemu-system") ? L("Android Emulator") : (script?.name ?? raw)
            return PortGroup(pid: pid, name: name, project: project,
                             ports: list.sorted { $0.port < $1.port }, isDev: isDev(raw))
        }
        return groups.sorted {
            if $0.project.isEmpty != $1.project.isEmpty { return !$0.project.isEmpty }
            let n = $0.name.localizedCaseInsensitiveCompare($1.name)
            return n == .orderedSame ? $0.ports[0].port < $1.ports[0].port : n == .orderedAscending
        }
    }

    static func emulators(procs: [ProcInfo]) -> [Emulator] {
        var list: [Emulator] = []
        let json = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "booted", "-j"])
        if let data = json.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let devices = root["devices"] as? [String: [[String: Any]]] {
            for (runtime, devs) in devices {
                let version = runtime.split(separator: ".").last.map { $0.replacingOccurrences(of: "iOS-", with: "iOS ").replacingOccurrences(of: "-", with: ".") } ?? ""
                for d in devs where (d["state"] as? String) == "Booted" {
                    let udid = d["udid"] as? String ?? ""
                    // Sum processes living under this simulator's data dir.
                    let rss = procs.filter { $0.path.contains(udid) }.reduce(0) { $0 + $1.rss }
                    list.append(Emulator(kind: .ios, name: "\(d["name"] as? String ?? "Simulator") · \(version)", identifier: udid, rss: rss))
                }
            }
        }
        for p in procs where p.path.contains("qemu-system") {
            let args = ProcessSampler.arguments(p.pid)
            var avd = "Android"
            if let i = args.firstIndex(of: "-avd"), i + 1 < args.count { avd = args[i + 1] }
            list.append(Emulator(kind: .android, name: avd.replacingOccurrences(of: "_", with: " "), identifier: "\(p.pid)", rss: p.rss))
        }
        return list
    }

    /// Dev processes left behind: their worktree is gone, or they were reparented to launchd long ago with no port.
    static func orphans(procs: [ProcInfo], ports: [PortInfo]) -> [Orphan] {
        let devNames: Set<String> = ["node", "jest", "watchman", "java", "ruby", "python3", "bun", "deno", "xcodebuild", "esbuild"]
        let portPids = Set(ports.map(\.pid))
        let fm = FileManager.default
        var result: [Orphan] = []
        for p in procs where devNames.contains(p.name) || p.name.hasPrefix("node") {
            if !p.cwd.isEmpty, !fm.fileExists(atPath: p.cwd) {
                result.append(Orphan(proc: p, reason: L("folder deleted · %@ ago", Format.duration(p.age))))
            } else if p.ppid == 1, !portPids.contains(p.pid), p.age > 6 * 3600, p.cpu < 1, p.name != "watchman" {
                result.append(Orphan(proc: p, reason: L("no parent, no port · %@ ago", Format.duration(p.age))))
            }
        }
        return result.sorted { $0.proc.rss > $1.proc.rss }
    }

}
