import SwiftUI

// MARK: - Data

struct Quote: Identifiable, Equatable {
    var id: String { symbol }
    let symbol: String
    let name: String
    let currency: String
    let price: Double
    let previous: Double
    let points: [Double]             // today, every 15 min
    var change: Double { previous > 0 ? (price - previous) / previous * 100 : 0 }
    var up: Bool { change >= 0 }
    /// "BTC-EUR" → "BTC", "MC.PA" → "MC.PA".
    var label: String { symbol.replacingOccurrences(of: #"-(EUR|USD|USDT|GBP)$"#, with: "", options: .regularExpression) }
    var priceText: String {
        let f = NumberFormatter()
        f.numberStyle = .currency; f.currencyCode = currency; f.locale = Locale(identifier: "fr_FR")
        f.maximumFractionDigits = price >= 1000 ? 0 : 2
        return f.string(from: price as NSNumber) ?? String(format: "%.2f", price)
    }
    var changeText: String { String(format: "%@%.2f %%", up ? "+" : "", change).replacingOccurrences(of: ".", with: ",") }
    var color: Color { up ? Color(red: 0.35, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.42, blue: 0.4) }
}

/// Followed symbols (saved) and their latest quotes.
final class StocksStore: ObservableObject {
    static let shared = StocksStore()
    private static let key = "tickers"
    @Published var symbols: [String] {
        didSet { IslandModel.defaults.set(symbols, forKey: Self.key); reload?() }
    }
    @Published var quotes: [String: Quote] = [:]
    @Published var missing: Set<String> = []        // unknown to the quote server
    @Published var newSymbol = ""
    @Published var updated: Date?
    var reload: (() -> Void)?

    private init() { symbols = IslandModel.defaults.stringArray(forKey: Self.key) ?? ["AAPL", "NVDA", "BTC-EUR"] }

    var ordered: [Quote] { symbols.compactMap { quotes[$0] } }
    func add() {
        let s = newSymbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard !s.isEmpty, !symbols.contains(s) else { return }
        symbols.append(s); newSymbol = ""
    }
    func remove(_ s: String) { symbols.removeAll { $0 == s }; quotes[s] = nil; missing.remove(s) }
}

// MARK: - Service

/// Yahoo Finance chart API (no key; only ticker symbols are sent). Every 5 min, and on open after 1 min.
final class StocksService: NotchService {
    private let model: IslandModel
    private var last = Date.distantPast
    init(model: IslandModel) { self.model = model }

    func start() {
        StocksStore.shared.reload = { [weak self] in self?.fetch() }
        fetch()
        Repeating.every(30) { [weak self] in
            guard let self else { return }
            let age = Date().timeIntervalSince(self.last)
            if age > 300 || (self.model.mode == .expanded && age > 60) { self.fetch() }
        }
    }

    private func fetch() {
        last = Date()
        for symbol in StocksStore.shared.symbols { fetch(symbol) }
    }

    private func fetch(_ symbol: String) {
        let enc = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(enc)?range=1d&interval=15m") else { return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            let q = data.flatMap { Self.parse(symbol, $0) }
            DispatchQueue.main.async {
                let s = StocksStore.shared
                guard s.symbols.contains(symbol) else { return }
                if let q { s.quotes[symbol] = q; s.missing.remove(symbol); s.updated = Date() }
                else if error == nil { s.missing.insert(symbol) }
                else { notchLog("stocks: \(symbol) \(error!.localizedDescription)") }
            }
        }.resume()
    }

    static func parse(_ symbol: String, _ data: Data) -> Quote? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = ((j["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first,
              let meta = r["meta"] as? [String: Any],
              let price = meta["regularMarketPrice"] as? Double else { return nil }
        let prev = meta["chartPreviousClose"] as? Double ?? meta["previousClose"] as? Double ?? price
        let closes = (((r["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first?["close"] as? [Any])?
            .compactMap { $0 as? Double } ?? []
        return Quote(symbol: symbol, name: meta["shortName"] as? String ?? symbol, currency: meta["currency"] as? String ?? "USD",
                     price: price, previous: prev, points: [prev] + closes)
    }
}

// MARK: - Views

private struct QuoteRow: View {
    let q: Quote
    var chart = false
    var big = false
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(q.label).font(.system(size: big ? 13 : 11, weight: .bold)).foregroundColor(.white).lineLimit(1)
                if big { Text(q.name).font(.system(size: 9)).foregroundColor(tertiary).lineLimit(1) }
            }
            .frame(width: big ? 110 : 34, alignment: .leading)
            if chart { Sparkline(points: q.points, color: q.color).frame(height: big ? 26 : 16) } else { Spacer(minLength: 4) }
            if big {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(q.priceText).font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundColor(.white).lineLimit(1)
                    Text(q.changeText).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundColor(q.color)
                }
                .frame(minWidth: 90, alignment: .trailing)
            } else {
                // One line per symbol so three fit in a card.
                Text(q.priceText).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(.white).lineLimit(1)
                Text(q.changeText).font(.system(size: 9, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(q.color.opacity(0.85)))
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}

struct StocksWidget: View {
    @ObservedObject var s = StocksStore.shared
    let style: WidgetStyle
    var body: some View {
        let list = s.ordered
        Card(width: HomeWidget(.stocks, style).width) {
            if list.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "chart.line.uptrend.xyaxis", title: "Bourse")
                    Spacer(minLength: 0)
                    Text(s.symbols.isEmpty ? "Aucun symbole" : "Chargement…").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("Clique pour en suivre").font(.system(size: 10)).foregroundColor(secondary)
                }
            } else if style == .small, let q = list.first {
                VStack(alignment: .leading, spacing: 1) {
                    Text(q.label).font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    Sparkline(points: q.points, color: q.color).frame(height: 30)
                    Spacer(minLength: 0)
                    Text(q.priceText).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text(q.changeText).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundColor(q.color)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(symbol: "chart.line.uptrend.xyaxis", title: "Bourse")
                    ForEach(list.prefix(3)) { QuoteRow(q: $0, chart: style == .wide) }
                }
            }
        }
    }
}

struct StocksDetail: View {
    @ObservedObject var s = StocksStore.shared
    var body: some View {
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("AUJOURD'HUI").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                        Spacer()
                        if let u = s.updated {
                            Text("Mis à jour \(u.formatted(date: .omitted, time: .shortened))").font(.system(size: 9)).foregroundColor(tertiary)
                        }
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 10) {
                            ForEach(s.symbols, id: \.self) { sym in
                                HStack(spacing: 8) {
                                    if let q = s.quotes[sym] { QuoteRow(q: q, chart: true, big: true) }
                                    else {
                                        Text(sym).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                                        Spacer()
                                        Text(s.missing.contains(sym) ? "Symbole introuvable" : "Chargement…")
                                            .font(.system(size: 10)).foregroundColor(s.missing.contains(sym) ? .orange : tertiary)
                                    }
                                    Button { s.remove(sym) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(tertiary)
                                    }
                                    .buttonStyle(.plain).help("Ne plus suivre")
                                }
                            }
                        }
                    }
                }
            }
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SUIVRE").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    TextField("Symbole", text: $s.newSymbol).textFieldStyle(.roundedBorder).onSubmit { s.add() }
                    PillButton(title: "Ajouter", primary: true) { s.add() }
                    Text("Actions : AAPL, NVDA, MC.PA (Paris), AIR.PA…\nCrypto : BTC-EUR, ETH-EUR, SOL-USD…\nIndices : ^FCHI (CAC 40), ^GSPC (S&P 500)")
                        .font(.system(size: 9)).foregroundColor(tertiary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text("Cours Yahoo Finance, avec un léger différé.").font(.system(size: 8)).foregroundColor(tertiary)
                }
            }
            .frame(width: 190)
        }
    }
}

// MARK: - Registration

extension HomeCard { static let stocks = HomeCard(rawValue: "stocks") }

extension WidgetSpec {
    static let stocks = WidgetSpec(.stocks, "Bourse", looks: [(.standard, 210), (.small, 112), (.wide, 300)],
        view: { _, st in AnyView(StocksWidget(style: st)) }, detail: { _ in AnyView(StocksDetail()) })
}
