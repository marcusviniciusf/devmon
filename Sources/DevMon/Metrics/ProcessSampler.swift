import Foundation
import Darwin

struct ProcInfo: Identifiable, Hashable {
    let pid: pid_t
    let ppid: pid_t
    let name: String
    let path: String
    let cwd: String
    let rss: Double          // bytes
    let cpu: Double          // percent of one core (can exceed 100)
    let startTime: Date
    var age: TimeInterval { Date().timeIntervalSince(startTime) }
    var id: pid_t { pid }
}

/// A process group by project root (git repo or worktree).
struct ProjectGroup: Identifiable, Hashable {
    let root: String
    let name: String
    let isWorktree: Bool
    var procs: [ProcInfo]
    var ports: [Int] = []
    var id: String { root }
    var rss: Double { procs.reduce(0) { $0 + $1.rss } }
    var cpu: Double { procs.reduce(0) { $0 + $1.cpu } }
}

/// Enumerates the user's processes with libproc and computes CPU% from rusage deltas.
final class ProcessSampler {
    private struct Meta {
        let start: UInt64
        let name: String
        let path: String
        var cwd: String
        var cwdAt: Date
    }
    private var metaCache: [pid_t: Meta] = [:]
    private var prevTimes: [pid_t: (cpuNs: UInt64, at: UInt64)] = [:]
    private let uid = getuid()
    private var rootCache: [String: (root: String, isWorktree: Bool)?] = [:]
    private let timebase: mach_timebase_info_data_t = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return tb
    }()

    func sample() -> [ProcInfo] {
        // Only the current user's processes: half the syscalls, and the only ones we may kill anyway.
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
        guard bytes > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.size * 2)
        let filled = proc_listpids(UInt32(PROC_UID_ONLY), uid, &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let n = Int(filled) / MemoryLayout<pid_t>.size
        guard n > 0 else { return [] }

        let now = mach_absolute_time()
        var next: [pid_t: (UInt64, UInt64)] = [:]
        var nextMeta: [pid_t: Meta] = [:]
        var result: [ProcInfo] = []

        for pid in pids.prefix(Int(n)) where pid > 0 {
            var bsd = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { continue }
            guard bsd.pbi_uid == uid else { continue }

            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) == 0
                }
            }
            guard ok else { continue }

            let cpuTicks = usage.ri_user_time + usage.ri_system_time
            let cpuNs = cpuTicks * UInt64(timebase.numer) / UInt64(timebase.denom)
            var cpu = 0.0
            if let prev = prevTimes[pid], now > prev.at, cpuNs >= prev.cpuNs {
                let wallNs = (now - prev.at) * UInt64(timebase.numer) / UInt64(timebase.denom)
                cpu = Double(cpuNs - prev.cpuNs) / Double(wallNs) * 100
            }
            next[pid] = (cpuNs, now)

            // Path and name never change for a pid; cwd rarely does. Cache them to keep each tick cheap.
            let start = UInt64(bsd.pbi_start_tvsec)
            var meta = metaCache[pid]
            if meta == nil || meta!.start != start {
                let path = Self.path(pid)
                var name = withUnsafeBytes(of: bsd.pbi_name) { raw in
                    String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
                }
                if name.isEmpty { name = (path as NSString).lastPathComponent }
                meta = Meta(start: start, name: Self.displayName(name: name, path: path), path: path, cwd: Self.cwd(pid), cwdAt: Date())
            } else if Date().timeIntervalSince(meta!.cwdAt) > 15 {
                meta!.cwd = Self.cwd(pid)
                meta!.cwdAt = Date()
            }
            nextMeta[pid] = meta

            result.append(ProcInfo(
                pid: pid,
                ppid: pid_t(bsd.pbi_ppid),
                name: meta!.name,
                path: meta!.path,
                cwd: meta!.cwd,
                rss: Double(usage.ri_phys_footprint),
                cpu: cpu,
                startTime: Date(timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec))
            ))
        }
        prevTimes = next.mapValues { (cpuNs: $0.0, at: $0.1) }
        metaCache = nextMeta
        return result
    }

    /// Groups processes by the git root of their working directory.
    func groupByProject(_ procs: [ProcInfo], ports: [PortInfo]) -> [ProjectGroup] {
        let home = NSHomeDirectory()
        var groups: [String: ProjectGroup] = [:]
        for p in procs where p.cwd.hasPrefix(home + "/") {
            guard let r = projectRoot(for: p.cwd) else { continue }
            groups[r.root, default: ProjectGroup(
                root: r.root,
                name: (r.root as NSString).lastPathComponent,
                isWorktree: r.isWorktree,
                procs: []
            )].procs.append(p)
        }
        for port in ports {
            for (key, g) in groups where g.procs.contains(where: { $0.pid == port.pid }) {
                groups[key]?.ports.append(port.port)
            }
        }
        return groups.values.sorted { $0.rss > $1.rss }
    }

    /// Repo or worktree name for a directory, for labeling what an agent works on.
    func projectName(for dir: String) -> String? {
        guard dir.hasPrefix(NSHomeDirectory() + "/") else { return nil }
        return projectRoot(for: dir).map { ($0.root as NSString).lastPathComponent }
    }

    private func projectRoot(for dir: String) -> (root: String, isWorktree: Bool)? {
        if let cached = rootCache[dir] { return cached }
        let fm = FileManager.default
        var current = dir
        var found: (String, Bool)?
        while current.count > 1 {
            let git = current + "/.git"
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git, isDirectory: &isDir) {
                found = (current, !isDir.boolValue)
                break
            }
            current = (current as NSString).deletingLastPathComponent
        }
        // Deleted directories are not cached so orphan detection can see them.
        if fm.fileExists(atPath: dir) { rootCache[dir] = found }
        return found
    }

    // MARK: libproc helpers

    static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let r = proc_pidpath(pid, &buf, UInt32(buf.count))
        return r > 0 ? String(cString: buf) : ""
    }

    /// Parent and path of any process, including root-owned ones (`login`) that the user-only sample skips.
    static func parent(_ pid: pid_t) -> (ppid: pid_t, path: String)? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        return (pid_t(bsd.pbi_ppid), path(pid))
    }

    static func cwd(_ pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
    }

    /// Full command line, for telling Metro, jest and emulator processes apart.
    static func arguments(_ pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var idx = 4
        while idx < size, buf[idx] != 0 { idx += 1 }      // exec path
        while idx < size, buf[idx] == 0 { idx += 1 }      // padding
        var args: [String] = []
        var start = idx
        while idx < size, args.count < argc {
            if buf[idx] == 0 {
                args.append(String(decoding: buf[start..<idx], as: UTF8.self))
                start = idx + 1
            }
            idx += 1
        }
        return args
    }

    /// Turns helper names into the app name people know ("Slack Helper (Renderer)" -> "Slack").
    static func displayName(name: String, path: String) -> String {
        let apps = path.split(separator: "/")
            .filter { $0.hasSuffix(".app") && !$0.contains("Helper") }
            .map { String($0.dropLast(4)) }
        if let app = apps.last { return app }
        if name.hasPrefix("qemu-system") { return L("Android Emulator") }
        return name
    }
}
