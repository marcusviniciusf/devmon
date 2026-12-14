import Foundation
import Darwin

/// One coding-agent session (Claude Code, Codex, OpenCode…) and everything it started.
struct AgentSession: Identifiable, Hashable {
    let pid: pid_t
    let harness: String          // "Claude Code"
    var title: String?           // session name, or the last prompt
    let model: String?           // "opus-5-5"
    let host: String?            // app that launched it: "T3 Code (Beta)", "Terminal"
    let home: String             // project or folder the session opened in
    let homePath: String
    var sessionID: String?
    let ephemeral: Bool          // --no-session-persistence: a helper with no history
    var startTime: Date          // when the session began; the process can be much younger (T3 relaunches it each turn)
    var work: [AgentWork]        // projects its commands run in, heaviest first
    var mcps: [AgentChild]       // MCP servers, heaviest first
    var pids: [pid_t]            // the whole tree, session first
    var ports: [Int]
    var rss: Double
    var cpu: Double
    var id: pid_t { pid }
    /// Survives the harness restarting its process between turns, unlike `pid`.
    var key: String { sessionID.map { "\(harness)|\($0)" } ?? "\(harness)|\(pid)" }
}

/// Commands a session runs inside one project.
struct AgentWork: Identifiable, Hashable {
    let project: String
    var commands: [String]
    var pids: [pid_t]
    var rss: Double
    var cpu: Double
    var id: String { project }
}

/// An MCP server (with its own children) started by a session.
struct AgentChild: Identifiable, Hashable {
    let pid: pid_t
    let name: String
    var pids: [pid_t]
    var rss: Double
    var cpu: Double
    var id: pid_t { pid }
}

/// Processes whose session ended but that still run inside an agent's worktree.
struct AgentLeftover: Identifiable, Hashable {
    let name: String
    let worktree: String
    let harness: String
    var pids: [pid_t]
    var rss: Double
    var oldest: Date
    var count: Int
    var id: String { "\(harness)|\(worktree)|\(name)" }
}

/// Finds agent sessions in a process sample. Pure apart from the injected lookups, so tests can feed it fakes.
enum AgentSampler {
    struct Lookups {
        var args: (ProcInfo) -> [String]
        var project: (String) -> String?             // cwd -> repo or worktree name
        var describe: (ProcInfo) -> String           // short command label
        var parent: (pid_t) -> (ppid: pid_t, path: String)? = { _ in nil }   // processes of other users (login)
    }

    static func sample(procs: [ProcInfo], ports: [PortInfo], lookups: Lookups) -> (sessions: [AgentSession], leftovers: [AgentLeftover]) {
        let byPid = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var children: [pid_t: [pid_t]] = [:]
        for p in procs { children[p.ppid, default: []].append(p.pid) }

        var harnessOf: [pid_t: String] = [:]
        for p in procs {
            let needsArgs = runtimes.contains(p.name)
            if let h = harness(name: p.name, path: p.path, args: needsArgs ? lookups.args(p) : []) { harnessOf[p.pid] = h }
        }
        // A session is a harness with no harness above it; nested ones (`claude -p` run by an agent) belong to the outer tree.
        func hasHarnessAncestor(_ p: ProcInfo) -> Bool {
            var seen: Set<pid_t> = [p.pid]
            var cur = p.ppid
            while cur > 1, let q = byPid[cur], seen.insert(cur).inserted {
                if harnessOf[cur] != nil { return true }
                cur = q.ppid
            }
            return false
        }

        var sessions: [AgentSession] = []
        var claimed: Set<pid_t> = []
        for (pid, harness) in harnessOf {
            guard let root = byPid[pid], !hasHarnessAncestor(root) else { continue }
            let tree = descendants(of: pid, children: children)
            claimed.formUnion(tree)
            claimed.insert(pid)
            sessions.append(session(root: root, harness: harness, tree: tree, byPid: byPid, ports: ports, lookups: lookups))
        }
        sessions.sort { $0.rss > $1.rss }

        let leftovers = findLeftovers(procs: procs, byPid: byPid, children: children, harnessOf: harnessOf,
                                      claimed: claimed, lookups: lookups)
        return (sessions, leftovers)
    }

    // MARK: Harness detection

    static let runtimes: Set<String> = ["node", "bun", "deno", "python", "python3"]

    /// Names a coding-agent CLI from its executable, or from the script a runtime runs. App bundles are skipped:
    /// the Claude, Codex and Cursor desktop apps are apps, not sessions.
    static func harness(name: String, path: String, args: [String]) -> String? {
        if path.contains(".app/Contents/MacOS/") { return nil }
        // Claude Code installs as `~/.local/share/claude/versions/2.1.332`: the process name says "claude", the file doesn't.
        if let h = harness(exe: name.lowercased()) ?? harness(exe: (path as NSString).lastPathComponent.lowercased()) { return h }
        if path.contains("/claude/versions/") { return "Claude Code" }
        guard runtimes.contains(name), args.count > 1 else { return nil }
        let script = args[1].lowercased()
        if script.contains("@anthropic-ai/claude-code") { return "Claude Code" }
        if script.contains("@openai/codex") { return "Codex" }
        if script.contains("@google/gemini-cli") { return "Gemini CLI" }
        if script.contains("opencode-ai") { return "OpenCode" }
        return harness(exe: (script as NSString).lastPathComponent)
    }

    private static func harness(exe: String) -> String? {
        switch exe {
        case "claude": "Claude Code"
        case "codex": "Codex"
        case "opencode", "opencode-cli": "OpenCode"
        case "cursor-agent": "Cursor Agent"
        case "gemini": "Gemini CLI"
        case "aider": "Aider"
        default: nil
        }
    }

    // MARK: One session

    private static let shells: Set<String> = ["sh", "zsh", "bash", "fish", "dash"]

    private static func session(root: ProcInfo, harness: String, tree: [pid_t], byPid: [pid_t: ProcInfo],
                                ports: [PortInfo], lookups: Lookups) -> AgentSession {
        let args = lookups.args(root)
        let treeSet = Set(tree)

        // MCP servers: the topmost process in the tree whose command line names an MCP server.
        var mcpOf: [pid_t: pid_t] = [:]          // pid -> MCP root pid
        var mcps: [pid_t: AgentChild] = [:]
        for pid in tree {                         // BFS order: parents before children
            guard let p = byPid[pid] else { continue }
            if let owner = mcpOf[p.ppid] {
                mcpOf[pid] = owner
                mcps[owner]?.pids.append(pid); mcps[owner]?.rss += p.rss; mcps[owner]?.cpu += p.cpu
            } else if let name = mcpName(lookups.args(p)) {
                mcpOf[pid] = pid
                mcps[pid] = AgentChild(pid: pid, name: name, pids: [pid], rss: p.rss, cpu: p.cpu)
            }
        }

        // Everything else is work, grouped by the project its cwd sits in.
        let home = lookups.project(root.cwd) ?? folderName(root.cwd)
        var work: [String: AgentWork] = [:]
        for pid in tree where mcpOf[pid] == nil {
            guard let p = byPid[pid] else { continue }
            let project = lookups.project(p.cwd) ?? folderName(p.cwd)
            var w = work[project] ?? AgentWork(project: project, commands: [], pids: [], rss: 0, cpu: 0)
            w.pids.append(pid); w.rss += p.rss; w.cpu += p.cpu
            if !shells.contains(p.name) {
                let what = label(p, lookups)
                if !w.commands.contains(what) { w.commands.append(what) }
            }
            work[project] = w
        }

        let all = [root] + tree.compactMap { byPid[$0] }
        return AgentSession(
            pid: root.pid,
            harness: harness,
            title: nil,
            model: model(args),
            host: host(of: root, byPid: byPid, parent: lookups.parent),
            home: home,
            homePath: root.cwd,
            sessionID: value(of: ["--resume", "-r", "--session-id"], in: args),
            ephemeral: args.contains("--no-session-persistence"),
            startTime: root.startTime,
            // A project with only idle shells in it tells you nothing; keep the ones running something.
            work: work.values.filter { !$0.commands.isEmpty }.sorted { $0.rss > $1.rss },
            mcps: mcps.values.sorted { $0.rss > $1.rss },
            pids: [root.pid] + tree,
            ports: ports.filter { $0.pid == root.pid || treeSet.contains($0.pid) }.map(\.port).sorted(),
            rss: all.reduce(0) { $0 + $1.rss },
            cpu: all.reduce(0) { $0 + $1.cpu }
        )
    }

    /// Binaries are known by name (`adb`, `sleep`, `upload-symbols`); runtimes by what they run (`jest-worker`, `vite`).
    private static func label(_ p: ProcInfo, _ lookups: Lookups) -> String {
        runtimes.contains(p.name) || shells.contains(p.name) || p.name == "npm" || p.name == "npx" ? lookups.describe(p) : p.name
    }

    static func descendants(of pid: pid_t, children: [pid_t: [pid_t]]) -> [pid_t] {
        var out: [pid_t] = []
        var queue = children[pid] ?? []
        var seen: Set<pid_t> = [pid]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard seen.insert(next).inserted else { continue }
            out.append(next)
            queue += children[next] ?? []
        }
        return out
    }

    /// `firebase mcp` -> "firebase", `npm exec @upstash/context7-mcp@latest` -> "context7-mcp".
    static func mcpName(_ args: [String]) -> String? {
        let tokens = args.filter { !$0.hasPrefix("-") }
        for (i, token) in tokens.enumerated() {
            let lower = token.lowercased()
            if let r = lower.range(of: "@modelcontextprotocol/") {
                // ".../@modelcontextprotocol/server-github/dist/index.js" -> "server-github"
                return clean(String(token[r.upperBound...].split(separator: "/").first ?? "mcp"))
            }
            let name = clean(token).lowercased()
            if name == "mcp" {
                // "firebase mcp": name it after the tool that serves it.
                return i > 0 ? clean(tokens[i - 1]) : "mcp"
            }
            if name.hasPrefix("mcp-") || name.hasSuffix("-mcp") || name.contains("-mcp-") || name.hasPrefix("mcp_") || name.hasSuffix("_mcp") {
                return clean(token)
            }
        }
        return nil
    }

    /// Last path component without an npm version: "@upstash/context7-mcp@1.2" -> "context7-mcp".
    private static func clean(_ token: String) -> String {
        var name = (token as NSString).lastPathComponent
        if let at = name.dropFirst().firstIndex(of: "@") { name = String(name[..<at]) }
        return name
    }

    static func model(_ args: [String]) -> String? {
        guard var m = value(of: ["--model", "-m"], in: args), !m.isEmpty else { return nil }
        if m.hasPrefix("claude-") { m.removeFirst(7) }
        return m
    }

    /// `--flag=value` or `--flag value`.
    static func value(of flags: [String], in args: [String]) -> String? {
        for (i, a) in args.enumerated() {
            for f in flags {
                if a.hasPrefix(f + "=") { return String(a.dropFirst(f.count + 1)) }
                if a == f, i + 1 < args.count, !args[i + 1].hasPrefix("-") { return args[i + 1] }
            }
        }
        return nil
    }

    /// The nearest app bundle above the session: T3 Code, Terminal, Cursor, iTerm.
    private static func host(of root: ProcInfo, byPid: [pid_t: ProcInfo], parent: (pid_t) -> (ppid: pid_t, path: String)?) -> String? {
        var cur = root.ppid
        var hops = 0
        while cur > 1, hops < 12 {
            hops += 1
            let info: (ppid: pid_t, path: String)? = byPid[cur].map { ($0.ppid, $0.path) } ?? parent(cur)
            guard let info else { return nil }
            if info.path.contains(".app/") {
                return ProcessSampler.displayName(name: (info.path as NSString).lastPathComponent, path: info.path)
            }
            cur = info.ppid
        }
        return nil
    }

    static func folderName(_ dir: String) -> String {
        if dir.isEmpty { return "?" }
        if dir == NSHomeDirectory() { return "~" }
        return (dir as NSString).lastPathComponent
    }

    // MARK: Leftovers

    /// Where each harness keeps its worktrees. A parentless process inside one outlived the session that started it.
    static let worktreeRoots: [(marker: String, harness: String)] = [
        ("/.claude/worktrees/", "Claude Code"),
        ("/.local/share/opencode/worktree/", "OpenCode"),
        ("/.cursor/worktrees/", "Cursor"),
        ("/.codex/worktrees/", "Codex"),
        ("/.t3/worktrees/", "T3 Code"),
    ]

    /// "…/.claude/worktrees/dma-4862-fix/ios/Pods" -> ("Claude Code", "dma-4862-fix").
    /// OpenCode nests a project hash first: ".../worktree/07e4f8/dma-4898-x" -> "dma-4898-x".
    static func worktree(in path: String) -> (harness: String, name: String)? {
        for (marker, harness) in worktreeRoots {
            guard let r = path.range(of: marker) else { continue }
            let parts = path[r.upperBound...].split(separator: "/").map(String.init)
            guard var name = parts.first else { continue }
            if parts.count > 1, name.count <= 12, name.allSatisfy(\.isHexDigit) { name = parts[1] }
            return (harness, name)
        }
        return nil
    }

    private static func findLeftovers(procs: [ProcInfo], byPid: [pid_t: ProcInfo], children: [pid_t: [pid_t]],
                                      harnessOf: [pid_t: String], claimed: Set<pid_t>, lookups: Lookups) -> [AgentLeftover] {
        var groups: [String: AgentLeftover] = [:]
        for p in procs where p.ppid == 1 && harnessOf[p.pid] == nil && !claimed.contains(p.pid) {
            guard let wt = worktree(in: p.cwd) ?? worktree(in: p.path) else { continue }
            let tree = [p] + descendants(of: p.pid, children: children).compactMap { byPid[$0] }
            // Name it after the heaviest process: `sh run` starts `upload-symbols`, which is the one you recognize.
            let main = tree.max { $0.rss < $1.rss } ?? p
            let name = label(main, lookups)
            let key = "\(wt.harness)|\(wt.name)|\(name)"
            var g = groups[key] ?? AgentLeftover(name: name, worktree: wt.name, harness: wt.harness, pids: [], rss: 0, oldest: p.startTime, count: 0)
            g.pids += tree.map(\.pid)
            g.rss += tree.reduce(0) { $0 + $1.rss }
            g.oldest = min(g.oldest, p.startTime)
            g.count += 1
            groups[key] = g
        }
        return groups.values.sorted { $0.oldest < $1.oldest }
    }
}

/// Reads session titles from the harness's own history files. Incremental: each tick reads only the bytes
/// appended since the last one, so a 20 MB transcript costs one full read, then a few KB per tick.
final class AgentTitles {
    private struct Cursor { var offset: UInt64; var title: String?; var prompt: String?; var created: Date? }
    private var cursors: [String: Cursor] = [:]

    /// Fills title, session id and real start time from the transcript.
    /// Claude Code keeps `~/.claude/projects/<cwd with every non-alphanumeric char as "-">/<session id>.jsonl`.
    func resolve(_ s: inout AgentSession) {
        guard s.harness == "Claude Code", !s.ephemeral else { return }
        let dir = NSHomeDirectory() + "/.claude/projects/" + Self.slug(s.homePath)
        let file: String
        if let id = s.sessionID {
            file = dir + "/\(id).jsonl"
        } else if let newest = Self.newestTranscript(in: dir, since: s.startTime) {
            file = newest
        } else {
            return
        }
        guard let c = read(file) else { return }
        s.title = c.title ?? c.prompt
        s.sessionID = s.sessionID ?? ((file as NSString).lastPathComponent as NSString).deletingPathExtension
        if let born = c.created, born < s.startTime { s.startTime = born }
    }

    static func slug(_ path: String) -> String {
        String(path.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }

    private static func newestTranscript(in dir: String, since: Date) -> String? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        var best: (String, Date)?
        for n in names where n.hasSuffix(".jsonl") {
            let path = dir + "/" + n
            guard let m = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, m >= since else { continue }
            if best == nil || m > best!.1 { best = (path, m) }
        }
        return best?.0
    }

    private func read(_ file: String) -> Cursor? {
        guard let h = FileHandle(forReadingAtPath: file) else { return nil }
        defer { try? h.close() }
        var c = cursors[file] ?? Cursor(offset: 0)
        let size = (try? h.seekToEnd()) ?? 0
        if size < c.offset { c = Cursor(offset: 0) }   // rewritten
        if c.created == nil { c.created = (try? FileManager.default.attributesOfItem(atPath: file))?[.creationDate] as? Date }
        guard size > c.offset else { cursors[file] = c; return c }
        try? h.seek(toOffset: c.offset)
        // 4 MB at a time, and only whole lines: a half-written line is read again next tick.
        while true {
            guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { break }
            guard let lastNewline = chunk.lastIndex(of: 0x0A) else { break }
            Self.scan(chunk[chunk.startIndex...lastNewline], into: &c)
            c.offset += UInt64(lastNewline - chunk.startIndex + 1)
            try? h.seek(toOffset: c.offset)
        }
        cursors[file] = c
        return c
    }

    private static let markers: [(type: String, marker: Data, key: String, isTitle: Bool)] = [
        ("custom-title", Data(#""type":"custom-title""#.utf8), "customTitle", true),
        ("agent-name", Data(#""type":"agent-name""#.utf8), "agentName", true),
        ("last-prompt", Data(#""type":"last-prompt""#.utf8), "lastPrompt", false),
    ]

    private static func scan(_ data: Data, into c: inout Cursor) {
        for line in data.split(separator: 0x0A) where line.count < 64 << 10 {
            for m in markers where line.range(of: m.marker) != nil {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      obj["type"] as? String == m.type, let text = obj[m.key] as? String else { continue }
                let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                if clean.isEmpty { continue }
                if m.isTitle { c.title = clean } else { c.prompt = String(clean.prefix(80)) }
            }
        }
    }
}

/// Per-pid caches for the agent scan. Only touched on the sampler queue.
final class AgentCache: @unchecked Sendable {   // confined to the sampler queue
    private var args: [pid_t: (start: Date, args: [String])] = [:]
    private var labels: [pid_t: (start: Date, label: String)] = [:]
    private let titles = AgentTitles()

    func sample(procs: [ProcInfo], ports: [PortInfo], projects: ProcessSampler) -> (sessions: [AgentSession], leftovers: [AgentLeftover]) {
        let alive = Set(procs.map(\.pid))
        args = args.filter { alive.contains($0.key) }
        labels = labels.filter { alive.contains($0.key) }
        let lookups = AgentSampler.Lookups(
            args: { [self] p in arguments(p) },
            project: { projects.projectName(for: $0) },
            describe: { [self] p in
                if let hit = labels[p.pid], hit.start == p.startTime { return hit.label }
                let label = Store.describe(p, args: arguments(p))
                labels[p.pid] = (p.startTime, label)
                return label
            },
            parent: { ProcessSampler.parent($0) }
        )
        var result = AgentSampler.sample(procs: procs, ports: ports, lookups: lookups)
        for i in result.sessions.indices { titles.resolve(&result.sessions[i]) }
        return result
    }

    private func arguments(_ p: ProcInfo) -> [String] {
        if let hit = args[p.pid], hit.start == p.startTime { return hit.args }
        let a = ProcessSampler.arguments(p.pid)
        args[p.pid] = (p.startTime, a)
        return a
    }
}
