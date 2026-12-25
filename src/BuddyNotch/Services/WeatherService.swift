import CoreLocation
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

/// The Mac's position (Location Services), asked once; nil until granted.
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var coordinate: CLLocationCoordinate2D?
    var onUpdate: (() -> Void)?
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }
    func request() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorized: manager.requestLocation()
        default: break
        }
    }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedAlways || m.authorizationStatus == .authorized { m.requestLocation() }
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let c = l.last?.coordinate else { return }
        let changed = coordinate.map { abs($0.latitude - c.latitude) + abs($0.longitude - c.longitude) > 0.05 } ?? true
        coordinate = c
        if changed { onUpdate?() }
    }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { notchLog("location: \(e.localizedDescription)") }
}

final class WeatherService: NotchService {
    private let model: IslandModel
    private let location = LocationProvider()
    init(model: IslandModel) { self.model = model }

    func start() {
        model.weatherReload = { [weak self] in self?.fetch() }
        location.onUpdate = { [weak self] in self?.fetch() }
        if model.weatherCity.isEmpty { location.request() }
        fetch()
        Timer.scheduledTimer(withTimeInterval: 1_800, repeats: true) { [weak self] _ in
            if self?.model.weatherCity.isEmpty == true { self?.location.request() }
            self?.fetch()
        }
    }

    /// wttr.in place: the chosen city, else the Mac's coordinates, else "" (wttr.in guesses from the IP).
    private var place: String {
        let city = model.weatherCity.trimmingCharacters(in: .whitespaces)
        if !city.isEmpty { return city.replacingOccurrences(of: " ", with: "+").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "" }
        if let c = location.coordinate { return String(format: "%.3f,%.3f", c.latitude, c.longitude) }
        return ""
    }

    private func fetch() {
        notchLog("weather: place=\(place.isEmpty ? "(IP)" : place)")
        fetchDetail()
        guard let url = URL(string: "https://wttr.in/\(place)?format=%t|%C") else { return }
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
        guard let url = URL(string: "https://wttr.in/\(place)?format=j1&lang=fr") else { return }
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
