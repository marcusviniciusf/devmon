import XCTest
@testable import DevMon

final class AppUpdatesTests: XCTestCase {
    var root: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("devmon-updates-\(UUID())").path
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: root) }

    func testCompareCountsOnlyTheSharedParts() {
        XCTAssertEqual(AppUpdates.compare(installed: "1.18.2", latest: "1.19.1"), .minor)
        XCTAssertEqual(AppUpdates.compare(installed: "159.0.8154.59", latest: "160.0.1"), .major)
        XCTAssertEqual(AppUpdates.compare(installed: "7.2.5", latest: "7.2.6.90525"), .patch)
        // Build details after the comma are dropped.
        XCTAssertEqual(AppUpdates.compare(installed: "2026.1", latest: "2026.2.3.6,rabbit3"), .minor)
        // The same version written shorter, or with a build number in brackets, is not an update.
        XCTAssertNil(AppUpdates.compare(installed: "2026.2", latest: "2026.2.3.6,rabbit3"))
        XCTAssertNil(AppUpdates.compare(installed: "6.7.2 (72191)", latest: "6.7.2.72191"))
        XCTAssertNil(AppUpdates.compare(installed: "19.9903.1", latest: "19.9903.1,f254c3e77c997354f53c20415f7be138de1bcb8e"))
        // Older in the list, or numbered differently (Brave's app says 159.1.x, its cask 1.101.x): never an update.
        XCTAssertNil(AppUpdates.compare(installed: "2.0", latest: "1.9"))
        XCTAssertNil(AppUpdates.compare(installed: "159.1.101.63", latest: "1.101.63.0,201.63"))
        XCTAssertNil(AppUpdates.compare(installed: "", latest: "1.0"))
    }

    func testIndexMapsAppNamesAndPrefersThePlainCask() throws {
        let json = """
        [
          {"token": "firefox@beta", "version": "150.0b3", "homepage": "https://beta", "auto_updates": true,
           "artifacts": [{"app": ["Firefox.app"]}]},
          {"token": "firefox", "version": "149.0", "homepage": "https://firefox", "auto_updates": true,
           "artifacts": [{"app": ["Firefox.app"]}, {"zap": [{"trash": ["~/Library/Firefox"]}]}]},
          {"token": "localsend", "version": "1.19.1", "homepage": "https://localsend.org/", "auto_updates": null,
           "artifacts": [{"app": [{"target": "LocalSend.app"}]}]},
          {"token": "zoom", "version": "7.2.5", "artifacts": [{"pkg": ["zoomusInstallerFull.pkg"]}]},
          {"token": "nightly", "version": "latest", "artifacts": [{"app": ["Nightly.app"]}]}
        ]
        """
        let index = try XCTUnwrap(AppUpdates.index(catalog: Data(json.utf8)))
        XCTAssertEqual(Set(index.keys), ["Firefox.app", "LocalSend.app"])
        XCTAssertEqual(index["Firefox.app"], CaskInfo(token: "firefox", version: "149.0", homepage: "https://firefox", autoUpdates: true))
        XCTAssertEqual(index["LocalSend.app"]?.autoUpdates, false)
    }

    func testFindPicksHowEachAppUpdates() throws {
        let apps = root + "/Applications", caskroom = root + "/Caskroom"
        try makeApp(apps, "LocalSend", id: "org.localsend.localsendApp", version: "1.18.2")
        try makeApp(apps, "Chrome", id: "com.google.Chrome", version: "159.0")
        try makeApp(apps, "Store", id: "com.acme.store", version: "1.0", appStore: true)
        try makeApp(apps, "Site", id: "com.acme.site", version: "2.0.0")
        try makeApp(apps, "Current", id: "com.acme.current", version: "3.1")
        try makeApp(apps, "Notes", id: "com.apple.Notes", version: "1.0")
        try FileManager.default.createDirectory(atPath: caskroom + "/localsend", withIntermediateDirectories: true)

        func cask(_ token: String, _ version: String, auto: Bool = false) -> CaskInfo {
            CaskInfo(token: token, version: version, homepage: "https://\(token)", autoUpdates: auto)
        }
        let index = ["LocalSend.app": cask("localsend", "1.19.1"), "Chrome.app": cask("google-chrome", "160.0", auto: true),
                     "Store.app": cask("store", "1.1", auto: true), "Site.app": cask("site", "2.0.1"),
                     "Current.app": cask("current", "3.1"), "Notes.app": cask("notes", "9.0")]
        let found = AppUpdates.find(index: index, dirs: [apps], caskroom: caskroom)
        let routes = Dictionary(uniqueKeysWithValues: found.map { ($0.name, $0.route) })
        XCTAssertEqual(routes, ["LocalSend": .brew("localsend"), "Chrome": .selfUpdating, "Store": .appStore, "Site": .website])
        XCTAssertEqual(found.first { $0.name == "LocalSend" }?.installed, "1.18.2")
        XCTAssertEqual(found.first { $0.name == "LocalSend" }?.latest, "1.19.1")
    }

    func testReasonPicksBrewsError() {
        let out = "==> Upgrading 1 outdated package:\nlocalsend 1.18.2 -> 1.19.1\nsudo: a terminal is required to read the password\nError: Failure while executing; `/usr/bin/sudo` exited with 1.\n"
        XCTAssertEqual(AppUpdates.reason(out), "Error: Failure while executing; `/usr/bin/sudo` exited with 1.")
        XCTAssertEqual(AppUpdates.reason("Warning: Not upgrading localsend, the latest version is already installed\n"),
                       "Warning: Not upgrading localsend, the latest version is already installed")
    }

    /// After brew replaces an app, the new version must be read, not the one Foundation cached for that path.
    func testVersionIsReadAfterTheAppChanges() throws {
        let apps = root + "/Applications"
        try makeApp(apps, "Chat", id: "com.acme.chat", version: "1.0")
        XCTAssertEqual(AppUpdates.version(at: apps + "/Chat.app"), "1.0")
        _ = Bundle(url: URL(fileURLWithPath: apps + "/Chat.app"))?.infoDictionary
        try makeApp(apps, "Chat", id: "com.acme.chat", version: "2.0")
        XCTAssertEqual(AppUpdates.version(at: apps + "/Chat.app"), "2.0")
    }

    private func makeApp(_ dir: String, _ name: String, id: String, version: String, appStore: Bool = false) throws {
        let contents = "\(dir)/\(name).app/Contents"
        try FileManager.default.createDirectory(atPath: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleName": name]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: contents + "/Info.plist"))
        if appStore { try FileManager.default.createDirectory(atPath: contents + "/_MASReceipt", withIntermediateDirectories: true) }
    }
}
