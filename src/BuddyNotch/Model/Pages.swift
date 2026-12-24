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

/// A home screen: its own widgets, name and icon (like iPhone pages).
struct HomePage: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var symbol: String
    var widgets: [String]           // HomeWidget ids
    var theme: String? = nil        // ThemeID raw value; nil = default theme
    static let symbols = ["house.fill", "heart.fill", "figure.run", "fork.knife", "chevron.left.forwardslash.chevron.right",
                          "briefcase.fill", "music.note", "sun.max.fill", "moon.fill", "star.fill", "bolt.fill", "book.fill"]
    static let templates: [HomePage] = [
        HomePage(name: "Page", symbol: "star.fill", widgets: []),
        HomePage(name: "Santé", symbol: "heart.fill", widgets: ["yazio", "hevy", "yazio.small"]),
        HomePage(name: "Dev", symbol: "chevron.left.forwardslash.chevron.right", widgets: ["agents.wide", "github", "pomodoro.ring"]),
        HomePage(name: "Focus", symbol: "moon.fill", widgets: ["pomodoro", "reminders", "note.postit"]),
    ]
}

/// Several looks per widget, like system widgets.
enum WidgetStyle: String, CaseIterable {
    case standard, small, wide, art, ring, count, weather, agenda, postit
    var title: String {
        switch self {
        case .standard: return "Standard"
        case .small: return "Mini"
        case .wide: return "Large"
        case .art: return "Pochette"
        case .ring: return "Anneau"
        case .count: return "Compteur"
        case .weather: return "Météo"
        case .agenda: return "Agenda"
        case .postit: return "Post-it"
        }
    }
}

/// One widget on the home row: a card and its look. Stored as "card" or "card.style".
struct HomeWidget: Hashable, Identifiable {
    let card: HomeCard
    let style: WidgetStyle
    var id: String { style == .standard ? card.rawValue : "\(card.rawValue).\(style.rawValue)" }
    init(_ card: HomeCard, _ style: WidgetStyle = .standard) { self.card = card; self.style = style }
    init?(id: String) {
        let p = id.split(separator: ".").map(String.init)
        guard let c = p.first.map(HomeCard.init(rawValue:)), c.spec != nil else { return nil }
        let st = p.count > 1 ? WidgetStyle(rawValue: p[1]) ?? .standard : .standard
        guard c.styles.contains(st) else { return nil }
        card = c; style = st
    }
    var width: CGFloat { card.spec?.width(style) ?? 150 }
    var title: String { style == .standard ? card.title : "\(card.title) · \(style.title)" }
    /// Next look of the same widget (editor "change style" button).
    var next: HomeWidget {
        let st = card.styles
        let i = st.firstIndex(of: style) ?? 0
        return HomeWidget(card, st[(i + 1) % st.count])
    }
}

/// A kind of widget, by its stored id. Each widget file declares its own (`extension HomeCard`)
/// and its `WidgetSpec`; `WidgetRegistry` lists them.
struct HomeCard: RawRepresentable, Hashable, Identifiable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    var id: String { rawValue }
    var spec: WidgetSpec? { WidgetRegistry.spec(self) }
    var styles: [WidgetStyle] { spec?.looks.map(\.style) ?? [.standard] }
    var title: String { spec?.title ?? rawValue }
    var width: CGFloat { spec?.width(.standard) ?? 150 }
    func styleTitle(_ s: WidgetStyle) -> String { s.title }
}

enum HomeBackground: String, CaseIterable {
    case none, aurora, ocean, ember, graphite, photo
    var title: String {
        switch self {
        case .none: return "Aucun"
        case .aurora: return "Aurore"
        case .ocean: return "Océan"
        case .ember: return "Braise"
        case .graphite: return "Graphite"
        case .photo: return "Photo…"
        }
    }
    var colors: [Color] {
        switch self {
        case .aurora: return [Color(red: 0.1, green: 0.6, blue: 0.55), Color(red: 0.45, green: 0.2, blue: 0.7)]
        case .ocean: return [Color(red: 0.05, green: 0.3, blue: 0.75), Color(red: 0.0, green: 0.6, blue: 0.75)]
        case .ember: return [Color(red: 0.9, green: 0.45, blue: 0.1), Color(red: 0.6, green: 0.1, blue: 0.2)]
        case .graphite: return [Color.white.opacity(0.25), Color.white.opacity(0.05)]
        default: return [.clear, .clear]
        }
    }
}
