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

struct InfoDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let w = m.weather
        HStack(alignment: .top, spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.place.isEmpty ? "Météo" : w.place).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                            Text(w.temp.isEmpty ? m.temperature : w.temp).font(.system(size: 34, weight: .semibold)).foregroundColor(.white)
                            Text(w.desc).font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 30))
                    }
                    if !w.feels.isEmpty {
                        HStack(spacing: 10) {
                            Label("Ressenti \(w.feels)", systemImage: "thermometer.medium")
                            Label(w.humidity, systemImage: "humidity")
                            Label(w.wind, systemImage: "wind")
                        }
                        .font(.system(size: 10)).foregroundColor(secondary)
                    }
                    HStack(spacing: 0) {
                        ForEach(w.hours) { h in
                            VStack(spacing: 3) {
                                Text(h.label).font(.system(size: 9, weight: .medium)).foregroundColor(tertiary)
                                Image(systemName: h.symbol).symbolRenderingMode(.multicolor).font(.system(size: 13))
                                Text(h.temp).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(w.days) { d in
                            HStack(spacing: 3) {
                                Text(d.label).foregroundColor(secondary)
                                Image(systemName: d.symbol).symbolRenderingMode(.multicolor)
                                Text("\(d.min) / \(d.max)").foregroundColor(.white)
                            }
                            .font(.system(size: 10, weight: .medium))
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .onTapGesture(count: 2) { openBundle("com.apple.weather") }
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

/// Standard look of the widget.
struct InfoCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 140) {
            VStack(alignment: .leading, spacing: 8) {
                Button { m.detail = .info } label: {
                    HStack(spacing: 6) {
                        Image(systemName: m.weatherSymbol).symbolRenderingMode(.multicolor).font(.system(size: 18))
                        Text(m.temperature).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Plus de détails")
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                Button { m.detail = .info } label: {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                    if let e = m.nextEvent {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.time).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                            Text(e.title).font(.system(size: 11)).foregroundColor(secondary).lineLimit(2)
                        }
                    } else {
                        Text("Rien de prévu").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Plus de détails")
            }
        }
    }

}


// MARK: - Registration

extension HomeCard { static let info = HomeCard(rawValue: "info") }

extension WidgetSpec {
    static let info = WidgetSpec(.info, "Météo & agenda", looks: [(.standard, 140), (.weather, 150), (.agenda, 220)],
        view: { m, st in
            switch st {
            case .weather: return AnyView(WeatherWidget(m: m))
            case .agenda: return AnyView(AgendaWidget(m: m))
            default: return AnyView(InfoCard(m: m))
            }
        },
        detail: { AnyView(InfoDetail(m: $0)) })
}
