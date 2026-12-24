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

/// Small Keychain wrapper (generic passwords of this app).
/// Small secrets (YAZIO refresh token, Hevy key) in a file readable only by the user
/// (~/.buddy-notch/secrets.json, mode 600). Not the login Keychain: a self-signed binary has no team ID,
/// so macOS asked for the Keychain password again after every rebuild.
enum Keychain {
    private static let path = NSHomeDirectory() + "/.buddy-notch/secrets.json"
    private static func load() -> [String: String] {
        guard let d = FileManager.default.contents(atPath: path),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return j
    }
    static func get(_ account: String) -> String? { load()[account] }
    static func set(_ account: String, _ value: String?) {
        var j = load(); j[account] = value
        guard let d = try? JSONSerialization.data(withJSONObject: j) else { return }
        FileManager.default.createFile(atPath: path, contents: d, attributes: [.posixPermissions: 0o600])
        chmod(path, 0o600)
    }
}
