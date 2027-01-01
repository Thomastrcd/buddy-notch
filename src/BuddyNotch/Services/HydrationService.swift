import AppKit
import Foundation
import IOKit
import CoreGraphics
import SwiftUI

extension Notification.Name {
    /// Posted (object nil) each time water is logged, so buddies can react.
    static let buddyHydrate = Notification.Name("buddyHydrate")
}

struct WaterEntry: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var date: Date
    var ml: Int
}

/// Live break tracking, published on the model.
struct BreakState: Equatable {
    struct Reminder: Equatable, Identifiable { let id = UUID(); let date: Date; let text: String }
    var activeSince: Date?          // start of the current stretch at the Mac; nil while away
    var reminders: [Reminder] = []  // today's reminders, newest first
}

/// Water log and settings, saved in the app defaults. Only today's entries are kept.
final class HydrationStore: ObservableObject {
    static let shared = HydrationStore()
    static let glass = 250
    @Published private(set) var entries: [WaterEntry] {
        didSet { if let d = try? JSONEncoder().encode(entries) { IslandModel.defaults.set(d, forKey: "waterLog") } }
    }
    @Published var goal: Int = { let v = IslandModel.defaults.integer(forKey: "waterGoal"); return v > 0 ? v : 2000 }() {
        didSet { IslandModel.defaults.set(goal, forKey: "waterGoal") }
    }
    @Published var breaksOn: Bool = IslandModel.defaults.object(forKey: "breaksOn") as? Bool ?? true {
        didSet { IslandModel.defaults.set(breaksOn, forKey: "breaksOn") }
    }
    @Published var breakMinutes: Int = { let v = IslandModel.defaults.integer(forKey: "breakMinutes"); return v > 0 ? v : 50 }() {
        didSet { IslandModel.defaults.set(breakMinutes, forKey: "breakMinutes") }
    }
    /// Last time YAZIO's water count went up: counts as a drink for the 2 h reminder.
    var yazioDrink: Date?

    private init() {
        entries = IslandModel.defaults.data(forKey: "waterLog").flatMap { try? JSONDecoder().decode([WaterEntry].self, from: $0) } ?? []
        prune()
    }

    /// Drops entries from previous days (the count resets at local midnight).
    func prune(_ now: Date = Date()) {
        let kept = entries.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }
        if kept != entries { entries = kept }
    }
    func today(_ now: Date) -> [WaterEntry] {
        entries.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.sorted { $0.date > $1.date }
    }
    func localTotal(_ now: Date) -> Int { today(now).reduce(0) { $0 + $1.ml } }
    /// YAZIO's count wins when it has one; the larger of the two so a fresh tap shows before YAZIO syncs
    /// (never the sum: the same glass may be logged in both).
    func total(_ m: IslandModel, _ now: Date) -> Int {
        let local = localTotal(now)
        guard m.yazioState == .ok, m.yazio.water > 0 else { return local }
        return max(Int(m.yazio.water), local)
    }
    func fromYazio(_ m: IslandModel, _ now: Date) -> Bool {
        m.yazioState == .ok && Int(m.yazio.water) >= localTotal(now) && m.yazio.water > 0
    }
    func lastDrink(_ now: Date) -> Date? {
        [today(now).first?.date, yazioDrink.flatMap { Calendar.current.isDate($0, inSameDayAs: now) ? $0 : nil }]
            .compactMap { $0 }.max()
    }

    func add(_ ml: Int = glass) {
        prune()
        entries.append(WaterEntry(date: Date(), ml: ml))
        NotificationCenter.default.post(name: .buddyHydrate, object: nil)
    }
    func undo() {
        guard let last = entries.max(by: { $0.date < $1.date }) else { return }
        delete(last)
    }
    func delete(_ e: WaterEntry) { entries.removeAll { $0.id == e.id } }
}

/// Break and drink reminders from HID idle time, through the island's transient HUD.
final class HydrationService: NotchService {
    private let model: IslandModel
    private let store = HydrationStore.shared
    private static let away: TimeInterval = 5 * 60         // idle this long = a real break
    private static let drinkGap: TimeInterval = 2 * 3600
    private var lastBreakReminder: Date?
    private var lastDrinkReminder: Date?
    private var yazioWater: Double = 0
    init(model: IslandModel) { self.model = model }

    func start() {
        tick()
        Repeating.every(30) { [weak self] in self?.tick() }
    }

    private func tick() {
        let now = Date()
        store.prune(now)
        trackYazio(now)
        var st = model.breaks
        if let day = st.reminders.first?.date, !Calendar.current.isDate(day, inSameDayAs: now) { st.reminders = [] }

        let idle = Self.idleTime(), locked = Self.screenLocked()
        if idle >= Self.away || locked {
            st.activeSince = nil
        } else if st.activeSince == nil {
            st.activeSince = now.addingTimeInterval(-idle)
        }
        defer { if st != model.breaks { model.breaks = st } }
        // Never nag into a call or a locked screen.
        guard !locked, !model.inMeeting, st.activeSince != nil else { return }

        let interval = TimeInterval(store.breakMinutes * 60)
        if store.breaksOn, let since = st.activeSince, now.timeIntervalSince(since) >= interval,
           lastBreakReminder.map({ now.timeIntervalSince($0) >= interval }) ?? true {
            let text = "Pause ? \(Int(now.timeIntervalSince(since) / 60)) min d'affilée"
            if remind(text, icon: "figure.walk", color: Color(red: 0.55, green: 0.85, blue: 0.55)) {
                lastBreakReminder = now
                st.reminders.insert(.init(date: now, text: text), at: 0)
            }
            return
        }

        let hour = Calendar.current.component(.hour, from: now)
        guard (9..<21).contains(hour) else { return }
        let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
        let since = max(store.lastDrink(now) ?? nine, nine)
        if now.timeIntervalSince(since) >= Self.drinkGap, store.total(model, now) < store.goal,
           lastDrinkReminder.map({ now.timeIntervalSince($0) >= Self.drinkGap }) ?? true {
            let text = "Un verre d'eau ?"
            if remind(text, icon: "drop.fill", color: .cyan) {
                lastDrinkReminder = now
                st.reminders.insert(.init(date: now, text: text), at: 0)
            }
        }
    }

    /// True when the HUD actually showed (it skips while a request, a hover or a meeting holds the island).
    private func remind(_ text: String, icon: String, color: Color) -> Bool {
        model.showLevel(LevelHUD(kind: .command, value: 1, muted: false, label: text, icon: icon, color: color), duration: 4)
        return model.level?.label == text
    }

    private func trackYazio(_ now: Date) {
        let w = model.yazioState == .ok ? model.yazio.water : 0
        if w > yazioWater, yazioWater > 0 { store.yazioDrink = now }
        yazioWater = w
    }

    /// Seconds since the last keyboard/mouse/trackpad event (IOHIDSystem's HIDIdleTime, in ns).
    static func idleTime() -> TimeInterval {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard svc != 0 else { return 0 }
        defer { IOObjectRelease(svc) }
        guard let v = IORegistryEntryCreateCFProperty(svc, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return 0 }
        return v.doubleValue / 1_000_000_000
    }
    static func screenLocked() -> Bool {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (d["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }
}
