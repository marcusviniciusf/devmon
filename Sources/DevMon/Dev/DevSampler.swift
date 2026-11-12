import Foundation

struct PortInfo: Identifiable, Hashable {
    let port: Int
    let pid: pid_t
    let command: String
    var project: String = ""
    var id: String { "\(port)-\(pid)" }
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
    static func ports() -> [PortInfo] {
        let out = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"])
        var result: [PortInfo] = []
        var pid: pid_t = 0
        var cmd = ""
        var seen = Set<String>()
        for line in out.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = pid_t(value) ?? 0
            case "c":
                cmd = value.replacingOccurrences(of: "\\x20", with: " ")
                if cmd.hasPrefix("qemu-system") { cmd = L("Android Emulator") }
            case "n":
                if let portStr = value.split(separator: ":").last, let port = Int(portStr) {
                    let key = "\(port)-\(pid)"
                    if !seen.contains(key) {
                        seen.insert(key)
                        result.append(PortInfo(port: port, pid: pid, command: cmd))
                    }
                }
            default: break
            }
        }
        return result.sorted { $0.port < $1.port }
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
