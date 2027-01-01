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

/// A background source that feeds the island model (music, weather, keys…).
/// Adding one: a final class with `init(model:)` and `start()`, plus one line in `ServiceRegistry.all`.
protocol NotchService: AnyObject {
    init(model: IslandModel)
    func start()
}

enum ServiceRegistry {
    /// Start order.
    static let all: [NotchService.Type] = [
        ClockService.self, MeetingService.self, ScreenshotService.self, SystemKeysService.self, NoticeService.self,
        YazioService.self, GitHubService.self, HevyService.self, MusicService.self, WeatherService.self,
        CalendarService.self, ClipboardService.self, SystemLevelService.self, PowerService.self, RemindersService.self,
        DictationService.self, DevicesService.self, StocksService.self, SystemMonitorService.self, CIService.self, AIUsageService.self, HydrationService.self, DevServersService.self, DayRecapService.self,
    ]
    /// Creates and starts every service; the caller keeps the array alive.
    static func startAll(_ model: IslandModel) -> [NotchService] {
        all.map { type in let s = type.init(model: model); s.start(); return s }
    }
}

/// Repeating main-run-loop timer that also fires while menus or drags track (`.common` modes).
enum Repeating {
    @discardableResult
    static func every(_ interval: TimeInterval, _ block: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: interval, repeats: true) { _ in block() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }
}

/// Minute-level clock for the widgets and the meeting pill.
final class ClockService: NotchService {
    private let model: IslandModel
    init(model: IslandModel) { self.model = model }
    func start() { Repeating.every(20) { [model] in model.clock = Date() } }
}
