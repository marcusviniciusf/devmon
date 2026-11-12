import Foundation
import Darwin
import IOKit

struct SystemSnapshot {
    var cpuUsage: Double = 0            // 0...1
    var perfCores = 0
    var effCores = 0
    var loadAvg: Double = 0
    var memTotal: Double = 0
    var memUsed: Double = 0             // app + wired + compressed
    var memPressureLevel = 1            // 1 normal, 2 warn, 4 critical
    var memApp: Double = 0              // anonymous memory of apps
    var memWired: Double = 0
    var memCompressed: Double = 0
    var memCached: Double = 0           // file-backed + purgeable, reclaimable on demand
    var coreUsage: [Double] = []        // 0...1 per logical core, in kernel order
    var swapTotal: Double = 0
    var swapUsed: Double = 0
    var diskTotal: Double = 0
    var diskFree: Double = 0
    var gpuUsage: Double? = nil         // 0...1
    var netIn: Double = 0               // bytes/s
    var netOut: Double = 0
    var uptime: TimeInterval = 0
    var model = ""
    var thermal: ProcessInfo.ThermalState = .nominal

    var memFraction: Double { memTotal > 0 ? memUsed / memTotal : 0 }
    var diskFraction: Double { diskTotal > 0 ? (diskTotal - diskFree) / diskTotal : 0 }
    var swapFraction: Double { swapTotal > 0 ? swapUsed / swapTotal : 0 }
}

/// Reads system-wide metrics with Mach/sysctl/IOKit. No shelling out, cheap enough for 1s ticks.
final class SystemSampler {
    private var prevCPUTicks: [(user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)] = []
    private var lastCores: [Double] = []
    private var prevNet: (inBytes: UInt64, outBytes: UInt64, time: Date)?

    private lazy var model: String = {
        let chip = sysctlString("machdep.cpu.brand_string")
        let mem = Double(sysctlInt("hw.memsize")) / 1_073_741_824
        return "\(chip.replacingOccurrences(of: "Apple ", with: "")) · \(Int(mem.rounded())) GB"
    }()

    func sample() -> SystemSnapshot {
        var s = SystemSnapshot()
        s.model = model
        s.cpuUsage = cpuUsage()
        s.coreUsage = lastCores
        s.perfCores = Int(sysctlInt("hw.perflevel0.logicalcpu"))
        s.effCores = Int(sysctlInt("hw.perflevel1.logicalcpu"))

        var load = [Double](repeating: 0, count: 3)
        if getloadavg(&load, 3) > 0 { s.loadAvg = load[0] }

        readMemory(into: &s)
        readSwap(into: &s)
        readDisk(into: &s)
        s.gpuUsage = gpuUsage()
        readNetwork(into: &s)
        s.uptime = uptime()
        s.thermal = ProcessInfo.processInfo.thermalState
        return s
    }

    // MARK: CPU

    private func cpuUsage() -> Double {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard kr == KERN_SUCCESS, let info else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var current: [(UInt64, UInt64, UInt64, UInt64)] = []
        for i in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * i
            current.append((
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])),
                UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ))
        }
        defer { prevCPUTicks = current.map { (user: $0.0, sys: $0.1, idle: $0.2, nice: $0.3) } }
        guard prevCPUTicks.count == current.count else { return 0 }

        var busy: UInt64 = 0, total: UInt64 = 0
        var cores: [Double] = []
        for (i, c) in current.enumerated() {
            let p = prevCPUTicks[i]
            let u = c.0 &- p.user, sy = c.1 &- p.sys, id = c.2 &- p.idle, n = c.3 &- p.nice
            busy += u + sy + n
            total += u + sy + n + id
            let coreTotal = u + sy + n + id
            cores.append(coreTotal > 0 ? Double(u + sy + n) / Double(coreTotal) : 0)
        }
        lastCores = cores
        return total > 0 ? Double(busy) / Double(total) : 0
    }

    // MARK: Memory

    private func readMemory(into s: inout SystemSnapshot) {
        s.memTotal = Double(sysctlInt("hw.memsize"))
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
            let wired = Double(stats.wire_count)
            let compressed = Double(stats.compressor_page_count)
            s.memUsed = (app + wired + compressed) * page
            s.memApp = app * page
            s.memWired = wired * page
            s.memCompressed = compressed * page
            s.memCached = (Double(stats.external_page_count) + Double(stats.purgeable_count)) * page
        }
        s.memPressureLevel = Int(sysctlInt("kern.memorystatus_vm_pressure_level"))
    }

    private func readSwap(into s: inout SystemSnapshot) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 {
            s.swapTotal = Double(usage.xsu_total)
            s.swapUsed = Double(usage.xsu_used)
        }
    }

    // MARK: Disk

    /// "Important usage" free space includes purgeable data (matches Finder) but makes the
    /// CacheDelete daemon do real work, so read it at most once a minute.
    private var diskCache: (total: Double, free: Double, at: Date)?

    private func readDisk(into s: inout SystemSnapshot) {
        if let c = diskCache, Date().timeIntervalSince(c.at) < 60 {
            s.diskTotal = c.total
            s.diskFree = c.free
            return
        }
        let url = URL(fileURLWithPath: "/System/Volumes/Data")
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            s.diskTotal = Double(v.volumeTotalCapacity ?? 0)
            s.diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
            diskCache = (s.diskTotal, s.diskFree, Date())
        }
    }

    // MARK: GPU

    private func gpuUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var result: Double?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let util = stats["Device Utilization %"] as? Int {
                result = max(result ?? 0, Double(util) / 100)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return result
    }

    // MARK: Network

    private func readNetwork(into s: inout SystemSnapshot) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let name = String(cString: p.pointee.ifa_name)
            if p.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               name.hasPrefix("en") || name.hasPrefix("utun"),
               let data = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                inBytes += UInt64(data.pointee.ifi_ibytes)
                outBytes += UInt64(data.pointee.ifi_obytes)
            }
            ptr = p.pointee.ifa_next
        }
        let now = Date()
        if let prev = prevNet {
            let dt = now.timeIntervalSince(prev.time)
            if dt > 0, inBytes >= prev.inBytes, outBytes >= prev.outBytes {
                s.netIn = Double(inBytes - prev.inBytes) / dt
                s.netOut = Double(outBytes - prev.outBytes) / dt
            }
        }
        prevNet = (inBytes, outBytes, now)
    }

    // MARK: Uptime

    private func uptime() -> TimeInterval {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(tv.tv_sec)
    }
}

func sysctlInt(_ name: String) -> Int64 {
    var value: Int64 = 0
    var size = MemoryLayout<Int64>.size
    if sysctlbyname(name, &value, &size, nil, 0) != 0 {
        var v32: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &v32, &size, nil, 0) == 0 { return Int64(v32) }
        return 0
    }
    return size == 4 ? Int64(Int32(truncatingIfNeeded: value)) : value
}

func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "" }
    return String(cString: buf)
}
