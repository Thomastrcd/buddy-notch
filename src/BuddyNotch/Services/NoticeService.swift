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

/// Mirrors new notification banners (read through Accessibility from the Notification Center
/// process; there is no public API). Best effort: the banner layout is private and may change.
final class NoticeService: NotchService {
    private let model: IslandModel
    private var seen = Set<String>()
    private var primed = false
    init(model: IslandModel) { self.model = model }

    func start() {
        // Fast: the database check is a stat() until something changes, so the mirror lands with the banner.
        Repeating.every(0.25) { [weak self] in self?.poll() }
    }

    // Notification Center database (needs Full Disk Access); used when Accessibility isn't granted.
    private static let dbPath = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.usernoted/db2/db"
    private var lastRec: Int64 = -1
    private var lastDBPoll = Date.distantPast

    private var lastMTime: Date?
    private var lastAXPoll = Date.distantPast
    private func pollDB() {
        guard Date().timeIntervalSince(lastDBPoll) >= 0.2 else { return }
        lastDBPoll = Date()
        // Cheap check: only open SQLite when the database (or its WAL) changed.
        let fm = FileManager.default
        let m1 = (try? fm.attributesOfItem(atPath: Self.dbPath + "-wal"))?[.modificationDate] as? Date
        let m2 = (try? fm.attributesOfItem(atPath: Self.dbPath))?[.modificationDate] as? Date
        let mtime = max(m1 ?? .distantPast, m2 ?? .distantPast)
        if lastRec >= 0, let last = lastMTime, mtime <= last { return }
        lastMTime = mtime
        var db: OpaquePointer?
        guard sqlite3_open_v2(Self.dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if !model.noticeNeedsAccess { notchLog("notices: notification database not readable (Full Disk Access)") }
            model.noticeNeedsAccess = true
            sqlite3_close(db); return
        }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        let sql = "select r.rec_id, a.identifier, r.data from record r join app a on a.app_id = r.app_id where r.rec_id > ? order by r.rec_id"
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
            model.noticeNeedsAccess = true; return
        }
        defer { sqlite3_finalize(st) }
        model.noticeNeedsAccess = false
        sqlite3_bind_int64(st, 1, max(lastRec, 0))
        var fresh: [Notice] = []
        var maxID = lastRec
        while sqlite3_step(st) == SQLITE_ROW {
            let id = sqlite3_column_int64(st, 0)
            maxID = max(maxID, id)
            guard lastRec >= 0 else { continue }   // first poll: only remember where we are
            let bundle = sqlite3_column_text(st, 1).map { String(cString: $0) } ?? ""
            guard let blob = sqlite3_column_blob(st, 2) else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(st, 2)))
            guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let req = plist["req"] as? [String: Any] else { continue }
            let title = req["titl"] as? String ?? "", sub = req["subt"] as? String ?? "", body = req["body"] as? String ?? ""
            guard !(title.isEmpty && body.isEmpty), bundle != Bundle.main.bundleIdentifier else { continue }
            let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            let name = appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? ""
            fresh.append(Notice(title: title.isEmpty ? name : title, body: body, app: name,
                                bundle: appURL == nil ? nil : bundle, subtitle: sub))
        }
        if lastRec < 0 { lastRec = max(maxID, 0); return }
        lastRec = maxID
        if let n = fresh.last {
            notchLog("notice from \(n.bundle ?? "?")")
            model.showNotice(n)
        }
    }

    private func poll() {
        guard model.on(.appNotices) else { return }
        // Database first (cheap, needs Full Disk Access); the AX tree walk only as a fallback.
        if !model.noticeNeedsAccess || !AXTrust.granted { pollDB(); if !model.noticeNeedsAccess || !AXTrust.granted { return } }
        // The Accessibility walk is heavier: once a second is enough for this fallback.
        guard Date().timeIntervalSince(lastAXPoll) >= 1 else { return }
        lastAXPoll = Date()
        guard model.on(.appNotices), AXTrust.granted,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
        else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var current = Set<String>()
        var fresh: [[String]] = []
        for win in children(root, kAXWindowsAttribute) {
            for banner in banners(win, depth: 0) {
                let texts = staticTexts(banner, depth: 0)
                guard !texts.isEmpty, texts.count <= 6 else { continue }   // skip the full Notification Center list
                let key = texts.joined(separator: "\u{1F}")
                current.insert(key)
                if !seen.contains(key) { fresh.append(texts) }
            }
        }
        if primed, fresh.count == 1, let t = fresh.first {
            notchLog("notice \(t.joined(separator: " | ").prefix(100))")
            model.showNotice(Notice(title: t[0], body: t.dropFirst().joined(separator: " — ")))
        }
        seen = current
        primed = true
    }

    private func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private func children(_ e: AXUIElement, _ name: String = kAXChildrenAttribute) -> [AXUIElement] {
        (attr(e, name) as? [AXUIElement]) ?? []
    }

    /// Banner = an AXGroup that has static texts and an AXPress action (clickable notification).
    private func banners(_ e: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth < 8 else { return [] }
        var out: [AXUIElement] = []
        for c in children(e) {
            let role = attr(c, kAXRoleAttribute) as? String
            var names: CFArray?
            let pressable = AXUIElementCopyActionNames(c, &names) == .success
                && ((names as? [String]) ?? []).contains(kAXPressAction as String)
            if role == kAXGroupRole as String && pressable { out.append(c) }
            else { out += banners(c, depth: depth + 1) }
        }
        return out
    }

    private func staticTexts(_ e: AXUIElement, depth: Int) -> [String] {
        guard depth < 6 else { return [] }
        var out: [String] = []
        for c in children(e) {
            if (attr(c, kAXRoleAttribute) as? String) == kAXStaticTextRole as String,
               let v = attr(c, kAXValueAttribute) as? String, !v.isEmpty { out.append(v) }
            else { out += staticTexts(c, depth: depth + 1) }
        }
        return out
    }
}
