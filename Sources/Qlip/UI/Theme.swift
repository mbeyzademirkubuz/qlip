import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

// Panel temasi: arka plan bulaniklik malzemesi + renk paleti.
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let appearance: NSAppearance.Name?
    let material: NSVisualEffectView.Material
    let background: Color
    let backgroundOpacity: Double
    let surface: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let border: Color

    static func == (lhs: Theme, rhs: Theme) -> Bool { lhs.id == rhs.id }

    /// Vurgu renginin ustundeki yazi rengi (acik vurgularda koyu).
    var onAccent: Color {
        switch id {
        case "graphite": return Color(hex: 0x1F1606)
        case "nord": return Color(hex: 0x242933)
        case "mocha": return Color(hex: 0x1E1E2E)
        case "rose": return Color(hex: 0x191724)
        default: return .white
        }
    }

    var selection: Color { accent.opacity(0.20) }
    var hover: Color { text.opacity(0.06) }
    var colorScheme: ColorScheme? {
        switch appearance {
        case .some(.darkAqua): return .dark
        case .some(.aqua): return .light
        default: return nil
        }
    }
    var nsAppearance: NSAppearance? { appearance.flatMap { NSAppearance(named: $0) } }

    static let system = Theme(
        id: "system", name: "Sistem", appearance: nil, material: .popover,
        background: Color(nsColor: .windowBackgroundColor), backgroundOpacity: 0.35,
        surface: Color.primary.opacity(0.05), text: .primary, secondary: .secondary,
        accent: .accentColor, border: Color.primary.opacity(0.10))

    static let graphite = Theme(
        id: "graphite", name: "Grafit", appearance: .darkAqua, material: .hudWindow,
        background: Color(hex: 0x16171B), backgroundOpacity: 0.80,
        surface: Color(hex: 0xFFFFFF, alpha: 0.05), text: Color(hex: 0xECEDEF), secondary: Color(hex: 0x9A9DA6),
        accent: Color(hex: 0xF5A524), border: Color(hex: 0xFFFFFF, alpha: 0.09))

    static let paper = Theme(
        id: "paper", name: "Kâğıt", appearance: .aqua, material: .sheet,
        background: Color(hex: 0xFBF8F1), backgroundOpacity: 0.92,
        surface: Color(hex: 0x3B2F1E, alpha: 0.05), text: Color(hex: 0x2B2722), secondary: Color(hex: 0x837A6E),
        accent: Color(hex: 0xC2410C), border: Color(hex: 0x3B2F1E, alpha: 0.12))

    static let nord = Theme(
        id: "nord", name: "Nord", appearance: .darkAqua, material: .hudWindow,
        background: Color(hex: 0x2E3440), backgroundOpacity: 0.90,
        surface: Color(hex: 0x3B4252, alpha: 0.75), text: Color(hex: 0xECEFF4), secondary: Color(hex: 0xA5AFC2),
        accent: Color(hex: 0x88C0D0), border: Color(hex: 0x4C566A, alpha: 0.8))

    static let mocha = Theme(
        id: "mocha", name: "Mocha", appearance: .darkAqua, material: .hudWindow,
        background: Color(hex: 0x1E1E2E), backgroundOpacity: 0.90,
        surface: Color(hex: 0x313244, alpha: 0.70), text: Color(hex: 0xCDD6F4), secondary: Color(hex: 0xA6ADC8),
        accent: Color(hex: 0xCBA6F7), border: Color(hex: 0x45475A, alpha: 0.9))

    static let solarized = Theme(
        id: "solarized", name: "Solarized", appearance: .aqua, material: .sheet,
        background: Color(hex: 0xFDF6E3), backgroundOpacity: 0.94,
        surface: Color(hex: 0xEEE8D5, alpha: 0.9), text: Color(hex: 0x073642), secondary: Color(hex: 0x657B83),
        accent: Color(hex: 0x268BD2), border: Color(hex: 0x93A1A1, alpha: 0.45))

    static let rose = Theme(
        id: "rose", name: "Gül", appearance: .darkAqua, material: .hudWindow,
        background: Color(hex: 0x191724), backgroundOpacity: 0.90,
        surface: Color(hex: 0x26233A, alpha: 0.75), text: Color(hex: 0xE0DEF4), secondary: Color(hex: 0x908CAA),
        accent: Color(hex: 0xEBBCBA), border: Color(hex: 0x403D52, alpha: 0.9))

    static let all: [Theme] = [.system, .graphite, .paper, .nord, .mocha, .solarized, .rose]

    static func by(id: String) -> Theme { all.first { $0.id == id } ?? .system }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: Theme = .system
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
