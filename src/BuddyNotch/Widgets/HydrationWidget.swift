import SwiftUI

private let waterTint = Color(red: 0.35, green: 0.75, blue: 1.0)
private let breakTint = Color(red: 0.55, green: 0.85, blue: 0.55)
private let hourFormat: DateFormatter = {
    let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "HH:mm"; return f
}()

/// "1,25" — litres with a French decimal comma, no trailing zeros.
private func litres(_ ml: Int) -> String {
    let f = NumberFormatter(); f.locale = Locale(identifier: "fr_FR"); f.maximumFractionDigits = 2; f.minimumFractionDigits = 0
    return f.string(from: NSNumber(value: Double(ml) / 1000)) ?? "\(ml)"
}
/// "42 min", "1 h 05".
private func stretch(_ s: TimeInterval) -> String {
    let m = max(0, Int(s / 60))
    return m < 60 ? "\(m) min" : String(format: "%d h %02d", m / 60, m % 60)
}

// MARK: - Glass

/// Slightly tapered tumbler.
private struct GlassShape: Shape {
    func path(in r: CGRect) -> Path {
        let inset = r.width * 0.14
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - inset, y: r.maxY - 4))
        p.addQuadCurve(to: CGPoint(x: r.maxX - inset - 4, y: r.maxY), control: CGPoint(x: r.maxX - inset, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + inset + 4, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + inset, y: r.maxY - 4), control: CGPoint(x: r.minX + inset, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct WaterGlass: View {
    let fill: Double
    var body: some View {
        GeometryReader { g in
            let f = min(1, max(0, fill))
            ZStack(alignment: .bottom) {
                GlassShape().fill(Color.white.opacity(0.07))
                Rectangle().fill(LinearGradient(colors: [waterTint.opacity(0.75), waterTint], startPoint: .top, endPoint: .bottom))
                    .frame(height: g.size.height * f)
                    .animation(.spring(response: 0.5, dampingFraction: 0.75), value: f)
            }
            .clipShape(GlassShape())
            .overlay(GlassShape().stroke(Color.white.opacity(0.35), lineWidth: 1.2))
        }
    }
}

private struct AddGlassButton: View {
    var compact = false
    var body: some View {
        Button { HydrationStore.shared.add() } label: {
            HStack(spacing: 3) {
                Image(systemName: "plus").font(.system(size: 9, weight: .heavy))
                Text(compact ? "250" : "250 ml").font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(.black)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(waterTint))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).help("Ajouter un verre")
    }
}

// MARK: - Card

struct HydrationWidget: View {
    @ObservedObject var m: IslandModel            // `m.clock` refreshes the day and break timer
    @ObservedObject var s = HydrationStore.shared
    let style: WidgetStyle
    var body: some View {
        let now = m.clock, total = s.total(m, now), goal = max(1, s.goal)
        let fill = Double(total) / Double(goal)
        Card(width: HomeWidget(.hydration, style).width) {
            switch style {
            case .small:
                VStack(spacing: 4) {
                    WaterGlass(fill: fill).frame(width: 40, height: 56)
                    Text("\(Int((fill * 100).rounded())) %").font(.system(size: 15, weight: .bold).monospacedDigit()).foregroundColor(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .wide:
                HStack(spacing: 12) {
                    WaterGlass(fill: fill).frame(width: 46, height: 76)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            WidgetHeader(symbol: "drop.fill", title: "Eau & pauses", tint: waterTint)
                            Spacer(minLength: 4)
                            AddGlassButton()
                        }
                        amount(total, goal, size: 17)
                        ProgressView(value: min(1, fill)).tint(waterTint).controlSize(.small)
                        breakLine(now)
                        if let r = m.breaks.reminders.first {
                            Text("\(hourFormat.string(from: r.date)) · \(r.text)").font(.system(size: 10)).foregroundColor(tertiary).lineLimit(1)
                        }
                    }
                }
            default:
                HStack(spacing: 10) {
                    WaterGlass(fill: fill).frame(width: 38, height: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetHeader(symbol: "drop.fill", title: "Eau", tint: waterTint)
                        Spacer(minLength: 0)
                        amount(total, goal, size: 15)
                        AddGlassButton(compact: true)
                        breakLine(now)
                    }
                }
            }
        }
    }

    private func amount(_ total: Int, _ goal: Int, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(litres(total)).font(.system(size: size, weight: .bold).monospacedDigit()).foregroundColor(.white)
            Text("/ \(litres(goal)) L").font(.system(size: size * 0.7, weight: .semibold)).foregroundColor(secondary)
        }
        .lineLimit(1)
    }

    @ViewBuilder private func breakLine(_ now: Date) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "figure.walk").font(.system(size: 9, weight: .bold)).foregroundColor(breakTint)
            if let since = m.breaks.activeSince {
                Text("\(stretch(now.timeIntervalSince(since))) sans pause")
            } else {
                Text("En pause")
            }
        }
        .font(.system(size: 10)).foregroundColor(secondary).lineLimit(1).minimumScaleFactor(0.8)
    }
}

// MARK: - Detail

struct HydrationDetail: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var s = HydrationStore.shared
    var body: some View {
        let now = m.clock, total = s.total(m, now), list = s.today(now)
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        WaterGlass(fill: Double(total) / Double(max(1, s.goal))).frame(width: 50, height: 80)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(litres(total)) / \(litres(s.goal)) L").font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            if s.fromYazio(m, now) {
                                Text("Compté par YAZIO").font(.system(size: 9)).foregroundColor(tertiary)
                            }
                            HStack(spacing: 6) {
                                AddGlassButton()
                                Button { s.undo() } label: {
                                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                        .frame(width: 24, height: 22).background(Capsule().fill(Color.white.opacity(0.12)))
                                }
                                .buttonStyle(.plain).help("Annuler le dernier verre").disabled(list.isEmpty)
                            }
                        }
                    }
                    Text("OBJECTIF").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    Stepper(value: $s.goal, in: 500...5000, step: 250) {
                        Text("\(litres(s.goal)) L par jour").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    Text("PAUSES").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    Toggle(isOn: $s.breaksOn) {
                        Text("Rappel de pause").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    .toggleStyle(.switch).controlSize(.mini)
                    Stepper(value: $s.breakMinutes, in: 20...120, step: 5) {
                        Text("Toutes les \(s.breakMinutes) min").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    .disabled(!s.breaksOn)
                }
            }
            .frame(width: 250)
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("AUJOURD'HUI").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    if list.isEmpty && m.breaks.reminders.isEmpty {
                        Text("Rien pour l'instant.").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(list) { e in
                                HStack(spacing: 8) {
                                    Image(systemName: "drop.fill").font(.system(size: 11)).foregroundColor(waterTint).frame(width: 16)
                                    Text("\(e.ml) ml").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                                    Spacer(minLength: 4)
                                    Text(hourFormat.string(from: e.date)).font(.system(size: 11).monospacedDigit()).foregroundColor(secondary)
                                    Button { s.delete(e) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(tertiary)
                                    }
                                    .buttonStyle(.plain).help("Supprimer")
                                }
                            }
                            ForEach(m.breaks.reminders) { r in
                                HStack(spacing: 8) {
                                    Image(systemName: "bell.fill").font(.system(size: 10)).foregroundColor(breakTint).frame(width: 16)
                                    Text(r.text).font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(hourFormat.string(from: r.date)).font(.system(size: 11).monospacedDigit()).foregroundColor(tertiary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Registration

extension HomeCard { static let hydration = HomeCard(rawValue: "hydration") }

extension WidgetSpec {
    static let hydration = WidgetSpec(.hydration, "Eau & pauses", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(HydrationWidget(m: $0, style: $1)) }, detail: { AnyView(HydrationDetail(m: $0)) })
}
