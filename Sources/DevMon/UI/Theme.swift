import SwiftUI

enum ThemeID: String, CaseIterable, Identifiable {
    case sistema, grafite, meiaNoite, oled, musgo, claro
    var id: String { rawValue }
    var label: String {
        switch self {
        case .sistema: L("Automatic")
        case .grafite: L("Graphite")
        case .meiaNoite: L("Midnight")
        case .oled: "OLED"
        case .musgo: L("Moss")
        case .claro: L("Light")
        }
    }
}

struct Theme {
    let bg, card, line, text, muted, accent, ok, warn, danger: Color
    let isDark: Bool

    static func resolve(_ id: ThemeID, systemDark: Bool) -> Theme {
        switch id {
        case .sistema: return systemDark ? grafite : claro
        case .grafite: return grafite
        case .meiaNoite: return meiaNoite
        case .oled: return oled
        case .musgo: return musgo
        case .claro: return claro
        }
    }

    static let grafite = Theme(bg: .hex(0x1C1C1E), card: .hex(0x2A2A2D), line: .white.opacity(0.08), text: .hex(0xF5F5F7),
                               muted: .hex(0x8E8E93), accent: .hex(0x0A84FF), ok: .hex(0x30D158), warn: .hex(0xFFD60A),
                               danger: .hex(0xFF453A), isDark: true)
    static let meiaNoite = Theme(bg: .hex(0x0E1220), card: .hex(0x181E30), line: .white.opacity(0.07), text: .hex(0xE6EAF2),
                                 muted: .hex(0x7C869C), accent: .hex(0x7F77DD), ok: .hex(0x5DCAA5), warn: .hex(0xEF9F27),
                                 danger: .hex(0xF0997B), isDark: true)
    static let oled = Theme(bg: .hex(0x000000), card: .hex(0x111113), line: .white.opacity(0.09), text: .white,
                            muted: .hex(0x7A7A7F), accent: .hex(0xFF9F0A), ok: .hex(0x30D158), warn: .hex(0xFFD60A),
                            danger: .hex(0xFF453A), isDark: true)
    static let musgo = Theme(bg: .hex(0x141A17), card: .hex(0x1F2723), line: .white.opacity(0.07), text: .hex(0xE8EFEA),
                             muted: .hex(0x86948C), accent: .hex(0x5DCAA5), ok: .hex(0x97C459), warn: .hex(0xEF9F27),
                             danger: .hex(0xF09595), isDark: true)
    static let claro = Theme(bg: .white, card: .hex(0xF2F2F7), line: .black.opacity(0.08), text: .hex(0x1C1C1E),
                             muted: .hex(0x6E6E73), accent: .hex(0x0A6CD6), ok: .hex(0x1F8F3A), warn: .hex(0xB07A00),
                             danger: .hex(0xD70015), isDark: false)

    /// Green / yellow / red by threshold.
    func level(_ fraction: Double, warn w: Double = 0.7, danger d: Double = 0.85) -> Color {
        fraction >= d ? danger : fraction >= w ? warn : ok
    }
}

extension Color {
    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.grafite }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Text size. Scales fonts, spacing and frames together so the layout keeps its proportions.
enum TextSize: String, CaseIterable, Identifiable {
    case small, standard, large, xlarge
    var id: String { rawValue }
    var factor: CGFloat {
        switch self {
        case .small: 0.9
        case .standard: 1
        case .large: 1.15
        case .xlarge: 1.3
        }
    }
    var label: String {
        switch self {
        case .small: L("Small")
        case .standard: L("Default")
        case .large: L("Large")
        case .xlarge: L("Extra large")
        }
    }
}

private struct ZoomKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var zoom: CGFloat {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}
