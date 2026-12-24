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

final class WeatherService: NotchService {
    private let model: IslandModel
    init(model: IslandModel) { self.model = model }

    func start() {
        fetch()
        Timer.scheduledTimer(withTimeInterval: 1_800, repeats: true) { [weak self] _ in self?.fetch() }
    }

    private func fetch() {
        fetchDetail()
        guard let url = URL(string: "https://wttr.in/?format=%t|%C") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let s = data.flatMap({ String(data: $0, encoding: .utf8) })?
                    .trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            let p = s.components(separatedBy: "|")
            guard p.count == 2, p[0].contains("°") else { return }
            let temp = p[0].replacingOccurrences(of: "+", with: "")
            let symbol = Self.symbol(for: p[1].lowercased())
            DispatchQueue.main.async { self?.model.temperature = temp; self?.model.weatherSymbol = symbol }
        }.resume()
    }

    /// Full forecast for the detail page (wttr.in JSON, French descriptions).
    private func fetchDetail() {
        guard let url = URL(string: "https://wttr.in/?format=j1&lang=fr") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            func str(_ o: Any?) -> String { (o as? String) ?? "" }
            func desc(_ o: [String: Any]) -> (fr: String, en: String) {
                let fr = ((o["lang_fr"] as? [[String: Any]])?.first?["value"] as? String) ?? ""
                let en = ((o["weatherDesc"] as? [[String: Any]])?.first?["value"] as? String) ?? ""
                return (fr.isEmpty ? en : fr, en.lowercased())
            }
            var w = WeatherDetail()
            if let c = (j["current_condition"] as? [[String: Any]])?.first {
                w.temp = str(c["temp_C"]) + "°"; w.feels = str(c["FeelsLikeC"]) + "°"
                w.humidity = str(c["humidity"]) + " %"; w.wind = str(c["windspeedKmph"]) + " km/h"
                w.desc = desc(c).fr
            }
            if let a = (j["nearest_area"] as? [[String: Any]])?.first {
                w.place = ((a["areaName"] as? [[String: Any]])?.first?["value"] as? String) ?? ""
            }
            let days = (j["weather"] as? [[String: Any]]) ?? []
            let inFmt = DateFormatter(); inFmt.dateFormat = "yyyy-MM-dd"
            let dayFmt = DateFormatter(); dayFmt.locale = Locale(identifier: "fr_FR"); dayFmt.dateFormat = "EEE"
            let nowH = Calendar.current.component(.hour, from: Date())
            for (di, d) in days.enumerated() {
                let hourly = (d["hourly"] as? [[String: Any]]) ?? []
                let mid = hourly.count > 4 ? hourly[4] : hourly.first ?? [:]
                let label = di == 0 ? "Auj." : inFmt.date(from: str(d["date"])).map { dayFmt.string(from: $0).capitalized } ?? ""
                if di == 0 { w.min = str(d["mintempC"]) + "°"; w.max = str(d["maxtempC"]) + "°" }
                w.days.append(WeatherDay(id: str(d["date"]), label: label, min: str(d["mintempC"]) + "°",
                                         max: str(d["maxtempC"]) + "°", symbol: Self.symbol(for: desc(mid).en)))
                for h in hourly {
                    let hh = (Int(str(h["time"])) ?? 0) / 100
                    if di == 0 && hh < nowH - 1 { continue }
                    guard w.hours.count < 7 else { break }
                    w.hours.append(WeatherHour(id: "\(di)-\(hh)", label: di == 0 && w.hours.isEmpty ? "Maint." : String(format: "%02dh", hh),
                                               temp: str(h["tempC"]) + "°", symbol: Self.symbol(for: desc(h).en)))
                }
            }
            DispatchQueue.main.async { self?.model.weather = w }
        }.resume()
    }

    static func symbol(for c: String) -> String {
        if c.contains("thunder") { return "cloud.bolt.rain.fill" }
        if c.contains("snow") || c.contains("sleet") || c.contains("ice") { return "cloud.snow.fill" }
        if c.contains("rain") || c.contains("drizzle") || c.contains("shower") { return "cloud.rain.fill" }
        if c.contains("fog") || c.contains("mist") || c.contains("haze") { return "cloud.fog.fill" }
        if c.contains("partly") { return "cloud.sun.fill" }
        if c.contains("cloud") || c.contains("overcast") { return "cloud.fill" }
        if c.contains("sun") || c.contains("clear") { return "sun.max.fill" }
        return "cloud.fill"
    }
}
