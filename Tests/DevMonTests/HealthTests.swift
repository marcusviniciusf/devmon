import XCTest
@testable import DevMon

final class HealthTests: XCTestCase {
    /// `smartctl -a -j disk0` on an Apple SSD, trimmed to the NVMe health log.
    func testSmartctlWearAndWritesComeFromTheNVMeLog() {
        let json = """
        {"device": {"name": "disk0", "protocol": "NVMe"},
         "smart_status": {"passed": true},
         "nvme_smart_health_information_log": {"critical_warning": 0, "temperature": 31, "available_spare": 100,
           "percentage_used": 3, "data_units_read": 112233445, "data_units_written": 80078125, "power_on_hours": 1210}}
        """
        var d = DiskHealth(smartOK: true)
        HealthSampler.applySmartctl(json, to: &d)
        XCTAssertEqual(d.wearPercent, 3)
        XCTAssertEqual(d.powerOnHours, 1210)
        XCTAssertEqual(d.bytesWritten ?? 0, 41e12, accuracy: 1e9) // 80,078,125 units x 512,000 bytes
        XCTAssertEqual(d.smartOK, true)
    }

    /// A USB drive or an error message has no NVMe log; nothing is guessed.
    func testSmartctlWithoutNVMeLogLeavesWearUnknown() {
        var d = DiskHealth(smartOK: true)
        HealthSampler.applySmartctl(#"{"smartctl": {"exit_status": 2}}"#, to: &d)
        HealthSampler.applySmartctl("not json", to: &d)
        XCTAssertNil(d.wearPercent)
        XCTAssertNil(d.bytesWritten)
        XCTAssertNil(d.powerOnHours)
    }
}
