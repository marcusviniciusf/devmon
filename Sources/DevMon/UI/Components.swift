import SwiftUI

struct Card<Content: View>: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0 * zoom) { content }
            .padding(padding * zoom)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.card, in: RoundedRectangle(cornerRadius: 12 * zoom, style: .continuous))
    }
}

struct Bar: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(t.line)
                Capsule().fill(color).frame(width: g.size.width * max(0, min(1, fraction)))
            }
        }
        .frame(height: 2 * zoom)
    }
}

struct Segmented<T: Hashable>: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    let options: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 2 * zoom) {
            ForEach(options.indices, id: \.self) { i in
                let opt = options[i]
                Text(opt.1)
                    .font(.system(size: 11 * zoom))
                    .padding(.horizontal, 7 * zoom).padding(.vertical, 2 * zoom)
                    .foregroundStyle(selection == opt.0 ? t.text : t.muted)
                    .background(selection == opt.0 ? t.line : .clear, in: RoundedRectangle(cornerRadius: 6 * zoom))
                    .contentShape(Rectangle())
                    .onTapGesture { selection = opt.0 }
            }
        }
    }
}

struct Pill: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    let label: String
    var destructive = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11 * zoom))
                .lineLimit(1)
                .padding(.horizontal, 8 * zoom).padding(.vertical, 3 * zoom)
                .foregroundStyle(destructive ? Color.white : t.text)
                .background(destructive ? t.danger : t.line, in: RoundedRectangle(cornerRadius: 6 * zoom))
        }
        .buttonStyle(.plain)
    }
}

/// A row with a hover-revealed close button that asks Cancelar / Encerrar / Forçar inline.
struct KillableRow<Label: View>: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    let confirmText: String
    let onKill: (_ force: Bool) -> Void
    @ViewBuilder var label: Label
    @State private var confirming = false
    @State private var hover = false

    var body: some View {
        Group {
            if confirming {
                HStack {
                    Text(confirmText).font(.system(size: 12 * zoom)).foregroundStyle(t.text).lineLimit(1)
                    Spacer()
                    Pill(label: L("Cancel")) { confirming = false }
                    Pill(label: L("Quit")) { confirming = false; onKill(false) }
                    Pill(label: L("Force"), destructive: true) { confirming = false; onKill(true) }
                }
                .padding(.vertical, 4 * zoom)
            } else {
                HStack(spacing: 8 * zoom) {
                    label
                    Button { confirming = true } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10 * zoom, weight: .semibold))
                            .foregroundStyle(t.danger)
                            .opacity(hover ? 1 : 0)   // shown on row hover only, keeps the list calm
                            .frame(width: 16 * zoom, height: 16 * zoom)
                    }
                    .buttonStyle(.plain)
                    .help(L("Quit"))
                }
                .padding(.vertical, 4 * zoom)
                .onHover { hover = $0 }
            }
        }
    }
}

private struct RowHoveredKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False while the enclosing row (see `revealsActionsOnHover`) is not under the pointer.
    var rowHovered: Bool {
        get { self[RowHoveredKey.self] }
        set { self[RowHoveredKey.self] = newValue }
    }
}

private struct RevealActionsOnHover: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content.environment(\.rowHovered, hover).onHover { hover = $0 }
    }
}

extension View {
    /// Hides the row's `ConfirmPill`s until the pointer is over the row.
    func revealsActionsOnHover() -> some View { modifier(RevealActionsOnHover()) }
}

/// Two-step button: first click arms it, second click runs.
struct ConfirmPill: View {
    @Environment(\.zoom) private var zoom
    @Environment(\.rowHovered) private var rowHovered
    let label: String
    let action: () -> Void
    @State private var armed = false
    var body: some View {
        Pill(label: armed ? L("Confirm") : label, destructive: armed) {
            if armed { armed = false; action() } else {
                armed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { armed = false }
            }
        }
        .opacity(rowHovered || armed ? 1 : 0)
    }
}

/// One of the four numbers at the top of the popover. A click jumps to where that number is explained.
struct MetricTile: View {
    enum Footer {
        case spark([Double], Color)
        case bar(Double, Color)
        case caption(String)
    }
    @Environment(\.zoom) private var zoom
    @Environment(\.theme) private var t
    let label: String
    let value: String
    let color: Color
    let footer: Footer
    let help: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3 * zoom) {
                Text(label.uppercased()).font(.system(size: 9.5 * zoom, weight: .medium)).kerning(0.4 * zoom)
                    .foregroundStyle(t.muted).lineLimit(1)
                Text(value).font(.system(size: 17 * zoom, weight: .semibold).monospacedDigit())
                    .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
                Group {
                    switch footer {
                    case .spark(let values, let c):
                        Sparkline(values: values).stroke(c, style: StrokeStyle(lineWidth: 1.4 * zoom, lineCap: .round, lineJoin: .round))
                    case .bar(let f, let c):
                        Bar(fraction: f, color: c).frame(height: 3 * zoom).clipShape(Capsule())
                            .frame(maxHeight: .infinity, alignment: .center)
                    case .caption(let text):
                        Text(text).font(.system(size: 9.5 * zoom)).foregroundStyle(t.muted).lineLimit(1)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                }
                .frame(height: 14 * zoom)
            }
            .padding(.horizontal, 8 * zoom).padding(.vertical, 7 * zoom)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(t.card, in: RoundedRectangle(cornerRadius: 10 * zoom, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help ?? "")
    }
}

/// A line through recent values. Scales to their own range (at least 10 points wide) so small swings stay visible.
struct Sparkline: Shape {
    let values: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else {
            p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            return p
        }
        let lo = values.min()!, hi = values.max()!
        let span = max(0.1, hi - lo)
        let base = max(0, min(lo - (span - (hi - lo)) / 2, 1 - span))
        for (i, v) in values.enumerated() {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(values.count - 1)
            let y = r.maxY - r.height * CGFloat((v - base) / span)
            i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
        }
        return p
    }
}
