import SwiftUI

// MARK: - Data

struct Countdown: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var date: Date
    var symbol: String = "calendar"
    static let symbols = ["calendar", "airplane", "graduationcap.fill", "gift.fill", "flag.checkered", "star.fill", "heart.fill", "birthday.cake.fill"]
}

/// User countdowns, saved in the app defaults.
final class CountdownStore: ObservableObject {
    static let shared = CountdownStore()
    private static let key = "countdowns"
    @Published var items: [Countdown] {
        didSet { if let d = try? JSONEncoder().encode(items) { IslandModel.defaults.set(d, forKey: Self.key) } }
    }
    // Add form (detail page)
    @Published var newTitle = ""
    @Published var newDate = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @Published var newSymbol = "calendar"

    private init() {
        items = IslandModel.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Countdown].self, from: $0) } ?? []
    }

    /// Today and later, soonest first.
    func upcoming(_ now: Date) -> [Countdown] {
        let today = Calendar.current.startOfDay(for: now)
        return items.filter { $0.date >= today }.sorted { $0.date < $1.date }
    }
    func days(_ c: Countdown, _ now: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: c.date)).day ?? 0
    }
    func label(_ c: Countdown, _ now: Date) -> String {
        switch days(c, now) { case 0: return "Aujourd'hui"; case 1: return "Demain"; case let n: return "\(n) j" }
    }
    func add() {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        items.append(Countdown(title: t, date: newDate, symbol: newSymbol))
        newTitle = ""
    }
    func delete(_ c: Countdown) { items.removeAll { $0.id == c.id } }
}

private let dayFormat: DateFormatter = {
    let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE d MMMM yyyy"; return f
}()
private let countdownTint = Color(red: 1, green: 0.62, blue: 0.35)

// MARK: - Views

struct CountdownWidget: View {
    @ObservedObject var m: IslandModel          // `m.clock` refreshes the day count
    @ObservedObject var s = CountdownStore.shared
    let style: WidgetStyle
    var body: some View {
        let now = m.clock, list = s.upcoming(now)
        Card(width: HomeWidget(.countdown, style).width) {
            if let c = list.first {
                switch style {
                case .small:
                    VStack(alignment: .leading, spacing: 1) {
                        Image(systemName: c.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(countdownTint)
                        Spacer(minLength: 0)
                        number(c, now, size: 34)
                        Text(c.title).font(.system(size: 10, weight: .medium)).foregroundColor(secondary).lineLimit(1)
                    }
                case .wide:
                    VStack(alignment: .leading, spacing: 6) {
                        WidgetHeader(symbol: "hourglass", title: "Comptes à rebours", tint: countdownTint)
                        ForEach(list.prefix(3)) { c in
                            HStack(spacing: 7) {
                                Image(systemName: c.symbol).font(.system(size: 11, weight: .semibold)).foregroundColor(countdownTint).frame(width: 16)
                                Text(c.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(s.label(c, now)).font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            }
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 2) {
                        WidgetHeader(symbol: c.symbol, title: c.title, tint: countdownTint)
                        Spacer(minLength: 0)
                        number(c, now, size: 38)
                        Text(dayFormat.string(from: c.date).capitalized).font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "hourglass", title: "Compte à rebours", tint: countdownTint)
                    Spacer(minLength: 0)
                    Text("Aucun").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Clique pour en ajouter un").font(.system(size: 10)).foregroundColor(secondary)
                }
            }
        }
    }

    @ViewBuilder private func number(_ c: Countdown, _ now: Date, size: CGFloat) -> some View {
        let n = s.days(c, now)
        if n <= 1 {
            Text(n == 0 ? "Aujourd'hui" : "Demain").font(.system(size: size * 0.55, weight: .bold)).foregroundColor(.white).lineLimit(1)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(n)").font(.system(size: size, weight: .bold).monospacedDigit()).foregroundColor(.white)
                Text(n > 1 ? "jours" : "jour").font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
            }
        }
    }
}

struct CountdownDetail: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var s = CountdownStore.shared
    var body: some View {
        let now = m.clock
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("NOUVEAU").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    TextField("Vacances, rendu, partiel…", text: $s.newTitle).textFieldStyle(.roundedBorder).onSubmit { s.add() }
                    DatePicker("Date", selection: $s.newDate, displayedComponents: .date).datePickerStyle(.field)
                        .font(.system(size: 11)).foregroundColor(secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 4), count: 8), spacing: 4) {
                        ForEach(Countdown.symbols, id: \.self) { sym in
                            Button { s.newSymbol = sym } label: {
                                Image(systemName: sym).font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(s.newSymbol == sym ? .black : .white)
                                    .frame(width: 26, height: 24)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(s.newSymbol == sym ? countdownTint : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 0)
                    PillButton(title: "Ajouter", primary: true) { s.add() }
                }
            }
            .frame(width: 250)
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("À VENIR").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    let list = s.upcoming(now)
                    if list.isEmpty {
                        Text("Rien pour l'instant.").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(list) { c in
                                HStack(spacing: 8) {
                                    Image(systemName: c.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(countdownTint).frame(width: 20)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(c.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                        Text(dayFormat.string(from: c.date)).font(.system(size: 9)).foregroundColor(tertiary)
                                    }
                                    Spacer(minLength: 4)
                                    Text(s.label(c, now)).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundColor(.white)
                                    Button { s.delete(c) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(tertiary)
                                    }
                                    .buttonStyle(.plain).help("Supprimer")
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

extension HomeCard { static let countdown = HomeCard(rawValue: "countdown") }

extension WidgetSpec {
    static let countdown = WidgetSpec(.countdown, "Compte à rebours", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(CountdownWidget(m: $0, style: $1)) }, detail: { AnyView(CountdownDetail(m: $0)) })
}
