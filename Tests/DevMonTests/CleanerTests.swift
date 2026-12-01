import XCTest
@testable import DevMon

final class CleanerTests: XCTestCase {
    func testAppOpenMatchesBundleIDAndName() {
        XCTAssertTrue(Cleaner.appOpen("com.tinyspeck.slackmacgap", running: ["com.tinyspeck.slackmacgap"], runningNames: []))
        XCTAssertTrue(Cleaner.appOpen("Claude", running: [], runningNames: ["claude"]))
        XCTAssertTrue(Cleaner.appOpen("BraveSoftware", running: [], runningNames: ["brave browser"]))
        XCTAssertFalse(Cleaner.appOpen("Slack", running: [], runningNames: ["cursor", "xcode"]))
    }

    func testElectronCacheFoldersAreOnlyRebuildableOnes() {
        // Anything holding user data (Local Storage, IndexedDB, Cookies) must never be on this list.
        for keep in ["Local Storage", "IndexedDB", "Cookies", "Session Storage", "Preferences"] {
            XCTAssertFalse(Cleaner.electronCaches.contains(keep))
        }
    }
}

final class ChromiumLockTests: XCTestCase {
    func testSingletonLockWithLivePidMeansOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("devmon-lock-\(UUID())").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        XCTAssertFalse(Cleaner.chromiumRunning(dir))
        try FileManager.default.createSymbolicLink(atPath: dir + "/SingletonLock", withDestinationPath: "host-\(getpid())")
        XCTAssertTrue(Cleaner.chromiumRunning(dir))
        try FileManager.default.removeItem(atPath: dir + "/SingletonLock")
        try FileManager.default.createSymbolicLink(atPath: dir + "/SingletonLock", withDestinationPath: "host-99999999")
        XCTAssertFalse(Cleaner.chromiumRunning(dir))
    }
}
