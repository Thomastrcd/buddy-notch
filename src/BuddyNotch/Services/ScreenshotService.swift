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

/// Watches the screenshot folder; new shots hang on the cord.
final class ScreenshotService: NotchService {
    private let model: IslandModel
    private var source: DispatchSourceFileSystemObject?
    private var seen = Set<String>()
    private let dir: URL
    private static let prefixes = ["Capture d’écran", "Capture d'écran", "Screenshot", "Enregistrement de l’écran", "Screen Recording"]

    init(model: IslandModel) {
        self.model = model
        let loc = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        dir = URL(fileURLWithPath: NSString(string: loc ?? "~/Desktop").expandingTildeInPath, isDirectory: true)
    }

    private let queue = DispatchQueue(label: "notch.screenshots")

    /// Off the main thread: the first access to Desktop/Documents waits for the macOS privacy prompt.
    func start() {
        queue.async { [weak self] in self?.watch(); self?.watchDownloads() }
        Self.applyInstant(model.on(.instantShots))
    }

    /// No floating thumbnail: the file is written at once, so the shot is on the cord immediately.
    static func applyInstant(_ on: Bool) {
        let domain = "com.apple.screencapture" as CFString
        CFPreferencesSetAppValue("show-thumbnail" as CFString, (!on) as CFBoolean, domain)
        CFPreferencesAppSynchronize(domain)
    }

    // AirDrop: files land in ~/Downloads with a quarantine set by sharingd.
    private var dlSource: DispatchSourceFileSystemObject?
    private var dlSeen = Set<String>()
    private let downloads = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads", isDirectory: true)

    private func watchDownloads() {
        dlSeen = Set(((try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []))
        let fd = open(downloads.path, O_EVTONLY)
        guard fd >= 0 else { notchLog("airdrop: cannot watch Downloads"); return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        src.setEventHandler { [weak self] in self?.queue.asyncAfter(deadline: .now() + 1.0) { self?.scanDownloads() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        dlSource = src
        notchLog("airdrop: watching Downloads")
    }

    private func scanDownloads() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []
        for name in names where !dlSeen.contains(name) {
            dlSeen.insert(name)
            guard !name.hasPrefix("."), !name.hasSuffix(".download"), !name.hasSuffix(".crdownload") else { continue }
            let url = downloads.appendingPathComponent(name)
            guard Self.quarantineAgent(url).lowercased().contains("sharingd") else { continue }
            notchLog("airdrop received")
            let shot = Shot(url: url, thumb: NSWorkspace.shared.icon(forFile: url.path), airdrop: true)
            DispatchQueue.main.async { [model] in if model.on(.airdropCord) { model.addShot(shot) } }
            Self.quickLook(url) { [model] img in
                DispatchQueue.main.async { [model] in
                    if let i = model.shots.firstIndex(where: { $0.id == shot.id }) { model.shots[i].thumb = img }
                }
            }
        }
    }

    private static func quarantineAgent(_ url: URL) -> String {
        var buf = [CChar](repeating: 0, count: 512)
        let n = getxattr(url.path, "com.apple.quarantine", &buf, buf.count - 1, 0, 0)
        guard n > 0 else { return "" }
        let parts = String(cString: buf).split(separator: ";", omittingEmptySubsequences: false)
        return parts.count > 2 ? String(parts[2]) : ""
    }

    /// QuickLook thumbnail (images, videos: a frame, documents).
    static func quickLook(_ url: URL, _ done: @escaping (NSImage) -> Void) {
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 320, height: 220), scale: 2,
                                               representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            if let rep { done(rep.nsImage) }
        }
    }

    private func watch() {
        seen = Set(list().map(\.path))
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { notchLog("screenshots: cannot watch \(dir.path)"); return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        src.setEventHandler { [weak self] in
            // The file is renamed into place a moment after the event.
            self?.queue.asyncAfter(deadline: .now() + 0.6) { self?.scan() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
        notchLog("screenshots: watching \(dir.path)")
    }

    private func list() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey],
                                                      options: [.skipsHiddenFiles])) ?? []
    }

    private func scan() {
        let now = Date()
        for url in list() where !seen.contains(url.path) {
            seen.insert(url.path)
            let name = url.lastPathComponent
            guard Self.prefixes.contains(where: { name.hasPrefix($0) }) else { continue }
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? now
            guard now.timeIntervalSince(created) < 10 else { continue }
            let thumb = NSImage(contentsOf: url).map { ScreenshotService.thumbnail($0) }
                ?? NSWorkspace.shared.icon(forFile: url.path)
            notchLog("screenshot \(name)")
            let shot = Shot(url: url, thumb: thumb)
            DispatchQueue.main.async { [model] in if model.on(.screenshots) { model.addShot(shot) } }
            if shot.isVideo {   // screen recording: a frame instead of the file icon
                Self.quickLook(url) { [model] img in
                    DispatchQueue.main.async { [model] in
                        if let i = model.shots.firstIndex(where: { $0.id == shot.id }) { model.shots[i].thumb = img }
                    }
                }
            }
        }
        // Drop shots whose file is gone.
        DispatchQueue.main.async { [model] in
            model.shots.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
        }
    }

    static func thumbnail(_ img: NSImage, max side: CGFloat = 320) -> NSImage {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return img }
        let k = min(1, side / Swift.max(s.width, s.height))
        let size = NSSize(width: s.width * k, height: s.height * k)
        let out = NSImage(size: size)
        out.lockFocus()
        img.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        out.unlockFocus()
        return out
    }
}
