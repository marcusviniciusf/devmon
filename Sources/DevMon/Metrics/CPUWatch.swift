import Foundation

/// A CPU problem worth a notification: the whole Mac busy for a while, or one process pinned long enough to look stuck.
struct CPUAlert: Equatable {
    enum Kind: Equatable { case system, stuck }
    let kind: Kind
    let key: String          // cooldown key: "system", or "<name>|<pid>|<start>"
    let culprit: String      // process or app name
    let pids: [pid_t]
    let cpu: Double          // percent of one core for the culprit; whole-Mac percent (0...100) is in `total`
    let total: Double
    let since: TimeInterval  // how long it has been over the line
}

/// Turns CPU samples into alerts. Short spikes (a build step, Spotlight) never alert:
/// a value must stay over its line for the whole window, and each key waits out a cooldown before alerting again.
struct CPUWatch {
    struct Settings: Equatable {
        var systemLine = 0.85                 // whole Mac, 0...1
        var systemFor: TimeInterval = 30
        var processLine = 90.0                // one process, percent of one core
        var processFor: TimeInterval = 180
        var cooldown: TimeInterval = 600
    }

    struct Sample {
        let pid: pid_t
        let name: String
        let start: Date
        let cpu: Double
    }

    var settings = Settings()
    private var systemSince: Date?
    private var processSince: [String: Date] = [:]
    private var lastAlert: [String: Date] = [:]

    /// True while the whole Mac has stayed over the line for the full window.
    private(set) var systemHot = false

    /// `total` is 0...1. `culprits` names who to blame in a whole-Mac alert, heaviest first.
    mutating func update(total: Double, procs: [Sample], culprits: [(name: String, pids: [pid_t], cpu: Double)],
                         now: Date = Date()) -> [CPUAlert] {
        var out: [CPUAlert] = []

        if total >= settings.systemLine {
            let since = systemSince ?? now
            systemSince = since
            systemHot = now.timeIntervalSince(since) >= settings.systemFor
            if systemHot, let top = culprits.first, ready("system", now) {
                out.append(CPUAlert(kind: .system, key: "system", culprit: top.name, pids: top.pids, cpu: top.cpu,
                                    total: total * 100, since: now.timeIntervalSince(since)))
            }
        } else {
            systemSince = nil
            systemHot = false
        }

        var seen = Set<String>()
        for p in procs where p.cpu >= settings.processLine {
            let key = "\(p.name)|\(p.pid)|\(Int(p.start.timeIntervalSince1970))"
            seen.insert(key)
            let since = processSince[key] ?? now
            processSince[key] = since
            if now.timeIntervalSince(since) >= settings.processFor, ready(key, now) {
                out.append(CPUAlert(kind: .stuck, key: key, culprit: p.name, pids: [p.pid], cpu: p.cpu,
                                    total: total * 100, since: now.timeIntervalSince(since)))
            }
        }
        // A process that dropped under the line, or exited, starts over.
        processSince = processSince.filter { seen.contains($0.key) }
        lastAlert = lastAlert.filter { now.timeIntervalSince($0.value) < settings.cooldown }

        for a in out { lastAlert[a.key] = now }
        // The whole-Mac alert already names the top process; don't send a second one about it (its cooldown still starts).
        if let sys = out.first(where: { $0.kind == .system }) {
            out.removeAll { $0.kind == .stuck && Set($0.pids).isSubset(of: Set(sys.pids)) }
        }
        return out
    }

    private func ready(_ key: String, _ now: Date) -> Bool {
        guard let last = lastAlert[key] else { return true }
        return now.timeIntervalSince(last) >= settings.cooldown
    }
}
