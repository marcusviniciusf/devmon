import Foundation

/// Runs a command synchronously and returns stdout. Call only off the main thread.
enum Shell {
    @discardableResult
    static func run(_ launchPath: String, _ args: [String], timeout: TimeInterval = 15) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do { try process.run() } catch { return "" }

        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) {
            if process.isRunning { process.terminate() }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Like `run`, with the exit status and stderr folded into the output, for commands whose failure the user must see.
    static func runStatus(_ launchPath: String, _ args: [String], timeout: TimeInterval = 15) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out
        do { try process.run() } catch { return (-1, error.localizedDescription) }

        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if process.isRunning { process.terminate() }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    static func exitCode(_ launchPath: String, _ args: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}

enum Format {
    static func bytes(_ value: Double, decimals: Int = 1) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = value
        var i = 0
        while v >= 1024, i < units.count - 1 { v /= 1024; i += 1 }
        if i <= 1 { return "\(Int(v)) \(units[i])" }
        return String(format: "%.\(decimals)f \(units[i])", locale: L10n.locale, v)
    }

    static func shortBytes(_ value: Double) -> String {
        let gb = value / 1_073_741_824
        if gb >= 10 { return "\(Int(gb.rounded()))G" }
        if gb >= 1 { return String(format: "%.1fG", locale: L10n.locale, gb) }
        return "\(Int((value / 1_048_576).rounded()))M"
    }

    static func rate(_ bytesPerSec: Double) -> String {
        let mb = bytesPerSec / 1_048_576
        if mb >= 1 { return String(format: "%.1f MB/s", locale: L10n.locale, mb) }
        return String(format: "%.0f KB/s", bytesPerSec / 1024)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)min" }
        return "\(m)min"
    }
}
