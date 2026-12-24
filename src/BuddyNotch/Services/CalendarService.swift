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

final class CalendarService: NotchService {
    private let model: IslandModel
    private let store = EKEventStore()
    private var timer: Timer?
    init(model: IslandModel) { self.model = model }

    func start() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { [weak self] in
                self?.fetch()
                self?.timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                    self?.fetch()
                }
            }
        }
    }

    private func fetch() {
        let now = Date()
        let end = Calendar.current.date(byAdding: .hour, value: 24, to: now)!
        let next = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .first
        let soon = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: now))!
        model.events = store.events(matching: store.predicateForEvents(withStart: Calendar.current.startOfDay(for: now),
                                                                       end: soon, calendars: nil))
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(12)
            .map { CalEvent(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "", start: $0.startDate,
                            end: $0.endDate, allDay: $0.isAllDay, location: $0.location ?? "",
                            color: Color(nsColor: $0.calendar?.color ?? .systemBlue)) }
        if let next {
            let fmt = DateFormatter(); fmt.dateFormat = "HH:mm"
            model.nextEvent = NextEvent(time: fmt.string(from: next.startDate), title: next.title ?? "")
        } else {
            model.nextEvent = nil
        }
    }
}
