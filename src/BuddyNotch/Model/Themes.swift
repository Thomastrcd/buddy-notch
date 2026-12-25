import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox
import IOKit.ps
import IOKit.pwr_mgt
import CoreMediaIO
import UniformTypeIdentifiers
import ApplicationServices
import Security
import EventKit
import Foundation
import SQLite3
import QuickLookThumbnailing

/// Colours of the open island, its cards and accents.
struct ThemeTokens {
    var backdrop: [Color]
    var surface: Color
    var stroke: Color
    var accent: Color
    var outlined = false
    /// Liquid Glass: the island and cards use Apple's glass material over the desktop.
    var glass = false
}

enum ThemeID: String, CaseIterable, Identifiable {
    case night, graphite, aurora, ocean, ember, forest, lavender, rose, neon, photo
    case marble, ripple, chrome, sumi, riso, opal, glass
    var id: String { rawValue }
    /// Living scene drawn every frame while the island is open.
    var animated: Bool { [.marble, .ripple, .chrome, .sumi, .riso, .opal].contains(self) }
    var title: String {
        switch self {
        case .night: return "Nuit"
        case .graphite: return "Graphite"
        case .aurora: return "Aurore"
        case .ocean: return "Océan"
        case .ember: return "Braise"
        case .forest: return "Forêt"
        case .lavender: return "Lavande"
        case .rose: return "Rose"
        case .neon: return "Néon"
        case .photo: return "Photo"
        case .marble: return "Marbre"
        case .ripple: return "Ondes"
        case .chrome: return "Chrome"
        case .sumi: return "Sumi"
        case .riso: return "Riso"
        case .opal: return "Opale"
        case .glass: return "Liquid Glass"
        }
    }
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    var tokens: ThemeTokens {
        let soft = Color.white.opacity(0.07), line = Color.white.opacity(0.07)
        switch self {
        case .night:
            return ThemeTokens(backdrop: [.black, .black], surface: soft, stroke: line, accent: .white)
        case .graphite:
            return ThemeTokens(backdrop: [Self.rgb(38, 38, 42), Self.rgb(18, 18, 20)], surface: Color.white.opacity(0.08),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(212, 212, 216))
        case .aurora:
            return ThemeTokens(backdrop: [Self.rgb(10, 70, 66), Self.rgb(52, 26, 92)], surface: Color.white.opacity(0.09),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(94, 234, 212))
        case .ocean:
            return ThemeTokens(backdrop: [Self.rgb(12, 48, 96), Self.rgb(4, 16, 36)], surface: Color.white.opacity(0.08),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(96, 165, 250))
        case .ember:
            return ThemeTokens(backdrop: [Self.rgb(92, 24, 12), Self.rgb(24, 6, 6)], surface: Color.white.opacity(0.08),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(251, 146, 60))
        case .forest:
            return ThemeTokens(backdrop: [Self.rgb(16, 64, 40), Self.rgb(6, 20, 13)], surface: Color.white.opacity(0.08),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(74, 222, 128))
        case .lavender:
            return ThemeTokens(backdrop: [Self.rgb(60, 44, 104), Self.rgb(18, 13, 31)], surface: Color.white.opacity(0.09),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(196, 181, 253))
        case .rose:
            return ThemeTokens(backdrop: [Self.rgb(96, 18, 64), Self.rgb(24, 6, 15)], surface: Color.white.opacity(0.08),
                               stroke: Color.white.opacity(0.1), accent: Self.rgb(244, 114, 182))
        case .neon:
            return ThemeTokens(backdrop: [.black, .black], surface: Color.white.opacity(0.02),
                               stroke: Self.rgb(34, 211, 238).opacity(0.45), accent: Self.rgb(34, 211, 238), outlined: true)
        case .photo:
            return ThemeTokens(backdrop: [.black, .black], surface: Color.black.opacity(0.4),
                               stroke: Color.white.opacity(0.12), accent: .white)
        case .marble:
            return ThemeTokens(backdrop: [Self.rgb(20, 18, 48), Self.rgb(8, 8, 20)], surface: Color.black.opacity(0.28),
                               stroke: Color.white.opacity(0.12), accent: Self.rgb(244, 168, 255))
        case .ripple:
            return ThemeTokens(backdrop: [Self.rgb(8, 40, 92), Self.rgb(2, 12, 34)], surface: Color.white.opacity(0.1),
                               stroke: Color.white.opacity(0.16), accent: Self.rgb(125, 211, 252))
        case .chrome:
            return ThemeTokens(backdrop: [Self.rgb(120, 124, 134), Self.rgb(36, 38, 44)], surface: Color.black.opacity(0.3),
                               stroke: Color.white.opacity(0.22), accent: Self.rgb(236, 240, 248))
        case .sumi:
            return ThemeTokens(backdrop: [Self.rgb(26, 25, 23), Self.rgb(12, 12, 11)], surface: Color.white.opacity(0.05),
                               stroke: Color.white.opacity(0.08), accent: Self.rgb(220, 60, 50))
        case .riso:
            return ThemeTokens(backdrop: [Self.rgb(36, 20, 54), Self.rgb(14, 10, 26)], surface: Color.black.opacity(0.3),
                               stroke: Self.rgb(255, 72, 176).opacity(0.4), accent: Self.rgb(255, 72, 176))
        case .glass:
            return ThemeTokens(backdrop: [.clear, .clear], surface: Color.white.opacity(0.04),
                               stroke: Color.white.opacity(0.22), accent: .white, glass: true)
        case .opal:
            return ThemeTokens(backdrop: [Self.rgb(30, 34, 52), Self.rgb(12, 14, 22)], surface: Color.white.opacity(0.1),
                               stroke: Color.white.opacity(0.16), accent: Self.rgb(186, 230, 253))
        }
    }
}

struct NotchThemeKey: EnvironmentKey { static let defaultValue = ThemeID.night.tokens }
extension EnvironmentValues {
    var notchTheme: ThemeTokens {
        get { self[NotchThemeKey.self] }
        set { self[NotchThemeKey.self] = newValue }
    }
}
