import SwiftUI
import AppKit

/// What each AI tool cost today and this month, or how much of its quota is used. Data comes from the AI Usage
/// app's `ai-usage` script; budgets and history stay in that app, which the arrow opens.
struct AISpendCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    @State private var expanded: String? = UserDefaults.standard.string(forKey: "expandAITool")

    var body: some View {
        if let r = store.aiSpend {
            Card(padding: 10) {
                HStack(spacing: 6 * zoom) {
                    Text(L("AI spend")).foregroundStyle(t.muted)
                    Spacer()
                    (Text(AISpend.dollars(r.today)).foregroundStyle(r.overBudget ? t.danger : t.text)
                     + Text(" " + L("today") + " · " + AISpend.dollars(r.month) + " " + L("this month")).foregroundStyle(t.muted))
                        .font(.system(size: 11 * zoom)).monospacedDigit()
                    if let app = AISpend.appPath() {
                        Button { NSWorkspace.shared.open(URL(fileURLWithPath: app)) } label: {
                            Image(systemName: "arrow.up.forward.app")
                        }
                        .buttonStyle(.plain).foregroundStyle(t.muted).help(L("Open AI Usage"))
                    }
                }
                .padding(.bottom, 4 * zoom)
                if let budget = r.dailyBudget {
                    Bar(fraction: r.today / budget, color: r.overBudget ? t.danger : r.today / budget >= 0.8 ? t.warn : t.ok)
                        .help(L("%@ of the %@ daily budget", AISpend.dollars(r.today), AISpend.dollars(budget)))
                        .padding(.bottom, 4 * zoom)
                }
                ForEach(r.tools) { row($0) }
            }
        }
    }

    private func row(_ tool: AITool) -> some View {
        let open = expanded == tool.id
        let details = !(tool.chats ?? []).isEmpty || !(tool.quotas ?? []).isEmpty
        return VStack(alignment: .leading, spacing: 2 * zoom) {
            Button { if details { expanded = open ? nil : tool.id } } label: {
                HStack(spacing: 6 * zoom) {
                    Image(systemName: "chevron.right").font(.system(size: 8 * zoom, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(t.muted)
                        .opacity(details ? 1 : 0)
                    Text(tool.name).lineLimit(1)
                    Spacer(minLength: 4 * zoom)
                    value(tool)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? L("expanded") : L("collapsed"))
            if let q = tool.topQuota, tool.error == nil {
                Bar(fraction: q.usedPercent / 100, color: q.usedPercent >= 90 ? t.danger : q.usedPercent >= 70 ? t.warn : t.ok)
                    .padding(.leading, 14 * zoom)
            }
            if let err = tool.error {
                Text(err).font(.system(size: 10 * zoom)).foregroundStyle(t.warn).lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 14 * zoom).help(err)
            }
            if open { detail(tool) }
        }
        .padding(.vertical, 2 * zoom)
    }

    @ViewBuilder private func value(_ tool: AITool) -> some View {
        if tool.error != nil {
            Text("—").foregroundStyle(t.muted)
        } else if tool.isQuota {
            Text((tool.quotas ?? []).map { "\($0.displayLabel) \(Int($0.usedPercent.rounded()))%" }.joined(separator: " · "))
                .font(.system(size: 11 * zoom)).foregroundStyle(t.muted).monospacedDigit().lineLimit(1)
        } else {
            (Text(AISpend.dollars(tool.today ?? 0)).foregroundStyle(tool.overBudget ? t.danger : t.text)
             + Text(" · " + AISpend.dollars(tool.month ?? 0)).foregroundStyle(t.muted))
                .font(.system(size: 11 * zoom)).monospacedDigit()
        }
    }

    /// Cost tools: the priciest chats used today (their whole cost, as the script reports). Quota tools: when each window resets.
    private func detail(_ tool: AITool) -> some View {
        VStack(alignment: .leading, spacing: 2 * zoom) {
            ForEach(Array((tool.chats ?? []).prefix(3).enumerated()), id: \.offset) { _, c in
                HStack(spacing: 6 * zoom) {
                    Text(c.name).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4 * zoom)
                    Text(AISpend.dollars(c.cost)).monospacedDigit()
                }
            }
            ForEach(tool.quotas ?? []) { q in
                HStack(spacing: 6 * zoom) {
                    Text(q.displayLabel)
                    Spacer(minLength: 4 * zoom)
                    if let at = q.resetsAt {
                        Text(L("resets in %@", Format.duration(max(0, at - Date().timeIntervalSince1970))))
                    }
                }
            }
        }
        .font(.system(size: 10 * zoom)).foregroundStyle(t.muted)
        .padding(.leading, 14 * zoom)
    }
}
