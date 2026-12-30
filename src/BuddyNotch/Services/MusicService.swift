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

final class MusicService: NotchService {
    private let model: IslandModel
    private let queue = DispatchQueue(label: "notch.music")
    private var app = "Music"
    private var lastTitle = ""

    init(model: IslandModel) { self.model = model }

    func start() {
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(onPlayerInfo(_:)), name: NSNotification.Name(name), object: nil)
        }
        model.musicAction = { [weak self] cmd in
            self?.send(cmd)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.queryNow() }
        }
        model.musicRefresh = { [weak self] in self?.queryNow() }
        model.musicSeek = { [weak self] t in self?.seek(t) }
        model.musicVolume = { [weak self] v in self?.send("set sound volume to \(Int(v))") }
        queryNow()
    }

    private func isRunning(_ bundle: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundle }
    }

    @objc private func onPlayerInfo(_ n: Notification) {
        guard let info = n.userInfo else { return }
        let from = n.name.rawValue.contains("spotify") ? "Spotify" : "Music"
        let playing = (info["Player State"] as? String) == "Playing"
        // Both apps open: the one that plays is the one shown and controlled; the other one pausing or
        // stopping doesn't take over.
        guard playing || from == app || current() != app else { return }
        app = from
        apply(playing: playing, title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "")
        queryNow()   // notifications carry no position
    }

    private func apply(playing: Bool, title: String, artist: String, position: Double? = nil, duration: Double? = nil) {
        let app = self.app
        DispatchQueue.main.async { [self] in
            model.music.app = app
            if let position { model.music.position = position; model.music.at = Date() }
            else if model.music.playing && !playing {   // paused: freeze the clock
                model.music.position = model.music.elapsed(Date()); model.music.at = Date()
            }
            if let duration { model.music.duration = duration }
            model.music.playing = playing
            model.music.title = title
            model.music.artist = artist
            if title != lastTitle {
                lastTitle = title
                model.music.artwork = nil
                fetchArtwork()
            }
        }
    }

    /// The player shown and controlled: the one that last played (still running), else whichever runs.
    private func current() -> String? {
        let bundle = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]
        if let b = bundle[app], isRunning(b) { return app }
        return isRunning("com.spotify.client") ? "Spotify" : isRunning("com.apple.Music") ? "Music" : nil
    }

    private func queryNow() {
        guard let app = current() else { return }
        self.app = app
        queue.async { [weak self] in
            let src = """
            tell application "\(app)"
            return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & (player position as string) & "|||" & (duration of current track as string) & "|||" & (album of current track) & "|||" & (sound volume as string)
            end tell
            """
            var err: NSDictionary?
            let r = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue ?? ""
            let p = r.components(separatedBy: "|||")
            guard p.count == 7 else { return }
            let album = p[5], vol = Double(p[6]) ?? -1
            DispatchQueue.main.async { self?.model.music.album = album; self?.model.music.volume = vol }
            let num = { (x: String) in Double(x.replacingOccurrences(of: ",", with: ".")) }
            var dur = num(p[4])
            if app == "Spotify", let d = dur { dur = d / 1000 }   // Spotify: milliseconds
            self?.apply(playing: p[0] == "playing", title: p[1], artist: p[2], position: num(p[3]), duration: dur)
        }
    }

    private func fetchArtwork() {
        let app = self.app
        let bundle = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        guard isRunning(bundle) else { return }
        queue.async { [weak self] in
            var err: NSDictionary?
            if app == "Spotify" {
                let s = "tell application \"Spotify\" to return artwork url of current track"
                guard let u = NSAppleScript(source: s)?.executeAndReturnError(&err).stringValue,
                      let url = URL(string: u) else { return }
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    guard let data, let img = NSImage(data: data) else { return }
                    DispatchQueue.main.async { self?.model.music.artwork = img }
                }.resume()
            } else {
                let s = "tell application \"Music\" to return raw data of artwork 1 of current track"
                guard let d = NSAppleScript(source: s)?.executeAndReturnError(&err).data as Data?,
                      let img = NSImage(data: d) else { return }
                DispatchQueue.main.async { self?.model.music.artwork = img }
            }
        }
    }

    private func seek(_ seconds: Double) {
        let app = current() ?? "Music"
        let t = String(format: "%.2f", seconds).replacingOccurrences(of: ",", with: ".")
        queue.async { [weak self] in
            var err: NSDictionary?
            NSAppleScript(source: "tell application \"\(app)\" to set player position to \(t)")?.executeAndReturnError(&err)
            DispatchQueue.main.async { self?.queryNow() }
        }
    }

    func openApp() {
        let bundle = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        }
    }

    private func send(_ cmd: String) {
        let app = current() ?? "Music"
        queue.async {
            var err: NSDictionary?
            NSAppleScript(source: "tell application \"\(app)\" to \(cmd)")?.executeAndReturnError(&err)
        }
    }
}
