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

struct MusicInfo: Equatable {
    var title = ""
    var artist = ""
    var playing = false
    var artwork: NSImage?
    var app = "Music"
    var album = ""
    var volume: Double = -1       // app volume 0…100, -1 unknown
    var position: Double = 0      // seconds, at `at`
    var duration: Double = 0      // seconds (0 = unknown)
    var at = Date()
    func elapsed(_ now: Date) -> Double {
        let e = playing ? position + now.timeIntervalSince(at) : position
        return duration > 0 ? min(duration, max(0, e)) : max(0, e)
    }
}

struct NextEvent: Equatable { let time: String; let title: String }

struct YazioMeal: Identifiable, Equatable { let id: String; let title: String; let kcal: Double; let goal: Double }
struct YazioDay: Equatable {
    var kcal: Double = 0, kcalGoal: Double = 0
    var protein: Double = 0, proteinGoal: Double = 0
    var carb: Double = 0, carbGoal: Double = 0
    var fat: Double = 0, fatGoal: Double = 0
    var water: Double = 0, waterGoal: Double = 0
    var steps: Double = 0, stepsGoal: Double = 0
    var activity: Double = 0
    var weight: Double = 0, startWeight: Double = 0, weightGoal: Double = 0
    var meals: [YazioMeal] = []
    var remaining: Double { kcalGoal - kcal }
}
enum YazioState: Equatable { case disconnected, loading, ok, error(String) }

struct HevyExercise: Identifiable, Equatable { let id: Int; let title: String; let sets: Int; let best: String }
struct HevyWorkout: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let duration: TimeInterval
    let volume: Double          // kg × reps of weighted sets
    let sets: Int
    let routineID: String?
    let exercises: [HevyExercise]
}
struct HevyData: Equatable {
    var recent: [HevyWorkout] = []
    var total = 0
    var routines: [(id: String, title: String)] = []
    static func == (a: HevyData, b: HevyData) -> Bool {
        a.recent == b.recent && a.total == b.total && a.routines.map(\.id) == b.routines.map(\.id)
    }
    var last: HevyWorkout? { recent.first }
    private static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.locale = Locale(identifier: "fr_FR"); return c }
    var week: [HevyWorkout] {
        guard let start = Self.cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        return recent.filter { $0.start >= start }
    }
    /// Monday…Sunday: trained that day this week?
    var weekDays: [Bool] {
        let c = Self.cal
        guard let start = c.dateInterval(of: .weekOfYear, for: Date())?.start else { return Array(repeating: false, count: 7) }
        return (0..<7).map { i in
            let d = c.date(byAdding: .day, value: i, to: start)!
            return week.contains { c.isDate($0.start, inSameDayAs: d) }
        }
    }
    var todayIndex: Int { (Self.cal.component(.weekday, from: Date()) + 5) % 7 }
    /// Routine done least recently (or never) among the recent workouts.
    var nextRoutine: String? {
        guard !routines.isEmpty else { return nil }
        func lastDone(_ id: String) -> Date { recent.first { $0.routineID == id }?.start ?? .distantPast }
        return routines.min { lastDone($0.id) < lastDone($1.id) }?.title
    }
}

struct GHRepo: Identifiable, Equatable {
    let id: String          // owner/name
    let url: String
    let stars: Int
    let prs: Int
    let issues: Int
    let ci: String?         // SUCCESS, FAILURE, ERROR, PENDING, EXPECTED
    let message: String
    let pushed: Date?
    var name: String { id.split(separator: "/").last.map(String.init) ?? id }
    var ciColor: Color {
        switch ci {
        case "SUCCESS": return .green
        case "FAILURE", "ERROR": return .red
        case "PENDING", "EXPECTED": return .orange
        default: return Color.white.opacity(0.3)
        }
    }
}

struct CalEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let location: String
    let color: Color
}

struct WeatherHour: Equatable, Identifiable { let id: String; let label: String; let temp: String; let symbol: String }
struct WeatherDay: Equatable, Identifiable { let id: String; let label: String; let min: String; let max: String; let symbol: String }
struct WeatherDetail: Equatable {
    var place = ""
    var desc = ""
    var temp = ""
    var feels = ""
    var humidity = ""
    var wind = ""
    var min = ""
    var max = ""
    var hours: [WeatherHour] = []
    var days: [WeatherDay] = []
}

enum ClipKind: Equatable { case text(String), image(thumb: NSImage, full: NSImage), files([URL]) }

struct ClipItem: Identifiable, Equatable {
    let id = UUID()
    let kind: ClipKind
    let key: String
    var date = Date()

    var preview: String {
        switch kind {
        case .text(let s):
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
        case .image: return "Image"
        case .files(let u):
            return u.count == 1 ? u[0].lastPathComponent : "\(u.count) fichiers"
        }
    }
}

enum IslandTab { case home, clipboard, shelf, tools }

struct Shot: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var thumb: NSImage
    let date = Date()
    var airdrop = false
    var isVideo: Bool { (UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie)) ?? false }
}
enum ToolTab: String, CaseIterable { case calculator, pomodoro, prompter }
