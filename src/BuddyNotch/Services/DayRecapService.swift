import AppKit
import SwiftUI
import EventKit
import Foundation

/// One day of activity, persisted in `IslandModel.defaults` under `dayRecap.yyyy-MM-dd`.
struct DayRecap: Codable, Equatable {
    struct Span: Codable, Equatable { var start: Date; var end: Date }
    var day: String
    var turns = 0
    var turnSeconds: Double = 0
    var tools = 0
    var spans: [Span] = []                 // agent turns (timeline)
    var cwds: [String] = []                // folders to scan for commits
    var commits = 0
    var commitTimes: [Date] = []
    var callSeconds: Double = 0            // mic / camera in use
    var meetings = 0
    var meetingSeconds: Double = 0
    var meetingSpans: [Span] = []
    var music: [String: Double] = [:]      // "title — artist": seconds played
    var kcal: Double = 0
    var meals = 0
    var workout: String?
    var workoutSpan: Span?
    var hudShown = false

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func load(_ day: String) -> DayRecap {
        guard let d = IslandModel.defaults.data(forKey: "dayRecap." + day),
              let r = try? JSONDecoder().decode(DayRecap.self, from: d) else { return DayRecap(day: day) }
        return r
    }
    static var today: DayRecap { load(key(Date())) }
    static var yesterday: DayRecap? {
        guard let y = Calendar.current.date(byAdding: .day, value: -1, to: Date()) else { return nil }
        let k = key(y)
        return IslandModel.defaults.data(forKey: "dayRecap." + k) == nil ? nil : load(k)
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { IslandModel.defaults.set(d, forKey: "dayRecap." + day) }
    }
    var topTrack: (name: String, seconds: Double)? {
        music.max { $0.value < $1.value }.flatMap { $0.value >= 60 ? ($0.key, $0.value) : nil }
    }
    var isEmpty: Bool { turns == 0 && commits == 0 && meetings == 0 && callSeconds < 60 && workout == nil && kcal == 0 }

    /// Recap time, minutes after midnight (default 18:00).
    static var hudAt: Int {
        get { IslandModel.defaults.object(forKey: "dayRecapAt") as? Int ?? 18 * 60 }
        set { IslandModel.defaults.set(newValue, forKey: "dayRecapAt") }
    }
}

extension IslandModel {
    /// Called once per finished agent turn (see agentEvent).
    func recordTurn(start: Date, end: Date, tools: Int, cwd: String) {
        var r = dayRecap.day == DayRecap.key(end) ? dayRecap : DayRecap(day: DayRecap.key(end))
        r.turns += 1
        r.turnSeconds += max(0, end.timeIntervalSince(start))
        r.tools += tools
        r.spans.append(.init(start: start, end: end))
        if r.spans.count > 300 { r.spans.removeFirst(r.spans.count - 300) }
        if !cwd.isEmpty && !r.cwds.contains(cwd) { r.cwds.append(cwd) }
        dayRecap = r
    }
}

/// Feeds the daily recap: call and music time, today's meetings, workout, calories, commits, evening HUD.
final class DayRecapService: NotchService {
    private let model: IslandModel
    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "notch.dayrecap")
    private var lastTick = Date()
    private var lastScan = Date.distantPast
    private var scanning = false
    static let hudText = "Ta journée est prête ✦"
    init(model: IslandModel) { self.model = model }

    func start() {
        tick()
        Repeating.every(20) { [weak self] in self?.tick() }
    }

    private func tick() {
        let now = Date()
        let dt = min(60, now.timeIntervalSince(lastTick))   // sleep gaps don't count
        lastTick = now
        var r = model.dayRecap.day == DayRecap.key(now) ? model.dayRecap : DayRecap(day: DayRecap.key(now))
        if model.inMeeting { r.callSeconds += dt }
        let mu = model.music
        if mu.playing && !mu.title.isEmpty {
            let k = mu.artist.isEmpty ? mu.title : "\(mu.title) — \(mu.artist)"
            r.music[k, default: 0] += dt
        }
        if let w = model.hevy.recent.first(where: { Calendar.current.isDate($0.start, inSameDayAs: now) }) {
            r.workout = w.title
            r.workoutSpan = .init(start: w.start, end: w.start.addingTimeInterval(w.duration))
        }
        if model.yazioState == .ok && model.yazio.kcal > 0 {
            r.kcal = model.yazio.kcal
            r.meals = model.yazio.meals.filter { $0.kcal > 0 }.count
        }
        meetings(&r, now)
        hud(&r, now)
        if r != model.dayRecap { model.dayRecap = r }
        if now.timeIntervalSince(lastScan) > 300 { scanCommits() }
    }

    /// Today's started calendar events (not all-day, not declined), overlaps merged for the total.
    private func meetings(_ r: inout DayRecap, _ now: Date) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let day = Calendar.current.startOfDay(for: now)
        let evs = store.events(matching: store.predicateForEvents(withStart: day, end: now, calendars: nil))
            .filter { !$0.isAllDay && $0.status != .canceled && $0.startDate <= now && $0.endDate > $0.startDate }
            .filter { ev in !(ev.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
            .sorted { $0.startDate < $1.startDate }
        var spans: [DayRecap.Span] = []
        for e in evs {
            let s = max(e.startDate, day), end = min(e.endDate, now)
            if let last = spans.last, s <= last.end { spans[spans.count - 1].end = max(last.end, end) }
            else { spans.append(.init(start: s, end: end)) }
        }
        r.meetings = evs.count
        r.meetingSpans = spans
        r.meetingSeconds = spans.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    /// Once a day after the set time: HUD while closed, highlighted card either way.
    private func hud(_ r: inout DayRecap, _ now: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        guard !r.hudShown, (c.hour ?? 0) * 60 + (c.minute ?? 0) >= DayRecap.hudAt, !r.isEmpty else { return }
        model.dayRecapReady = true
        if model.hovering { r.hudShown = true; return }   // the open island shows the highlighted card
        model.showLevel(LevelHUD(kind: .command, value: 1, muted: false, label: Self.hudText, icon: "sparkles",
                                 color: model.theme.tokens.accent), duration: 3.5)
        if model.level?.label == Self.hudText { r.hudShown = true }
    }

    /// `git log` since midnight by the repo's user.email, over today's agent folders. Off the main thread.
    private func scanCommits() {
        guard !scanning else { return }
        lastScan = Date()
        let dirs = Array(Set(model.dayRecap.cwds + model.sessions.map(\.cwd)).filter { !$0.isEmpty }).prefix(20)
        guard !dirs.isEmpty else { return }
        scanning = true
        let day = Calendar.current.startOfDay(for: Date())
        let since = "@\(Int(day.timeIntervalSince1970))"
        queue.async { [weak self] in
            var seen: [String: Date] = [:]
            for dir in dirs where FileManager.default.fileExists(atPath: dir) {
                guard let email = Self.git(["-C", dir, "config", "user.email"])?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty,
                      let out = Self.git(["-C", dir, "log", "--all", "--no-merges", "--since=\(since)",
                                          "--author=\(email)", "--format=%H %ct"]) else { continue }
                for line in out.split(separator: "\n") {
                    let p = line.split(separator: " ")
                    if p.count == 2, let t = Double(p[1]) { seen[String(p[0])] = Date(timeIntervalSince1970: t) }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanning = false
                let times = seen.values.filter { $0 >= day }.sorted()
                var r = self.model.dayRecap
                guard r.day == DayRecap.key(day), r.commits != times.count || r.commitTimes != times else { return }
                r.commits = times.count; r.commitTimes = times
                self.model.dayRecap = r
            }
        }
    }

    private static func git(_ args: [String], timeout: TimeInterval = 5) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = args
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        kill.cancel()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
