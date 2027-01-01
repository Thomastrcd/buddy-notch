import SwiftUI

// MARK: - Formatting

private let claudeTint = Color(red: 0.85, green: 0.47, blue: 0.34)
private let codexTint = Color(red: 0.45, green: 0.75, blue: 0.95)

/// 1,2 M · 850 k · 312 (French decimal comma).
private func compactTokens(_ n: Int) -> String {
    let d = Double(n)
    let s: String
    switch d {
    case 1e9...: s = String(format: d >= 1e10 ? "%.0f Md" : "%.1f Md", d / 1e9)
    case 1e6...: s = String(format: d >= 1e7 ? "%.0f M" : "%.1f M", d / 1e6)
    case 1e3...: s = String(format: "%.0f k", d / 1e3)
    default: s = "\(n)"
    }
    return s.replacingOccurrences(of: ".", with: ",")
}
private func money(_ usd: Double) -> String {
    String(format: usd >= 100 ? "≈ %.0f $" : "≈ %.2f $", usd).replacingOccurrences(of: ".", with: ",")
}
/// "1 h 12" / "8 min".
private func leftText(_ t: TimeInterval) -> String {
    let m = max(0, Int(t / 60)); return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60))" : "\(m) min"
}
private let weekday: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEEE"; return f }()

/// Time elapsed in the current 5-hour block, as a ring.
struct WindowRing: View {
    let u: AIUsageSummary
    let now: Date
    var size: CGFloat = 46
    var tint: Color
    var body: some View {
        let frac = u.windowStart.map { min(1, max(0, now.timeIntervalSince($0) / AIUsageSummary.window)) } ?? 0
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: size * 0.11)
            Circle().trim(from: 0, to: frac).stroke(tint, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text(u.windowEnd.map { leftText($0.timeIntervalSince(now)) } ?? "—")
                    .font(.system(size: size * 0.2, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("5 h").font(.system(size: size * 0.15, weight: .semibold)).foregroundColor(tertiary)
            }
            .padding(size * 0.14)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Card

struct AIUsageWidget: View {
    @ObservedObject var m: IslandModel          // `m.clock` refreshes the countdown
    let style: WidgetStyle
    var body: some View {
        let u = m.aiUsage, now = m.clock, accent = m.theme.tokens.accent
        Card(width: HomeWidget(.aiUsage, style).width) {
            if !u.hasData {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "sparkles", title: "Conso IA")
                    Spacer(minLength: 0)
                    Text(u.loaded ? "Aucune session" : "Lecture…").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    Text("Claude Code, Codex").font(.system(size: 10)).foregroundColor(secondary)
                }
            } else {
                switch style {
                case .small:
                    VStack(alignment: .leading, spacing: 3) {
                        WindowRing(u: u, now: now, size: 50, tint: accent)
                        Spacer(minLength: 0)
                        Text(compactTokens(u.tokensToday)).font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        Text("tokens auj.").font(.system(size: 9, weight: .medium)).foregroundColor(secondary)
                    }
                case .wide:
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            WidgetHeader(symbol: "sparkles", title: "Conso IA")
                            Spacer(minLength: 4)
                            Text(money(u.costToday)).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        }
                        let top = max(1, u.claudeToday.tokens, u.codexToday.tokens)
                        bar(u.claudeToday, claudeTint, top, note: u.windowEnd.map { "reset dans \(leftText($0.timeIntervalSince(now)))" })
                        bar(u.codexToday, codexTint, top, note: u.codexLimitPercent.map { "limite \(Int($0.rounded())) %" })
                    }
                default:
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            WidgetHeader(symbol: "sparkles", title: "Conso IA")
                            Spacer(minLength: 0)
                            Text(compactTokens(u.tokensToday)).font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundColor(.white)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text(money(u.costToday)).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                            Text(u.windowEnd.map { "reset dans \(leftText($0.timeIntervalSince(now)))" } ?? "pas de fenêtre")
                                .font(.system(size: 9)).foregroundColor(tertiary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        WindowRing(u: u, now: now, size: 44, tint: accent)
                    }
                }
            }
        }
    }

    private func bar(_ l: AIUsageLine, _ tint: Color, _ top: Int, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(l.name).font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                if let note { Text(note).font(.system(size: 9)).foregroundColor(tertiary).lineLimit(1) }
                Spacer(minLength: 4)
                Text(compactTokens(l.tokens)).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundColor(.white)
                Text(money(l.cost)).font(.system(size: 9).monospacedDigit()).foregroundColor(secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(tint).frame(width: max(l.tokens > 0 ? 4 : 0, g.size.width * CGFloat(l.tokens) / CGFloat(top)))
                }
            }
            .frame(height: 6)
        }
    }
}

// MARK: - Detail

struct AIUsageDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let u = m.aiUsage, now = m.clock, accent = m.theme.tokens.accent
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 7) {
                    Text("AUJOURD'HUI").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(compactTokens(u.tokensToday)).font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            Text(money(u.costToday)).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                        }
                        Spacer(minLength: 0)
                        WindowRing(u: u, now: now, size: 52, tint: accent)
                    }
                    if u.windowStart != nil {
                        Text("Fenêtre 5 h : \(compactTokens(u.windowTokens)) · \(money(u.windowCost))")
                            .font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                    }
                    if let p = u.codexLimitPercent {
                        Text("Codex : \(Int(p.rounded())) % de la limite \(u.codexLimitMinutes >= 1440 ? "hebdo" : "\(u.codexLimitMinutes / 60) h")")
                            .font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 1) {
                        split("Entrée", u.input); split("Sortie", u.output)
                        split("Cache écrit", u.cacheWrite); split("Cache lu", u.cacheRead)
                    }
                    Text("Coût estimé (prix publics)").font(.system(size: 8)).foregroundColor(tertiary)
                }
            }
            .frame(width: 180)
            detailPanel {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("MODÈLES").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                        if u.models.isEmpty { Text("Rien aujourd'hui.").font(.system(size: 11)).foregroundColor(secondary) }
                        ForEach(u.models) { row($0) }
                        Text("PROJETS").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary).padding(.top, 4)
                        ForEach(u.projects.prefix(12)) { row($0) }
                    }
                }
            }
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    Text("7 JOURS").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    let top = max(1, u.week.map(\.total).max() ?? 1)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(u.week) { d in
                            VStack(spacing: 3) {
                                Text(d.total > 0 ? compactTokens(d.total) : "").font(.system(size: 7).monospacedDigit()).foregroundColor(tertiary)
                                    .lineLimit(1).fixedSize()
                                GeometryReader { g in
                                    VStack(spacing: 0) {
                                        Spacer(minLength: 0)
                                        Rectangle().fill(codexTint).frame(height: g.size.height * CGFloat(d.codex) / CGFloat(top))
                                        Rectangle().fill(claudeTint).frame(height: g.size.height * CGFloat(d.claude) / CGFloat(top))
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                }
                                Text(weekday.string(from: d.day).uppercased()).font(.system(size: 8, weight: .semibold))
                                    .foregroundColor(Calendar.current.isDateInToday(d.day) ? .white : tertiary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    HStack(spacing: 10) {
                        legend(claudeTint, "Claude Code"); legend(codexTint, "Codex")
                        Spacer(minLength: 0)
                        Text(money(u.week.reduce(0) { $0 + $1.cost })).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                    }
                }
            }
            .frame(width: 220)
        }
    }

    private func row(_ l: AIUsageLine) -> some View {
        HStack(spacing: 6) {
            Text(l.name).font(.system(size: 11)).foregroundColor(.white).lineLimit(1)
            Spacer(minLength: 6)
            Text(compactTokens(l.tokens)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white)
            Text(money(l.cost)).font(.system(size: 10).monospacedDigit()).foregroundColor(secondary).frame(width: 58, alignment: .trailing)
        }
    }
    private func split(_ t: String, _ n: Int) -> some View {
        HStack {
            Text(t).font(.system(size: 9)).foregroundColor(tertiary)
            Spacer(minLength: 4)
            Text(compactTokens(n)).font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
        }
    }
    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(t).font(.system(size: 9)).foregroundColor(secondary)
        }
    }
}

// MARK: - Registration

extension HomeCard { static let aiUsage = HomeCard(rawValue: "aiUsage") }

extension WidgetSpec {
    static let aiUsage = WidgetSpec(.aiUsage, "Conso IA", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(AIUsageWidget(m: $0, style: $1)) }, detail: { AnyView(AIUsageDetail(m: $0)) })
}
