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

/// Private runtime folder (0700): socket, lock and debug captures, out of the shared /tmp.
let kRunDir: String = {
    let d = NSHomeDirectory() + "/.buddy-notch/run"
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    chmod(NSHomeDirectory() + "/.buddy-notch", 0o700); chmod(d, 0o700)
    return d
}()
let kSocket = kRunDir + "/buddy-notch.sock"
/// Writes a debug capture into the private run folder (never world-readable).
func writeDebugPNG(_ data: Data, _ name: String) {
    let path = kRunDir + "/" + name
    FileManager.default.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o600])
}

func notchedScreen() -> NSScreen {
    NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
}

/// One line per event in ~/Library/Logs/BuddyNotch/buddy-notch.log (stdout of the daemon).
func notchLog(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
    print("\(f.string(from: Date())) \(s)"); fflush(stdout)
}

extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
