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

let kSocket = "/tmp/buddy-notch.sock"

func notchedScreen() -> NSScreen {
    NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
}

/// One line per event in /tmp/buddy-notch.log (stdout of the daemon).
func notchLog(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
    print("\(f.string(from: Date())) \(s)"); fflush(stdout)
}

extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
