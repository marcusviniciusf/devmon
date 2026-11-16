import XCTest
@testable import DevMon

final class PortTests: XCTestCase {
    // MARK: lsof parsing

    func testParsesHostsAndExposure() {
        let out = """
        p100
        cnode
        f1
        n*:8097
        f2
        n127.0.0.1:3000
        f3
        n[::1]:3001
        f4
        n[::]:3002
        f5
        n0.0.0.0:3003
        f6
        n192.168.1.20:3004
        """
        let ports = Dictionary(uniqueKeysWithValues: DevSampler.parseListeners(out).map { ($0.port, $0) })
        XCTAssertEqual(ports.count, 6)
        XCTAssertEqual(ports[8097]?.isExposed, true)
        XCTAssertEqual(ports[3000]?.isExposed, false)
        XCTAssertEqual(ports[3001]?.isExposed, false)
        XCTAssertEqual(ports[3001]?.host, "::1")
        XCTAssertEqual(ports[3002]?.isExposed, true)
        XCTAssertEqual(ports[3003]?.isExposed, true)
        XCTAssertEqual(ports[3004]?.isExposed, true, "a LAN address is reachable from the network")
    }

    func testIPv4AndIPv6OnTheSamePortAreOneEntryExposedIfEitherIs() {
        let out = "p5\ncControlCenter\nf9\nn*:7000\nf10\nn[::1]:7000\np6\ncapp\nf1\nn127.0.0.1:9000\nf2\nn[::1]:9000"
        let ports = DevSampler.parseListeners(out)
        XCTAssertEqual(ports.count, 2)
        XCTAssertEqual(ports.first { $0.port == 7000 }?.isExposed, true)
        XCTAssertEqual(ports.first { $0.port == 9000 }?.isExposed, false)
    }

    func testDecodesEscapedCommandNames() {
        XCTAssertEqual(DevSampler.decodeLsof("T3\\x20Code\\x20\\x28Beta\\x29"), "T3 Code (Beta)")
        XCTAssertEqual(DevSampler.decodeLsof("rapportd"), "rapportd")
    }

    // MARK: classification

    func testDevAllowlist() {
        for name in ["node", "bun", "deno", "java", "ruby", "python3", "python3.12", "php", "go", "dotnet", "cargo",
                     "xcodebuild", "esbuild", "watchman", "adb", "qemu-system-aarch64", "postgres"] {
            XCTAssertTrue(DevSampler.isDev(name), name)
        }
        for name in ["OpenCode", "rapportd", "ControlCenter", "Google Drive", "com.docker.backend", "Docker",
                     "sharingd", "Dropbox", "Spotlight", "mDNSResponder", "T3 Code (Beta)"] {
            XCTAssertFalse(DevSampler.isDev(name), name)
        }
    }

    func testSharedDaemonsNeverOwnAProject() {
        XCTAssertTrue(DevSampler.canOwnProject("node"))
        XCTAssertTrue(DevSampler.canOwnProject("python3"))
        for name in ["adb", "watchman", "qemu-system-aarch64", "postgres", "OpenCode"] {
            XCTAssertFalse(DevSampler.canOwnProject(name), name)
        }
    }

    // MARK: script names

    func testScriptNameFromPackagePath() {
        XCTAssertEqual(DevSampler.scriptName("/u/.nvm/lib/node_modules/agent-react-devtools/dist/src/internal/daemon.js"), "agent-react-devtools")
        XCTAssertEqual(DevSampler.scriptName("/r/node_modules/.bin/vite"), "vite")
        XCTAssertEqual(DevSampler.scriptName("/r/node_modules/@scope/pkg/bin/cli.js"), "@scope/pkg")
        XCTAssertEqual(DevSampler.scriptName("/r/node_modules/.pnpm/vite@5/node_modules/vite/bin/vite.js"), "vite")
        XCTAssertEqual(DevSampler.scriptName("scripts/dev-server.js"), "dev-server")
    }

    func testScriptInfoSkipsFlagsAndHandlesInlineCode() {
        let info = DevSampler.scriptInfo(arguments: ["node", "--inspect", "-r", "ts-node/register", "/r/server.js", "--port", "1"], cwd: "/r")
        XCTAssertEqual(info?.name, "server")
        XCTAssertEqual(info?.path, "/r/server.js")
        XCTAssertEqual(DevSampler.scriptInfo(arguments: ["node", "server.js"], cwd: "/r")?.path, "/r/server.js")
        XCTAssertNil(DevSampler.scriptInfo(arguments: ["node", "-e", "require('http')"], cwd: "/r"))
        XCTAssertEqual(DevSampler.scriptInfo(arguments: ["python3", "-m", "http.server", "8000"], cwd: "/r")?.name, "http.server")
    }

    // MARK: grouping and honest labels

    private func project(_ name: String, pids: [pid_t]) -> ProjectGroup {
        let procs = pids.map {
            ProcInfo(pid: $0, ppid: 1, name: "node", path: "", cwd: "/home/u/\(name)", rss: 0, cpu: 0, startTime: Date())
        }
        return ProjectGroup(root: "/home/u/\(name)", name: name, isWorktree: false, procs: procs)
    }

    private func port(_ n: Int, _ pid: pid_t, _ cmd: String, host: String = "127.0.0.1") -> PortInfo {
        PortInfo(port: n, pid: pid, command: cmd, host: host, isExposed: !DevSampler.isLoopback(host))
    }

    func testOneRowPerProcess() {
        let ports = (1...10).map { port(52000 + $0, 7, "OpenCode") }
        let groups = DevSampler.groups(ports: ports, scripts: [:], projects: [])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].ports.count, 10)
        XCTAssertEqual(groups[0].name, "OpenCode")
        XCTAssertFalse(groups[0].isDev)
        XCTAssertFalse(groups[0].isExposed)
    }

    func testProjectLabelNeedsProjectCodeInTheRepo() {
        let repo = project("nosso-espaco", pids: [1, 2, 3, 4])
        let ports = [
            port(3000, 1, "node"),                       // the project's own dev server
            port(8097, 2, "node", host: "*"),            // global daemon started from inside the repo
            port(5037, 3, "adb"),                        // shared Android daemon, cwd in the repo
            port(8081, 4, "node"),                       // node with no readable script
        ]
        let scripts: [pid_t: ScriptInfo] = [
            1: ScriptInfo(name: "vite", path: "/home/u/nosso-espaco/node_modules/vite/bin/vite.js"),
            2: ScriptInfo(name: "agent-react-devtools", path: "/home/u/.nvm/lib/node_modules/agent-react-devtools/dist/daemon.js"),
        ]
        let byPid = Dictionary(uniqueKeysWithValues: DevSampler.groups(ports: ports, scripts: scripts, projects: [repo]).map { ($0.pid, $0) })
        XCTAssertEqual(byPid[1]?.project, "nosso-espaco")
        XCTAssertEqual(byPid[1]?.name, "vite")
        XCTAssertEqual(byPid[2]?.project, "")
        XCTAssertEqual(byPid[2]?.name, "agent-react-devtools")
        XCTAssertEqual(byPid[2]?.isExposed, true)
        XCTAssertEqual(byPid[3]?.project, "", "adb is not the project's")
        XCTAssertEqual(byPid[3]?.isDev, true)
        XCTAssertEqual(byPid[4]?.project, "nosso-espaco")
    }

    func testProjectOwnedGroupsSortFirst() {
        let repo = project("app", pids: [1])
        let ports = [port(80, 9, "nginx"), port(3000, 1, "node")]
        let groups = DevSampler.groups(ports: ports, scripts: [:], projects: [repo])
        XCTAssertEqual(groups.map(\.pid), [1, 9])
    }
}
