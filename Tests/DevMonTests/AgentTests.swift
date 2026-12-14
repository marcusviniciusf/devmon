import XCTest
@testable import DevMon

final class AgentTests: XCTestCase {
    private let now = Date()

    private func proc(_ pid: pid_t, _ ppid: pid_t, _ name: String, cwd: String = "/Users/me/code/app",
                      path: String? = nil, rss: Double = 100) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, name: name, path: path ?? "/usr/local/bin/\(name)", cwd: cwd,
                 rss: rss, cpu: 1, startTime: now.addingTimeInterval(-Double(pid)))
    }

    private func lookups(_ args: [pid_t: [String]], hosts: [pid_t: (pid_t, String)] = [:]) -> AgentSampler.Lookups {
        AgentSampler.Lookups(
            args: { args[$0.pid] ?? [$0.name] },
            project: { dir in
                for repo in ["app", "devmon", "api"] where dir.contains("/code/\(repo)") { return repo }
                return nil
            },
            describe: { p in (args[p.pid] ?? [p.name]).dropFirst().first.map { ($0 as NSString).lastPathComponent } ?? p.name },
            parent: { hosts[$0].map { (ppid: $0.0, path: $0.1) } }
        )
    }

    // MARK: Detection

    func testDetectsHarnessesByNameAndScript() {
        XCTAssertEqual(AgentSampler.harness(name: "claude", path: "/Users/me/.local/share/claude/versions/2.1.332", args: []), "Claude Code")
        XCTAssertEqual(AgentSampler.harness(name: "codex", path: "/opt/homebrew/bin/codex", args: []), "Codex")
        XCTAssertEqual(AgentSampler.harness(name: "opencode-cli", path: "/x/opencode-cli", args: []), "OpenCode")
        XCTAssertEqual(AgentSampler.harness(name: "node", path: "/opt/homebrew/bin/node",
                                            args: ["node", "/opt/homebrew/lib/node_modules/@google/gemini-cli/dist/index.js"]), "Gemini CLI")
        XCTAssertEqual(AgentSampler.harness(name: "node", path: "/opt/homebrew/bin/node",
                                            args: ["node", "/usr/local/lib/node_modules/@anthropic-ai/claude-code/cli.js"]), "Claude Code")
    }

    func testIgnoresDesktopAppsAndPlainNode() {
        XCTAssertNil(AgentSampler.harness(name: "Claude", path: "/Applications/Claude.app/Contents/MacOS/Claude", args: []))
        XCTAssertNil(AgentSampler.harness(name: "Codex", path: "/Applications/Codex.app/Contents/MacOS/Codex", args: []))
        XCTAssertNil(AgentSampler.harness(name: "node", path: "/opt/homebrew/bin/node", args: ["node", "server.js"]))
    }

    func testMcpNames() {
        XCTAssertEqual(AgentSampler.mcpName(["node", "/opt/homebrew/bin/firebase", "mcp", "--tools", "a,b"]), "firebase")
        XCTAssertEqual(AgentSampler.mcpName(["npm", "exec", "@upstash/context7-mcp@latest"]), "context7-mcp")
        XCTAssertEqual(AgentSampler.mcpName(["node", "/x/node_modules/@modelcontextprotocol/server-github/dist/index.js"]), "server-github")
        XCTAssertEqual(AgentSampler.mcpName(["uvx", "mcp-server-fetch"]), "mcp-server-fetch")
        XCTAssertNil(AgentSampler.mcpName(["node", "vite", "--port", "3000"]))
    }

    func testModelAndFlags() {
        XCTAssertEqual(AgentSampler.model(["claude", "--model=claude-opus-5-5"]), "opus-5-5")
        XCTAssertEqual(AgentSampler.model(["codex", "-m", "gpt-5"]), "gpt-5")
        XCTAssertNil(AgentSampler.model(["claude", "--verbose"]))
        XCTAssertEqual(AgentSampler.value(of: ["--resume"], in: ["claude", "--resume", "abc"]), "abc")
        XCTAssertNil(AgentSampler.value(of: ["--resume"], in: ["claude", "--resume", "--verbose"]))
    }

    // MARK: Sessions

    func testSessionTreeSplitsMcpsAndWorkByProject() {
        let procs = [
            proc(100, 1, "T3 Code (Beta)", cwd: "/", path: "/Applications/T3 Code (Beta).app/Contents/MacOS/T3 Code (Beta)"),
            proc(200, 100, "claude", cwd: "/Users/me/code"),                       // opened outside any repo
            proc(201, 200, "node", rss: 300),                                     // firebase mcp
            proc(202, 200, "npm", rss: 50),                                       // npm exec context7
            proc(203, 202, "node", rss: 80),                                      // its child joins the MCP
            proc(204, 200, "zsh", cwd: "/Users/me/code/devmon"),                  // shell tool
            proc(205, 204, "swift-build", cwd: "/Users/me/code/devmon", rss: 900),
            proc(206, 200, "zsh", cwd: "/Users/me/code/api"),                     // idle shell: no work row
        ]
        let args: [pid_t: [String]] = [
            200: ["claude", "--model=claude-opus-5-5", "--resume=abc-123"],
            201: ["node", "/opt/homebrew/bin/firebase", "mcp"],
            202: ["npm", "exec", "@upstash/context7-mcp"],
            203: ["node", "/x/.bin/context7-mcp"],
            205: ["swift-build", "build"],
        ]
        let ports = [PortInfo(port: 4000, pid: 205, command: "swift-build", host: "127.0.0.1", isExposed: false)]
        let (sessions, leftovers) = AgentSampler.sample(procs: procs, ports: ports, lookups: lookups(args))

        XCTAssertEqual(sessions.count, 1)
        XCTAssertTrue(leftovers.isEmpty)
        let s = sessions[0]
        XCTAssertEqual(s.harness, "Claude Code")
        XCTAssertEqual(s.home, "code")
        XCTAssertEqual(s.model, "opus-5-5")
        XCTAssertEqual(s.sessionID, "abc-123")
        XCTAssertEqual(s.host, "T3 Code (Beta)")
        XCTAssertEqual(s.pids.count, 7)
        XCTAssertEqual(s.rss, 100 + 300 + 50 + 80 + 100 + 900 + 100)
        XCTAssertEqual(s.ports, [4000])
        XCTAssertEqual(s.mcps.map(\.name), ["firebase", "context7-mcp"])
        XCTAssertEqual(s.mcps[1].pids, [202, 203])
        XCTAssertEqual(s.work.map(\.project), ["devmon"])
        XCTAssertEqual(s.work[0].commands, ["swift-build"])   // binaries by name, not by argument
        XCTAssertEqual(s.work[0].rss, 1000)
    }

    func testNestedHarnessBelongsToOuterSession() {
        let procs = [
            proc(200, 1, "claude"),
            proc(201, 200, "zsh"),
            proc(202, 201, "claude"),          // `claude -p` run by the agent
        ]
        let (sessions, _) = AgentSampler.sample(procs: procs, ports: [], lookups: lookups([:]))
        XCTAssertEqual(sessions.map(\.pid), [200])
        XCTAssertEqual(sessions[0].pids, [200, 201, 202])
    }

    func testHostWalksThroughOtherUsersProcesses() {
        // Terminal (user) -> login (root, not in the sample) -> zsh -> claude
        let procs = [
            proc(10, 1, "Terminal", cwd: "/", path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"),
            proc(30, 20, "zsh"),
            proc(40, 30, "claude"),
        ]
        let (sessions, _) = AgentSampler.sample(procs: procs, ports: [], lookups: lookups([:], hosts: [20: (10, "/usr/bin/login")]))
        XCTAssertEqual(sessions.first?.host, "Terminal")
    }

    // MARK: Leftovers

    func testWorktreeNames() {
        XCTAssertEqual(AgentSampler.worktree(in: "/Users/me/repo/.claude/worktrees/dma-1-fix/ios/Pods/run")?.name, "dma-1-fix")
        XCTAssertEqual(AgentSampler.worktree(in: "/Users/me/.local/share/opencode/worktree/07e4f8/dma-2-x")?.name, "dma-2-x")
        XCTAssertEqual(AgentSampler.worktree(in: "/Users/me/.local/share/opencode/worktree/07e4f8/dma-2-x")?.harness, "OpenCode")
        XCTAssertNil(AgentSampler.worktree(in: "/Users/me/code/app"))
    }

    func testLeftoversGroupParentlessTreesInAgentWorktrees() {
        let wt = "/Users/me/repo/.claude/worktrees/dma-1-fix/ios/Pods/FirebaseCrashlytics"
        let procs = [
            proc(10, 1, "sh", cwd: "/", path: "/bin/sh"),
            proc(11, 10, "upload-symbols", cwd: "/", path: wt + "/upload-symbols", rss: 7),
            proc(20, 1, "sh", cwd: "/", path: "/bin/sh"),
            proc(21, 20, "upload-symbols", cwd: "/", path: wt + "/upload-symbols", rss: 7),
            proc(30, 1, "node", cwd: "/Users/me/code/app"),                            // not in a worktree
            proc(40, 99, "node", cwd: wt),                                             // still has a parent
        ]
        // The sh roots are found through their cwd; give them the worktree cwd.
        let rooted = procs.map { p in
            p.name == "sh" ? ProcInfo(pid: p.pid, ppid: 1, name: "sh", path: "/bin/sh", cwd: wt, rss: 1, cpu: 0, startTime: p.startTime) : p
        }
        let (_, leftovers) = AgentSampler.sample(procs: rooted, ports: [], lookups: lookups([:]))
        XCTAssertEqual(leftovers.count, 1)
        XCTAssertEqual(leftovers[0].name, "upload-symbols")
        XCTAssertEqual(leftovers[0].worktree, "dma-1-fix")
        XCTAssertEqual(leftovers[0].count, 2)
        XCTAssertEqual(Set(leftovers[0].pids), [10, 11, 20, 21])
        XCTAssertEqual(leftovers[0].rss, 16)
    }

    func testSessionKeySurvivesProcessRelaunch() {
        // T3 Code relaunches `claude --resume=<id>` every turn: new pid, same session.
        let first = AgentSampler.sample(procs: [proc(200, 1, "claude")], ports: [],
                                        lookups: lookups([200: ["claude", "--resume=abc"]])).sessions[0]
        let next = AgentSampler.sample(procs: [proc(900, 1, "claude")], ports: [],
                                       lookups: lookups([900: ["claude", "--resume=abc"]])).sessions[0]
        XCTAssertNotEqual(first.pid, next.pid)
        XCTAssertEqual(first.key, next.key)
    }

    func testHelpersAreFlagged() {
        let s = AgentSampler.sample(procs: [proc(200, 1, "claude")], ports: [],
                                    lookups: lookups([200: ["claude", "--no-session-persistence", "-p"]])).sessions[0]
        XCTAssertTrue(s.ephemeral)
    }

    func testClaudeSlug() {
        XCTAssertEqual(AgentTitles.slug("/Users/marcus.filho/Documents/veho"), "-Users-marcus-filho-Documents-veho")
    }
}
