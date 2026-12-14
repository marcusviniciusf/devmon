import Foundation
import IOKit
import IOKit.ps

struct BatteryInfo {
    var percent = 0
    var charging = false
    var onAC = false
    var minutesLeft: Int? = nil
    var cycles: Int? = nil
    var health: Int? = nil       // % of design capacity
    var maxMAh: Int? = nil       // what a full charge holds today
    var designMAh: Int? = nil    // what it held new
}

/// The internal SSD's self-test (SMART), plus wear and lifetime writes when smartmontools is installed.
struct DiskHealth: Equatable {
    var smartOK: Bool? = nil
    var wearPercent: Int? = nil      // NVMe "percentage used": 100 is the rated endurance, not a failure
    var bytesWritten: Double? = nil
    var powerOnHours: Int? = nil
    /// nil when smartctl is not installed, so the UI can say where wear figures come from.
    var smartctl: String? = nil
}

struct BTDevice: Identifiable, Hashable {
    let name: String
    let levels: String
    let lowest: Int
    var id: String { name }
}

struct HealthSnapshot {
    var battery: BatteryInfo? = nil
    var sleepBlockers: [String] = []
    var bluetooth: [BTDevice] = []
    var disk = DiskHealth()
}

enum HealthSampler {
    static func battery() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            var b = BatteryInfo()
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            b.percent = max > 0 ? cur * 100 / max : cur
            b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
            b.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if let t = d[kIOPSTimeToEmptyKey] as? Int, t > 0, !b.onAC { b.minutesLeft = t }

            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if service != 0 {
                defer { IOObjectRelease(service) }
                func prop(_ k: String) -> Int? {
                    IORegistryEntryCreateCFProperty(service, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
                }
                b.cycles = prop("CycleCount")
                let batteryData = IORegistryEntryCreateCFProperty(service, "BatteryData" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any]
                let raw = prop("AppleRawMaxCapacity") ?? batteryData?["AppleRawMaxCapacity"] as? Int
                let design = prop("DesignCapacity") ?? batteryData?["DesignCapacity"] as? Int
                if let raw, let design, design > 0 {
                    b.health = Swift.min(100, raw * 100 / design)
                    b.maxMAh = raw
                    b.designMAh = design
                }
            }
            return b
        }
        return nil
    }

    /// Apps holding a sleep-preventing power assertion, deduplicated by name.
    static func sleepBlockers() -> [String] {
        let out = Shell.run("/usr/bin/pmset", ["-g", "assertions"])
        let kinds = ["PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion"]
        var names: [String] = []
        for line in out.split(separator: "\n") where line.contains("pid ") && kinds.contains(where: { line.contains($0) }) {
            guard let open = line.firstIndex(of: "("), let close = line.firstIndex(of: ")"), open < close else { continue }
            var name = String(line[line.index(after: open)..<close])
            if name == "powerd" && line.contains("display is on") { continue }
            if name == "sharingd", line.contains("Handoff") { name = "Handoff" }
            if name == "runningboardd" { continue }
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    static func bluetooth() -> [BTDevice] {
        let json = Shell.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 20)
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var result: [BTDevice] = []
        for item in items {
            guard let connected = item["device_connected"] as? [[String: Any]] else { continue }
            for entry in connected {
                for (name, value) in entry {
                    guard let props = value as? [String: Any] else { continue }
                    var parts: [String] = []
                    var lowest = 100
                    let keys = [("device_batteryLevelMain", ""), ("device_batteryLevelLeft", L("L") + " "),
                                ("device_batteryLevelRight", L("R") + " "), ("device_batteryLevelCase", L("case") + " ")]
                    for (k, label) in keys {
                        if let s = props[k] as? String, let v = Int(s.replacingOccurrences(of: "%", with: "")) {
                            parts.append("\(label)\(v)%")
                            lowest = min(lowest, v)
                        }
                    }
                    if !parts.isEmpty {
                        let clean = name.replacingOccurrences(of: #"^.*['’]s "#, with: "", options: .regularExpression)
                        result.append(BTDevice(name: clean, levels: parts.joined(separator: " · "), lowest: lowest))
                    }
                }
            }
        }
        return result
    }

    static func disk() -> DiskHealth {
        var d = DiskHealth()
        let out = Shell.run("/usr/sbin/diskutil", ["info", "/"])
        if let line = out.split(separator: "\n").first(where: { $0.contains("SMART Status") }) {
            d.smartOK = line.contains("Verified")
        }
        // macOS has no wear counter of its own; smartmontools reads the NVMe health log without sudo.
        let paths = ["/opt/homebrew/bin/smartctl", "/usr/local/bin/smartctl", "/opt/homebrew/sbin/smartctl", "/usr/local/sbin/smartctl"]
        if let smartctl = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            d.smartctl = smartctl
            applySmartctl(Shell.run(smartctl, ["-a", "-j", "disk0"], timeout: 20), to: &d)
        }
        return d
    }

    /// Reads `smartctl -a -j` output. NVMe counts writes in units of 1000 512-byte blocks.
    static func applySmartctl(_ json: String, to d: inout DiskHealth) {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let log = root["nvme_smart_health_information_log"] as? [String: Any] else { return }
        d.wearPercent = log["percentage_used"] as? Int
        if let units = log["data_units_written"] as? Double { d.bytesWritten = units * 512_000 }
        d.powerOnHours = log["power_on_hours"] as? Int
    }
}
