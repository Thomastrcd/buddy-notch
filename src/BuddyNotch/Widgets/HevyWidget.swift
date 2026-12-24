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

func openURL(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

let hevyBlue = Color(red: 0.25, green: 0.55, blue: 1)
func tonnage(_ kg: Double) -> String {
    kg >= 1000 ? String(format: "%.1f t", kg / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(kg.rounded())) kg"
}
func minutes(_ t: TimeInterval) -> String {
    let m = Int(t / 60); return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min"
}
func whenText(_ d: Date) -> String {
    let c = Calendar.current
    if c.isDateInToday(d) { return "aujourd'hui" }
    if c.isDateInYesterday(d) { return "hier" }
    let days = c.dateComponents([.day], from: c.startOfDay(for: d), to: c.startOfDay(for: Date())).day ?? 0
    return days < 7 ? "il y a \(days) j" : relativeFormatter.localizedString(for: d, relativeTo: Date())
}

/// Monday…Sunday dots; today ringed.
struct WeekDots: View {
    let days: [Bool]
    let today: Int
    var size: CGFloat = 14
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                VStack(spacing: 2) {
                    ZStack {
                        Circle().fill(days[i] ? hevyBlue : Color.white.opacity(0.1))
                        if i == today { Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1) }
                        if days[i] { Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold)).foregroundColor(.white) }
                    }
                    .frame(width: size, height: size)
                    Text(["L", "M", "M", "J", "V", "S", "D"][i]).font(.system(size: 7, weight: .semibold)).foregroundColor(tertiary)
                }
            }
        }
    }
}

struct HevyKeyForm: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connecte Hevy").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            Text("Colle ta clé d'API (Hevy Pro → Réglages → Développeur). Elle est gardée sur ton Mac (fichier privé). Si le MCP Hevy de Claude Desktop est configuré, sa clé est utilisée toute seule.")
                .font(.system(size: 10)).foregroundColor(tertiary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SecureField("Clé d'API Hevy", text: $m.hevyKeyInput).textFieldStyle(.roundedBorder).frame(width: 280)
                    .onSubmit { m.hevySaveKey?() }
                PillButton(title: "Enregistrer", primary: true) { m.hevySaveKey?() }
            }
            if case .error(let e) = m.hevyState { Text(e).font(.system(size: 10, weight: .medium)).foregroundColor(.red) }
        }
    }
}

struct HevyWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    var body: some View {
        let h = m.hevy
        Card(width: HomeWidget(.hevy, style).width) {
            if m.hevyState != .ok && h.recent.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "dumbbell.fill", title: "Hevy", tint: hevyBlue)
                    Spacer(minLength: 0)
                    Text(m.hevyState == .loading ? "Chargement…" : "Non connecté").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("Clique pour configurer").font(.system(size: 10)).foregroundColor(secondary)
                }
            } else if style == .small {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: "dumbbell.fill").font(.system(size: 13, weight: .semibold)).foregroundColor(hevyBlue)
                    Spacer(minLength: 0)
                    Text("\(h.week.count)").font(.system(size: 36, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    Text(h.week.count > 1 ? "séances cette sem." : "séance cette sem.").font(.system(size: 10, weight: .medium)).foregroundColor(secondary)
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetHeader(symbol: "dumbbell.fill", title: "Hevy", tint: hevyBlue)
                        if let w = h.last {
                            Text(w.title).font(.system(size: 13, weight: .bold)).foregroundColor(.white).lineLimit(1)
                            Text("\(whenText(w.start)) · \(minutes(w.duration)) · \(tonnage(w.volume))")
                                .font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        WeekDots(days: h.weekDays, today: h.todayIndex, size: 13)
                    }
                    if style == .wide {
                        VStack(alignment: .leading, spacing: 6) {
                            stat("\(h.week.count)", "séances")
                            stat(tonnage(h.week.reduce(0) { $0 + $1.volume }), "soulevés")
                            if let next = h.nextRoutine {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("Prochaine").font(.system(size: 8, weight: .bold)).foregroundColor(tertiary)
                                    Text(next).font(.system(size: 10, weight: .semibold)).foregroundColor(hevyBlue).lineLimit(1)
                                }
                            }
                        }
                        .frame(width: 70, alignment: .leading)
                    }
                }
            }
        }
    }
    private func stat(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundColor(.white)
            Text(t).font(.system(size: 8)).foregroundColor(tertiary)
        }
    }
}

struct HevyDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let h = m.hevy
        if m.hevyState != .ok && h.recent.isEmpty {
            detailPanel { HevyKeyForm(m: m) }
        } else {
            HStack(spacing: 10) {
                detailPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("CETTE SEMAINE").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                        WeekDots(days: h.weekDays, today: h.todayIndex, size: 17)
                        HStack(spacing: 14) {
                            big("\(h.week.count)", "séances")
                            big(tonnage(h.week.reduce(0) { $0 + $1.volume }), "soulevés")
                        }
                        big(minutes(h.week.reduce(0) { $0 + $1.duration }), "d'entraînement")
                        Spacer(minLength: 0)
                        if let next = h.nextRoutine {
                            Label("Prochaine : \(next)", systemImage: "arrow.forward.circle.fill")
                                .font(.system(size: 10, weight: .semibold)).foregroundColor(hevyBlue)
                        }
                        Text("\(h.total) séances au total").font(.system(size: 9)).foregroundColor(tertiary)
                    }
                }
                .frame(width: 170)
                detailPanel {
                    VStack(alignment: .leading, spacing: 5) {
                        if let w = h.last {
                            HStack {
                                Text(w.title).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                                Spacer()
                                Text(whenText(w.start)).font(.system(size: 10)).foregroundColor(secondary)
                            }
                            Text("\(minutes(w.duration)) · \(w.sets) séries · \(tonnage(w.volume))")
                                .font(.system(size: 10)).foregroundColor(secondary)
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                            ScrollView(showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(w.exercises) { e in
                                        HStack {
                                            Text(e.title).font(.system(size: 11)).foregroundColor(.white).lineLimit(1)
                                            Spacer(minLength: 6)
                                            Text("\(e.sets) × · \(e.best)").font(.system(size: 10).monospacedDigit()).foregroundColor(secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                detailPanel {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("RÉCENTES").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                            Spacer()
                            Button { m.hevyRefresh?() } label: {
                                Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundColor(secondary)
                            }
                            .buttonStyle(.plain).help("Actualiser")
                        }
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(h.recent.prefix(12)) { w in
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(w.title).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                        Text("\(whenText(w.start)) · \(tonnage(w.volume))").font(.system(size: 9)).foregroundColor(tertiary)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(width: 150)
            }
        }
    }
    private func big(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundColor(.white)
            Text(t).font(.system(size: 9)).foregroundColor(tertiary)
        }
    }
}

// MARK: - Registration

extension HomeCard { static let hevy = HomeCard(rawValue: "hevy") }

extension WidgetSpec {
    static let hevy = WidgetSpec(.hevy, "Hevy", looks: [(.standard, 210), (.small, 112), (.wide, 300)],
        view: { AnyView(HevyWidget(m: $0, style: $1)) }, detail: { AnyView(HevyDetail(m: $0)) })
}
