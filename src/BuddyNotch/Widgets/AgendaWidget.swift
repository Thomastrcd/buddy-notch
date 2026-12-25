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

/// Today's agenda: the day and its events (standard / wide), or just the next event (small).
struct AgendaWidget: View {
    @ObservedObject var m: IslandModel
    var style: WidgetStyle = .standard
    var body: some View {
        let today = m.events.filter { Calendar.current.isDateInToday($0.start) || ($0.start < Date() && $0.end > Date()) }
        let pool = today.isEmpty ? m.events : today
        let shown = Array(pool.prefix(2))                  // two rows fit a 112 pt card
        let more = pool.count - shown.count
        Card(width: HomeWidget(.agenda, style).width) {
            if style == .small {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.weekday()).font(.system(size: 10, weight: .bold)).foregroundColor(.red)
                    Text(Self.dayNumber()).font(.system(size: 28, weight: .semibold)).foregroundColor(.white)
                    Spacer(minLength: 0)
                    if let e = m.nextEvent {
                        Text(e.time).font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                        Text(e.title).font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                    } else if let e = today.first {                 // all-day events of today
                        Text(e.allDay ? "Aujourd'hui" : AgendaDetail.time(e)).font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                        Text(e.title).font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                    } else {
                        Text("Rien de prévu").font(.system(size: 10)).foregroundColor(secondary)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Self.weekday()).font(.system(size: 11, weight: .bold)).foregroundColor(.red)
                        Text(Self.dayNumber()).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                        Spacer()
                        if more > 0 {
                            Text("+\(more)").font(.system(size: 10, weight: .bold)).foregroundColor(tertiary)
                        } else if today.isEmpty && !shown.isEmpty {
                            Text("À venir").font(.system(size: 9, weight: .bold)).foregroundColor(tertiary)
                        }
                    }
                    if shown.isEmpty {
                        Spacer(minLength: 0)
                        Text("Rien de prévu").font(.system(size: 11)).foregroundColor(secondary)
                        Spacer(minLength: 0)
                    } else {
                        ForEach(shown) { e in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 20)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(e.title).font(.system(size: 10, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                    Text(today.isEmpty ? AgendaDetail.day(e.start).capitalized + " · " + AgendaDetail.time(e) : AgendaDetail.time(e))
                                        .font(.system(size: 9)).foregroundColor(secondary).lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
    static func weekday() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE"
        return f.string(from: Date()).uppercased()
    }
    static func dayNumber() -> String {
        let f = DateFormatter(); f.dateFormat = "d"; return f.string(from: Date())
    }
}

/// Full agenda page: the next three days.
struct AgendaDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Agenda", systemImage: "calendar").font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                        Spacer()
                        Button { openBundle("com.apple.iCal") } label: {
                            Image(systemName: "arrow.up.forward.app").font(.system(size: 11)).foregroundColor(secondary)
                        }
                        .buttonStyle(.plain).help("Ouvrir Calendrier")
                    }
                    if m.events.isEmpty {
                        Spacer()
                        Text("Rien de prévu ces 3 jours").font(.system(size: 12)).foregroundColor(secondary)
                            .frame(maxWidth: .infinity)
                        Spacer()
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(m.events.enumerated()), id: \.element.id) { i, e in
                                    if i == 0 || !Calendar.current.isDate(e.start, inSameDayAs: m.events[i - 1].start) {
                                        Text(Self.day(e.start)).font(.system(size: 9, weight: .bold)).foregroundColor(tertiary)
                                            .padding(.top, i == 0 ? 0 : 4)
                                    }
                                    HStack(alignment: .top, spacing: 7) {
                                        RoundedRectangle(cornerRadius: 2).fill(e.color).frame(width: 3, height: 26)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(e.title).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                            Text(Self.time(e) + (e.location.isEmpty ? "" : " · " + e.location))
                                                .font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
    }
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "AUJOURD'HUI" }
        if Calendar.current.isDateInTomorrow(d) { return "DEMAIN" }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"
        return f.string(from: d).uppercased()
    }
    static func time(_ e: CalEvent) -> String {
        if e.allDay { return "Toute la journée" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: e.start) + " – " + f.string(from: e.end)
    }
}

// MARK: - Registration

extension HomeCard { static let agenda = HomeCard(rawValue: "agenda") }

extension WidgetSpec {
    static let agenda = WidgetSpec(.agenda, "Agenda", looks: [(.standard, 220), (.small, 112), (.wide, 300)],
        view: { AnyView(AgendaWidget(m: $0, style: $1)) }, detail: { AnyView(AgendaDetail(m: $0)) })
}
