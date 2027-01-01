import AppKit
import SwiftUI
import Foundation

/// One line of the recap. `score` compares to yesterday (nil: no comparison).
struct DayStat: Identifiable {
    let id: String
    let icon: String
    let value: String
    let label: String
    var color: Color = .white
    var score: Double? = nil
    var yesterday: Double? = nil
}

func dayDuration(_ s: Double) -> String {
    let m = Int(s / 60)
    return m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))") : "\(m) min"
}

/// Lines with data, in headline order.
func dayStats(_ r: DayRecap, yesterday y: DayRecap?) -> [DayStat] {
    var out: [DayStat] = []
    if r.turns > 0 {
        out.append(DayStat(id: "turns", icon: "sparkles", value: "\(r.turns)", label: r.turns > 1 ? "tours d'agent" : "tour d'agent",
                           score: Double(r.turns), yesterday: y.map { Double($0.turns) }))
        out.append(DayStat(id: "time", icon: "clock", value: dayDuration(r.turnSeconds), label: "d'agents",
                           score: r.turnSeconds, yesterday: y?.turnSeconds))
    }
    if r.commits > 0 {
        out.append(DayStat(id: "commits", icon: "arrow.triangle.branch", value: "\(r.commits)", label: r.commits > 1 ? "commits" : "commit",
                           color: .green, score: Double(r.commits), yesterday: y.map { Double($0.commits) }))
    }
    if r.meetings > 0 {
        out.append(DayStat(id: "meet", icon: "person.2.fill", value: dayDuration(r.meetingSeconds),
                           label: "\(r.meetings) réunion\(r.meetings > 1 ? "s" : "")", color: Color(red: 0.72, green: 0.84, blue: 1),
                           score: r.meetingSeconds, yesterday: y?.meetingSeconds))
    } else if r.callSeconds >= 60 {
        out.append(DayStat(id: "call", icon: "video.fill", value: dayDuration(r.callSeconds), label: "en appel",
                           color: Color(red: 0.72, green: 0.84, blue: 1), score: r.callSeconds, yesterday: y?.callSeconds))
    }
    if let w = r.workout {
        let d = r.workoutSpan.map { $0.end.timeIntervalSince($0.start) } ?? 0
        out.append(DayStat(id: "gym", icon: "dumbbell.fill", value: d > 0 ? dayDuration(d) : "✓", label: w, color: .orange))
    }
    if r.kcal > 0 {
        out.append(DayStat(id: "kcal", icon: "fork.knife", value: "\(Int(r.kcal))",
                           label: r.meals > 0 ? "kcal · \(r.meals) repas" : "kcal", color: Color(red: 0.55, green: 0.85, blue: 0.45),
                           score: r.kcal, yesterday: y.flatMap { $0.kcal > 0 ? $0.kcal : nil }))
    }
    if r.tools > 0 {
        out.append(DayStat(id: "tools", icon: "wrench.and.screwdriver", value: "\(r.tools)", label: "appels d'outils",
                           score: Double(r.tools), yesterday: y.map { Double($0.tools) }))
    }
    if let t = r.topTrack {
        out.append(DayStat(id: "music", icon: "music.note", value: t.name, label: "en boucle · \(dayDuration(t.seconds))", color: .pink))
    }
    return out
}

private struct StatIcon: View {
    let s: DayStat
    var size: CGFloat = 10
    var body: some View {
        Image(systemName: s.icon).font(.system(size: size, weight: .bold)).foregroundColor(s.color)
            .frame(width: size * 1.8)
    }
}

/// Glowing rim while the evening recap waits to be opened (clock-driven pulse, no @State).
private struct ReadyGlow: ViewModifier {
    let on: Bool
    let accent: Color
    func body(content: Content) -> some View {
        content.overlay {
            if on {
                TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
                    let p = (sin(ctx.date.timeIntervalSinceReferenceDate * 2.6) + 1) / 2
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(accent.opacity(0.45 + 0.5 * p), lineWidth: 1.5)
                        .shadow(color: accent.opacity(0.2 + 0.5 * p), radius: 6)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

struct DayRecapWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    var body: some View {
        let stats = dayStats(m.dayRecap, yesterday: nil)
        let accent = m.theme.tokens.accent
        Card(width: HomeWidget(.dayRecap, style).width) {
            if stats.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "sparkles", title: "Ma journée")
                    Spacer(minLength: 0)
                    Text("Rien encore").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("La journée commence").font(.system(size: 10)).foregroundColor(secondary)
                    Spacer(minLength: 0)
                }
            } else if style == .small {
                small(stats.filter { ["turns", "commits"].contains($0.id) }.nilIfEmpty ?? Array(stats.prefix(1)))
            } else if style == .wide {
                VStack(alignment: .leading, spacing: 8) {
                    header(accent)
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(stats.filter { $0.id != "music" }.prefix(6)) { s in
                            VStack(spacing: 3) {
                                StatIcon(s: s, size: 11)
                                Text(s.value).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundColor(.white)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                Text(s.label).font(.system(size: 8.5, weight: .medium)).foregroundColor(secondary)
                                    .lineLimit(2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    header(accent)
                    ForEach(stats.prefix(3)) { s in
                        HStack(spacing: 5) {
                            StatIcon(s: s)
                            Text(s.value).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundColor(.white).lineLimit(1)
                            Text(s.label).font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .modifier(ReadyGlow(on: m.dayRecapReady, accent: accent))
    }

    private func header(_ accent: Color) -> some View {
        HStack {
            WidgetHeader(symbol: "sparkles", title: "Ma journée")
            Spacer()
            if m.dayRecapReady {
                Text("prête ✦").font(.system(size: 9, weight: .bold)).foregroundColor(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(accent))
            }
        }
    }

    /// One big stat, cycling every 4 s.
    private func small(_ stats: [DayStat]) -> some View {
        TimelineView(.periodic(from: .now, by: 4)) { ctx in
            let s = stats[Int(ctx.date.timeIntervalSince1970 / 4) % stats.count]
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: s.icon).font(.system(size: 14, weight: .semibold)).foregroundColor(s.color)
                Spacer(minLength: 0)
                Text(s.value).font(.system(size: 34, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(s.label).font(.system(size: 11, weight: .medium)).foregroundColor(secondary).lineLimit(1)
            }
            .id(s.id)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.4), value: s.id)
        }
    }
}

/// Recap time setting, observable for the detail page.
final class DayRecapPrefs: ObservableObject {
    static let shared = DayRecapPrefs()
    @Published var at = DayRecap.hudAt { didSet { DayRecap.hudAt = at } }
}

struct DayRecapDetail: View {
    @ObservedObject var m: IslandModel
    @ObservedObject private var prefs = DayRecapPrefs.shared
    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM"; return f
    }()

    var body: some View {
        let r = m.dayRecap
        let stats = dayStats(r, yesterday: DayRecap.yesterday)
        let accent = m.theme.tokens.accent
        VStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Ta journée ✦").font(.system(size: 16, weight: .heavy)).foregroundStyle(
                            LinearGradient(colors: [.white, accent], startPoint: .leading, endPoint: .trailing))
                        Text(Self.dateFmt.string(from: m.clock).capitalized).font(.system(size: 11)).foregroundColor(tertiary)
                        Spacer()
                        timeSetting
                    }
                    if stats.isEmpty {
                        Spacer()
                        Text("Pas encore d'activité aujourd'hui").font(.system(size: 12)).foregroundColor(secondary)
                            .frame(maxWidth: .infinity)
                        Spacer()
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            ForEach(stats) { tile($0) }
                        }
                    }
                }
            }
            detailPanel { timeline(r, accent) }
                .frame(height: 64)
        }
        .onAppear { m.dayRecapReady = false }
    }

    private func tile(_ s: DayStat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(s.value).font(.system(size: 15, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.55)
                Spacer(minLength: 0)
                trend(s)
            }
            HStack(spacing: 4) {
                Image(systemName: s.icon).font(.system(size: 8.5, weight: .bold)).foregroundColor(s.color)
                Text(s.label).font(.system(size: 9.5)).foregroundColor(secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(s.color.opacity(0.09)))
    }

    @ViewBuilder private func trend(_ s: DayStat) -> some View {
        if let v = s.score, let y = s.yesterday, y > 0 || v > 0 {
            let up = v >= y
            let pct = y > 0 ? Int((abs(v - y) / y * 100).rounded()) : 100
            if pct == 0 {
                Text("=").font(.system(size: 9, weight: .bold)).foregroundColor(tertiary)
            } else {
                Text("\(up ? "↑" : "↓") \(min(pct, 999)) %").font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundColor(up ? .green : .orange)
                    .help("Par rapport à hier")
            }
        }
    }

    /// Recap time: −/+ by 30 min.
    private var timeSetting: some View {
        HStack(spacing: 4) {
            Image(systemName: "bell").font(.system(size: 9)).foregroundColor(tertiary)
            stepButton("minus") { prefs.at = max(12 * 60, prefs.at - 30) }
            Text(String(format: "%02d:%02d", prefs.at / 60, prefs.at % 60)).font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundColor(secondary)
            stepButton("plus") { prefs.at = min(23 * 60 + 30, prefs.at + 30) }
        }
        .help("Heure du récap du jour")
    }

    private func stepButton(_ symbol: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundColor(secondary)
                .frame(width: 16, height: 16).background(Circle().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    /// Agents / meetings / workout lanes plus commit ticks, from the first activity (≤ 8:00) to now (≥ 18:00).
    private func timeline(_ r: DayRecap, _ accent: Color) -> some View {
        let cal = Calendar.current
        let day = cal.startOfDay(for: m.clock)
        let firsts = r.spans.map(\.start) + r.meetingSpans.map(\.start) + r.commitTimes + [r.workoutSpan?.start].compactMap { $0 }
        let start = min(firsts.min() ?? day.addingTimeInterval(8 * 3600), day.addingTimeInterval(8 * 3600))
        let end = max(m.clock, day.addingTimeInterval(18 * 3600))
        let total = max(1, end.timeIntervalSince(start))
        let lanes: [(String, Color, [DayRecap.Span])] = [
            ("Agents", accent, r.spans), ("Réunions", Color(red: 0.72, green: 0.84, blue: 1), r.meetingSpans),
            ("Sport", .orange, [r.workoutSpan].compactMap { $0 }),
        ]
        return GeometryReader { g in
            let labelW: CGFloat = 52
            let w = g.size.width - labelW
            let x: (Date) -> CGFloat = { CGFloat($0.timeIntervalSince(start) / total) * w }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lanes, id: \.0) { lane in
                    HStack(spacing: 0) {
                        Text(lane.0).font(.system(size: 8, weight: .semibold)).foregroundColor(tertiary).frame(width: labelW, alignment: .leading)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.05))
                            ForEach(Array(lane.2.enumerated()), id: \.offset) { _, s in
                                Capsule().fill(lane.1.opacity(0.85))
                                    .frame(width: max(2, x(s.end) - x(s.start)))
                                    .offset(x: x(s.start))
                            }
                            if lane.0 == "Agents" {
                                ForEach(Array(r.commitTimes.enumerated()), id: \.offset) { _, t in
                                    Circle().fill(Color.green).frame(width: 5, height: 5).offset(x: x(t) - 2.5)
                                }
                            }
                        }
                        .frame(width: w, height: 7)
                    }
                }
                HStack(spacing: 0) {
                    Color.clear.frame(width: labelW)
                    ZStack(alignment: .leading) {
                        ForEach(hours(start, end), id: \.self) { h in
                            Text(String(format: "%02dh", cal.component(.hour, from: h))).font(.system(size: 7.5).monospacedDigit())
                                .foregroundColor(tertiary).offset(x: x(h) - 6)
                        }
                    }
                    .frame(width: w, alignment: .leading)
                }
            }
        }
    }

    /// Hour marks every 2 or 3 hours.
    private func hours(_ start: Date, _ end: Date) -> [Date] {
        let cal = Calendar.current
        let step = end.timeIntervalSince(start) > 12 * 3600 ? 3 : 2
        guard var h = cal.nextDate(after: start, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) else { return [] }
        var out: [Date] = []
        while h < end {
            if cal.component(.hour, from: h) % step == 0 { out.append(h) }
            h = h.addingTimeInterval(3600)
        }
        return out
    }
}

// MARK: - Registration

extension HomeCard { static let dayRecap = HomeCard(rawValue: "dayRecap") }

extension WidgetSpec {
    static let dayRecap = WidgetSpec(.dayRecap, "Ma journée", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(DayRecapWidget(m: $0, style: $1)) }, detail: { AnyView(DayRecapDetail(m: $0)) })
}
