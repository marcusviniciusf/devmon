import XCTest
@testable import DevMon

final class AISpendTests: XCTestCase {
    /// The shape `ai-usage` prints, trimmed: integer zeros, fields DevMon ignores, a failed tool, a per-tool budget.
    let sample = """
    {"updatedAt": "2026-12-10T15:27:53-03:00", "budget": 60.0, "globalBudget": {"amount": 60.0, "period": "daily"},
     "indicator": {"mode": "pinned", "toolId": null, "toolIds": ["claude"]},
     "availableTools": [{"id": "codex", "name": "Codex", "enabled": true}],
     "tools": [
      {"id": "codex", "name": "Codex", "error": null, "mode": "quota", "budget": null, "today": 0, "week": 0, "month": 0,
       "daily": [], "models": [], "scope": "account",
       "quotas": [{"id": "codex-primary", "label": "5 horas", "usedPercent": 45, "resetsAt": 1796928241, "windowMins": 300},
                  {"id": "codex-secondary", "label": "Semanal", "usedPercent": 6, "resetsAt": 1797516416, "windowMins": 10080}]},
      {"id": "cursor", "name": "Cursor", "error": "Not signed in", "mode": "cost", "today": 0, "week": 0, "month": 0,
       "monthLabel": "", "daily": [], "models": []},
      {"id": "claude", "name": "Claude Code", "error": null, "mode": "cost",
       "budget": {"amount": 30, "period": "daily"}, "today": 33.0934, "week": 163.8635, "month": 386.2061,
       "models": [{"name": "claude-opus-5-5", "cost": 31.9813}], "rate": 20.8665,
       "chats": [{"name": "Fix dead alerts", "cost": 66.7616, "model": "claude-opus-5-5"}]},
      {"id": "opencode", "name": "OpenCode", "error": null, "mode": "cost", "budget": null,
       "today": 8.3265, "week": 30.8273, "month": 66.5227, "chats": []}]}
    """

    func testDecodesTheScriptsReport() throws {
        let r = try XCTUnwrap(AISpend.decode(sample))
        XCTAssertEqual(r.tools.map(\.id), ["codex", "cursor", "claude", "opencode"])
        XCTAssertEqual(r.tools[0].topQuota?.label, "5 horas")
        XCTAssertEqual(r.tools[1].error, "Not signed in")
        XCTAssertEqual(r.tools[2].chats?.first?.cost, 66.7616)
    }

    func testTotalsLeaveQuotaToolsOut() throws {
        let r = try XCTUnwrap(AISpend.decode(sample))
        XCTAssertEqual(r.today, 33.0934 + 8.3265, accuracy: 0.0001)
        XCTAssertEqual(r.month, 386.2061 + 66.5227, accuracy: 0.0001)
        XCTAssertEqual(r.dailyBudget, 60)
        XCTAssertFalse(r.overBudget)
    }

    func testPerToolBudgetFollowsItsPeriod() throws {
        let r = try XCTUnwrap(AISpend.decode(sample))
        XCTAssertTrue(r.tools[2].overBudget)    // $33.09 today against a $30 daily budget
        XCTAssertFalse(r.tools[3].overBudget)   // no budget
    }

    func testNoBudgetWhenAmountIsMissingOrZero() throws {
        let r = try XCTUnwrap(AISpend.decode(#"{"globalBudget": null, "tools": []}"#))
        XCTAssertNil(r.dailyBudget)
        XCTAssertFalse(r.overBudget)
    }

    func testBadOutputGivesNoReport() {
        XCTAssertNil(AISpend.decode(""))
        XCTAssertNil(AISpend.decode("Traceback (most recent call last):"))
    }

    func testPrefersTheOverrideThenTheAppsCopy() {
        let home = "/Users/x"
        let app = home + "/Applications/AI Usage.app/Contents/Resources/ai-usage"
        let cli = home + "/.local/bin/ai-usage"
        XCTAssertEqual(AISpend.locate(env: [:], home: home, exists: { [app, cli].contains($0) }), app)
        XCTAssertEqual(AISpend.locate(env: [:], home: home, exists: { $0 == cli }), cli)
        XCTAssertEqual(AISpend.locate(env: ["DEVMON_AI_USAGE": "/tmp/s"], home: home, exists: { _ in true }), "/tmp/s")
        XCTAssertNil(AISpend.locate(env: [:], home: home, exists: { _ in false }))
    }

    func testQuotaLabelsFollowDevMonsLanguageNotTheScripts() throws {
        let quotas = try XCTUnwrap(AISpend.decode(sample)?.tools.first { $0.id == "codex" }?.quotas)
        XCTAssertEqual(quotas.map(\.displayLabel), ["5h", "Weekly"])
        let named = AITool.Quota(id: "x", label: "GPT-5 · 5 horas", usedPercent: 1, resetsAt: nil, windowMins: 300)
        XCTAssertEqual(named.displayLabel, "GPT-5 · 5h")
        let unknown = AITool.Quota(id: "x", label: "primary", usedPercent: 1, resetsAt: nil, windowMins: nil)
        XCTAssertEqual(unknown.displayLabel, "primary")
    }

    func testDollars() {
        // The decimal mark follows the UI language ("$4,20" in Portuguese).
        XCTAssertEqual(AISpend.dollars(4.2).replacingOccurrences(of: ",", with: "."), "$4.20")
        XCTAssertEqual(AISpend.dollars(386.2061), "$386")
    }
}

/// Runs the installed `ai-usage` script for real. Opt-in: it reads local logs and calls the Cursor dashboard.
final class AISpendLiveTests: XCTestCase {
    func testInstalledScriptDecodes() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEVMON_AI_USAGE_TEST"] == "1", "set DEVMON_AI_USAGE_TEST=1")
        let script = try XCTUnwrap(AISpend.locate(), "no ai-usage script installed")
        let report = try XCTUnwrap(AISpend.collect(script: script))
        XCTAssertFalse(report.tools.isEmpty)
        print("ai-usage:", script, report.tools.map { "\($0.id) today=\($0.today ?? 0) month=\($0.month ?? 0) error=\($0.error ?? "-")" })
    }
}
