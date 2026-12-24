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

final class RemindersService: NotchService {
    private let model: IslandModel
    private let store = EKEventStore()
    init(model: IslandModel) { self.model = model }

    func start() {
        model.completeReminder = { [weak self] id in self?.complete(id) }
        model.addReminder = { [weak self] title in self?.add(title) }
        store.requestFullAccessToReminders { [weak self] granted, err in
            notchLog("reminders access granted=\(granted) \(err?.localizedDescription ?? "")")
            guard granted, let self else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(self.changed),
                                                   name: .EKEventStoreChanged, object: self.store)
            self.fetch()
        }
    }

    @objc private func changed() { fetch() }

    private func fetch() {
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: pred) { [weak self] list in
            let items = (list ?? [])
                .sorted {
                    let a = $0.dueDateComponents?.date ?? .distantFuture, b = $1.dueDateComponents?.date ?? .distantFuture
                    return a != b ? a < b : ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast)
                }
                .prefix(20)
                .map { ReminderItem(id: $0.calendarItemIdentifier, title: $0.title ?? "", due: $0.dueDateComponents?.date) }
            DispatchQueue.main.async { self?.model.reminders = Array(items) }
        }
    }

    private func add(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let list = store.defaultCalendarForNewReminders() else { return }
        let r = EKReminder(eventStore: store)
        r.title = t; r.calendar = list
        do { try store.save(r, commit: true) } catch { notchLog("reminder add failed: \(error)") }
        fetch()
    }

    private func complete(_ id: String) {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = true
        do { try store.save(r, commit: true) } catch { notchLog("reminder save failed: \(error)") }
        model.reminders.removeAll { $0.id == id }
    }
}
