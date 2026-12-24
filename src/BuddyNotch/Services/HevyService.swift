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

/// Hevy workouts through the official API (Hevy Pro key).
final class HevyService: NotchService {
    private let model: IslandModel
    private static let api = "https://api.hevyapp.com/v1"
    private var last = Date.distantPast
    init(model: IslandModel) { self.model = model }

    /// Key of a Claude Desktop MCP server (`HEVY_API_KEY`), else the one saved in the Keychain.
    private var key: String? {
        if let k = Keychain.get("hevy.key"), !k.isEmpty { return k }
        let path = NSHomeDirectory() + "/Library/Application Support/Claude/claude_desktop_config.json"
        guard let data = FileManager.default.contents(atPath: path),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = j["mcpServers"] as? [String: Any] else { return nil }
        for (_, v) in servers {
            if let k = ((v as? [String: Any])?["env"] as? [String: Any])?["HEVY_API_KEY"] as? String, !k.isEmpty { return k }
        }
        return nil
    }

    func start() {
        model.hevyRefresh = { [weak self] in
            guard let self, Date().timeIntervalSince(self.last) > 300 else { return }
            self.fetch()
        }
        model.hevySaveKey = { [weak self] in
            guard let self else { return }
            let k = self.model.hevyKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty else { return }
            Keychain.set("hevy.key", k); self.model.hevyKeyInput = ""; self.fetch()
        }
        fetch()
        Repeating.every(1800) { [weak self] in self?.fetch() }
    }

    private func get(_ path: String, _ key: String, _ done: @escaping ([String: Any]?) -> Void) {
        var req = URLRequest(url: URL(string: Self.api + path)!)
        req.setValue(key, forHTTPHeaderField: "api-key")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code != 200 { notchLog("hevy \(path.prefix(30)) HTTP \(code)") }
            done(code == 200 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } : nil)
        }.resume()
    }

    private func fetch() {
        last = Date()
        guard let key else { model.hevyState = .disconnected; return }
        if model.hevy.recent.isEmpty { model.hevyState = .loading }
        let group = DispatchGroup()
        var pages: [[String: Any]] = []
        var total = 0
        var routines: [(String, String)] = []
        let lock = NSLock()
        for page in 1...2 {   // 20 most recent workouts (API max 10 per page)
            group.enter()
            get("/workouts?page=\(page)&pageSize=10", key) { j in
                lock.lock(); pages += ((j?["workouts"] as? [[String: Any]]) ?? []); lock.unlock(); group.leave()
            }
        }
        group.enter()
        get("/workouts/count", key) { j in total = j?["workout_count"] as? Int ?? 0; group.leave() }
        group.enter()
        get("/routines?page=1&pageSize=10", key) { j in
            routines = ((j?["routines"] as? [[String: Any]]) ?? []).compactMap { r in
                guard let id = r["id"] as? String, let t = r["title"] as? String else { return nil }
                return (id, t)
            }
            group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            if pages.isEmpty && total == 0 { self.model.hevyState = .error("Hevy refuse la clé d'API"); return }
            let iso = ISO8601DateFormatter()
            let workouts = pages.compactMap { Self.workout($0, iso) }.sorted { $0.start > $1.start }
            self.model.hevy = HevyData(recent: workouts, total: total, routines: routines.map { (id: $0.0, title: $0.1) })
            self.model.hevyState = .ok
        }
    }

    static func workout(_ w: [String: Any], _ iso: ISO8601DateFormatter) -> HevyWorkout? {
        guard let id = w["id"] as? String, let start = (w["start_time"] as? String).flatMap({ iso.date(from: $0) }) else { return nil }
        let end = (w["end_time"] as? String).flatMap { iso.date(from: $0) } ?? start
        var volume = 0.0, sets = 0
        var exercises: [HevyExercise] = []
        for (i, e) in ((w["exercises"] as? [[String: Any]]) ?? []).enumerated() {
            let ss = (e["sets"] as? [[String: Any]]) ?? []
            var best: (Double, Int)? = nil
            for st in ss where (st["type"] as? String) != "warmup" {
                sets += 1
                let kg = (st["weight_kg"] as? NSNumber)?.doubleValue ?? 0, reps = (st["reps"] as? NSNumber)?.intValue ?? 0
                volume += kg * Double(reps)
                if best == nil || kg > best!.0 || (kg == best!.0 && reps > best!.1) { best = (kg, reps) }
            }
            let bestText: String
            if let b = best, b.0 > 0 { bestText = String(format: b.0 == b.0.rounded() ? "%.0f kg × %d" : "%.1f kg × %d", b.0, b.1) }
            else if let b = best, b.1 > 0 { bestText = "\(b.1) reps" }
            else { bestText = "" }
            exercises.append(HevyExercise(id: i, title: e["title"] as? String ?? "", sets: ss.count, best: bestText))
        }
        return HevyWorkout(id: id, title: w["title"] as? String ?? "Séance", start: start, duration: end.timeIntervalSince(start),
                           volume: volume, sets: sets, routineID: w["routine_id"] as? String, exercises: exercises)
    }
}
