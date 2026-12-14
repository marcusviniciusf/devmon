import XCTest
@testable import DevMon

final class CPUWatchTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let chrome: [(name: String, pids: [pid_t], cpu: Double)] = [("Google Chrome", [10, 11], 240)]

    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testShortSpikeNeverAlerts() {
        var w = CPUWatch()
        XCTAssertTrue(w.update(total: 0.95, procs: [], culprits: chrome, now: at(0)).isEmpty)
        XCTAssertTrue(w.update(total: 0.95, procs: [], culprits: chrome, now: at(20)).isEmpty)
        XCTAssertTrue(w.update(total: 0.40, procs: [], culprits: chrome, now: at(25)).isEmpty)   // dropped: window restarts
        XCTAssertTrue(w.update(total: 0.95, procs: [], culprits: chrome, now: at(40)).isEmpty)
        XCTAssertFalse(w.systemHot)
    }

    func testSustainedLoadAlertsOnceThenCoolsDown() {
        var w = CPUWatch()
        _ = w.update(total: 0.9, procs: [], culprits: chrome, now: at(0))
        let a = w.update(total: 0.9, procs: [], culprits: chrome, now: at(30))
        XCTAssertEqual(a.map(\.kind), [.system])
        XCTAssertEqual(a.first?.culprit, "Google Chrome")
        XCTAssertEqual(a.first?.since, 30)
        XCTAssertTrue(w.systemHot)
        XCTAssertTrue(w.update(total: 0.9, procs: [], culprits: chrome, now: at(300)).isEmpty)       // cooldown
        XCTAssertEqual(w.update(total: 0.9, procs: [], culprits: chrome, now: at(631)).count, 1)     // 10 min later
    }

    func testStuckProcessAlertsAfterWindowAndRestartsWhenItCalmsDown() {
        var w = CPUWatch()
        let hot = CPUWatch.Sample(pid: 42, name: "node", start: t0, cpu: 100)
        let calm = CPUWatch.Sample(pid: 42, name: "node", start: t0, cpu: 5)
        _ = w.update(total: 0.2, procs: [hot], culprits: [], now: at(0))
        XCTAssertTrue(w.update(total: 0.2, procs: [hot], culprits: [], now: at(170)).isEmpty)
        _ = w.update(total: 0.2, procs: [calm], culprits: [], now: at(175))
        XCTAssertTrue(w.update(total: 0.2, procs: [hot], culprits: [], now: at(200)).isEmpty)      // window restarted
        let a = w.update(total: 0.2, procs: [hot], culprits: [], now: at(380))
        XCTAssertEqual(a.map(\.kind), [.stuck])
        XCTAssertEqual(a.first?.pids, [42])
    }

    func testStuckProcessAlreadyBlamedBySystemAlertIsNotSentTwice() {
        var w = CPUWatch()
        w.settings.processFor = 30
        let hot = CPUWatch.Sample(pid: 10, name: "Google Chrome", start: t0, cpu: 240)
        _ = w.update(total: 0.9, procs: [hot], culprits: chrome, now: at(0))
        XCTAssertEqual(w.update(total: 0.9, procs: [hot], culprits: chrome, now: at(30)).map(\.kind), [.system])
        XCTAssertTrue(w.update(total: 0.9, procs: [hot], culprits: chrome, now: at(60)).isEmpty)     // both cooling down
    }

    func testShortDurationsReadAsSeconds() {
        XCTAssertEqual(Store.short(45), "45s")
        XCTAssertEqual(Store.short(180), "3min")
    }
}
