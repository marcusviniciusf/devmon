import XCTest
@testable import DevMon

final class UninstallerTests: XCTestCase {
    var lib: String!

    override func setUpWithError() throws {
        lib = FileManager.default.temporaryDirectory.appendingPathComponent("devmon-lib-\(UUID())").path
        for rel in ["Caches/com.acme.chat", "Caches/Chat", "Logs/com.acme.chat", "Application Support/Chat",
                    "Application Support/Electron", "Containers/com.acme.chat", "Saved Application State/com.acme.chat.savedState",
                    "Group Containers/ABCDE12345.com.acme.chat", "Caches/com.acme.chatter", "Preferences/ByHost", "LaunchAgents"] {
            try FileManager.default.createDirectory(atPath: lib + "/" + rel, withIntermediateDirectories: true)
        }
        for f in ["Preferences/com.acme.chat.plist", "Preferences/ByHost/com.acme.chat.0000-1111.plist",
                  "LaunchAgents/com.acme.chat.updater.plist", "Preferences/com.acme.chatter.plist",
                  "LaunchAgents/com.acme.chatter.helper.plist"] {
            FileManager.default.createFile(atPath: lib + "/" + f, contents: Data())
        }
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: lib) }

    func testFindsLeftoversByBundleIDAndName() {
        let found = Uninstaller.leftovers(bundleID: "com.acme.chat", names: ["Chat", "Electron"], library: lib)
        let rels = Set(found.map { String($0.path.dropFirst(lib.count + 1)) })
        XCTAssertEqual(rels, ["Caches/com.acme.chat", "Caches/Chat", "Logs/com.acme.chat", "Application Support/Chat",
                              "Containers/com.acme.chat", "Saved Application State/com.acme.chat.savedState",
                              "Group Containers/ABCDE12345.com.acme.chat", "Preferences/com.acme.chat.plist",
                              "Preferences/ByHost/com.acme.chat.0000-1111.plist", "LaunchAgents/com.acme.chat.updater.plist"])
    }

    func testNeverMatchesAnotherAppOrAGenericName() {
        let found = Uninstaller.leftovers(bundleID: "com.acme.chat", names: ["Chat", "Electron"], library: lib).map(\.path)
        XCTAssertFalse(found.contains { $0.contains("chatter") })          // a different app whose id starts the same
        XCTAssertFalse(found.contains { $0.hasSuffix("/Electron") })      // shared Electron executable name
    }

    func testPersonalDataIsNotPreselected() {
        let found = Uninstaller.leftovers(bundleID: "com.acme.chat", names: ["Chat"], library: lib)
        let personal = Set(found.filter(\.personal).map(\.kind))
        XCTAssertEqual(personal, [.prefs, .data])
        XCTAssertTrue(found.filter { $0.kind == .cache || $0.kind == .log || $0.kind == .state }.allSatisfy { !$0.personal })
    }
}

/// Moves real files to the Trash, so it runs only with DEVMON_TRASH_TEST=1.
final class UninstallTrashTests: XCTestCase {
    func testUninstallMovesAppAndChosenLeftoversOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEVMON_TRASH_TEST"] == "1")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("devmon-uninstall-\(UUID())").path
        let appPath = root + "/DevMonProbe.app", cache = root + "/cache-probe", data = root + "/data-probe"
        for p in [appPath + "/Contents", cache, data] { try fm.createDirectory(atPath: p, withIntermediateDirectories: true) }
        defer { try? fm.removeItem(atPath: root) }
        let app = InstalledApp(path: appPath, name: "DevMonProbe", bundleID: "dev.local.devmon.probe", version: "1")
        let err = Uninstaller.uninstall(app, leftovers: [AppLeftover(path: cache, kind: .cache)])
        XCTAssertNil(err)
        XCTAssertFalse(fm.fileExists(atPath: appPath))
        XCTAssertFalse(fm.fileExists(atPath: cache))
        XCTAssertTrue(fm.fileExists(atPath: data))   // not chosen: stays
    }
}
