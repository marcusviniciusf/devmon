import AppKit
import Darwin

/// Every destructive operation lives here. UI always confirms before calling.
enum Actions {
    /// Graceful quit for apps (lets them save), SIGTERM for everything else.
    static func terminate(_ pids: [pid_t], force: Bool) {
        let me = getpid()
        for pid in pids where pid != me && pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid) {
                _ = force ? app.forceTerminate() : app.terminate()
            } else {
                kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
    }

    static func shutdown(_ emu: Emulator) {
        switch emu.kind {
        case .ios:
            Shell.run("/usr/bin/xcrun", ["simctl", "shutdown", emu.identifier])
        case .android:
            if let pid = pid_t(emu.identifier) { kill(pid, SIGTERM) }
        }
    }

    static func setCaffeinate(_ on: Bool, process: inout Process?) {
        if on {
            guard process == nil else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-di", "-w", "\(getpid())"]
            try? p.run()
            process = p
        } else {
            process?.terminate()
            process = nil
        }
    }
}
