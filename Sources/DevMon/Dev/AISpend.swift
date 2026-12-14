import Foundation

/// What the AI tools cost today and this month, read from the `ai-usage` script that powers the AI Usage menu bar app.
/// DevMon does no pricing of its own: the script reads each tool's logs, databases and dashboards and prints JSON.
struct AISpendReport: Decodable, Equatable {
    struct Budget: Decodable, Equatable {
        let amount: Double?
        let period: String?   // "daily" or "monthly"
    }

    let updatedAt: String?
    let globalBudget: Budget?
    let tools: [AITool]

    /// Tools priced in dollars; quota tools (Codex) report percentages instead.
    var costTools: [AITool] { tools.filter { !$0.isQuota } }
    var today: Double { costTools.reduce(0) { $0 + ($1.today ?? 0) } }
    var month: Double { costTools.reduce(0) { $0 + ($1.month ?? 0) } }
    /// The global budget is always daily in the script; nil when none is set.
    var dailyBudget: Double? {
        guard let a = globalBudget?.amount, a > 0 else { return nil }
        return a
    }
    var overBudget: Bool { dailyBudget.map { today > $0 } ?? false }
}

struct AITool: Decodable, Identifiable, Equatable {
    struct Quota: Decodable, Equatable, Identifiable {
        let id: String
        let label: String
        let usedPercent: Double
        let resetsAt: Double?   // epoch seconds
        let windowMins: Int?

        /// The script writes Portuguese labels ("5 horas", "Semanal"); rebuild them from the window length
        /// so they follow DevMon's language. A multi-bucket prefix ("GPT-5 · 5 horas") is kept.
        var displayLabel: String {
            guard let mins = windowMins, mins > 0 else { return label }
            let window = mins == 10080 ? L("Weekly") : mins % 60 == 0 ? L("%ldh", mins / 60) : L("%ld min", mins)
            let parts = label.components(separatedBy: " · ")
            return parts.count > 1 ? parts.dropLast().joined(separator: " · ") + " · " + window : window
        }
    }
    struct Chat: Decodable, Equatable {
        let name: String
        let cost: Double
        let model: String?
    }
    struct Model: Decodable, Equatable {
        let name: String
        let cost: Double
    }

    let id: String
    let name: String
    let error: String?
    let mode: String?
    let budget: AISpendReport.Budget?
    let today: Double?
    let month: Double?
    let quotas: [Quota]?
    let chats: [Chat]?
    let models: [Model]?

    var isQuota: Bool { mode == "quota" }
    /// The fullest quota window, which is the one that stops work first.
    var topQuota: Quota? { quotas?.max { $0.usedPercent < $1.usedPercent } }
    var overBudget: Bool {
        guard let b = budget, let amount = b.amount, amount > 0 else { return false }
        return (b.period == "monthly" ? month ?? 0 : today ?? 0) > amount
    }
}

enum AISpend {
    /// The copy bundled in the app is the one the app keeps current; ~/.local/bin is the older CLI install.
    static func locate(env: [String: String] = ProcessInfo.processInfo.environment,
                       home: String = NSHomeDirectory(),
                       exists: (String) -> Bool = { FileManager.default.isReadableFile(atPath: $0) }) -> String? {
        if let p = env["DEVMON_AI_USAGE"], exists(p) { return p }
        let bundled = "AI Usage.app/Contents/Resources/ai-usage"
        return [home + "/Applications/" + bundled, "/Applications/" + bundled, home + "/.local/bin/ai-usage"].first(where: exists)
    }

    /// The AI Usage app, to open from the card for budgets and history.
    static func appPath(home: String = NSHomeDirectory()) -> String? {
        [home + "/Applications/AI Usage.app", "/Applications/AI Usage.app"].first { FileManager.default.fileExists(atPath: $0) }
    }

    /// A GUI app's PATH is /usr/bin:/bin, so `env python3` would always pick the system stub; prefer Homebrew's.
    private static var python: String {
        ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
            .first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
    }

    /// Runs the script and decodes its report. Blocks for 1-2s (longer when a dashboard is slow); call off the main thread.
    static func collect(script: String) -> AISpendReport? {
        decode(Shell.run(python, [script], timeout: 60))
    }

    static func decode(_ json: String) -> AISpendReport? {
        guard let data = json.data(using: .utf8), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(AISpendReport.self, from: data)
    }

    /// "$4.20" under $100, "$386" above: the card has room for two amounts per row.
    static func dollars(_ v: Double) -> String {
        v >= 100 ? "$" + String(format: "%.0f", locale: L10n.locale, v)
                 : "$" + String(format: "%.2f", locale: L10n.locale, v)
    }
}
