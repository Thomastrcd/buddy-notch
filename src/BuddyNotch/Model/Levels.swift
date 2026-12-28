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

enum LevelKind: Equatable { case volume, brightness, battery, capsLock, timer, auto, shelf, paste, undo, redo, shot, command }

struct LevelHUD: Equatable {
    var kind: LevelKind
    var value: Double
    var muted: Bool
    var charging = false
    var label: String? = nil       // text instead of the level bar
    var icon: String? = nil        // .command: SF Symbol
    var color: Color? = nil        // .command: light colour

    var symbol: String {
        switch kind {
        case .volume:
            if muted || value < 0.01 { return "speaker.slash.fill" }
            return value < 0.34 ? "speaker.wave.1.fill" : value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .brightness:
            return value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .battery:
            if charging { return "battery.100percent.bolt" }
            return value <= 0.1 ? "battery.0percent" : "battery.25percent"
        case .capsLock:
            return muted ? "capslock" : "capslock.fill"
        case .timer:
            return "timer"
        case .auto:
            return "bolt.shield.fill"
        case .shelf:
            return "tray.and.arrow.down.fill"
        case .paste: return "doc.on.clipboard.fill"
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        case .shot: return "camera.viewfinder"
        case .command: return icon ?? "command"
        }
    }
    /// Light colour along the menu bar.
    var tint: Color {
        switch kind {
        case .volume:     return Color(red: 0.72, green: 0.84, blue: 1.0)
        case .brightness: return Color(red: 1.0, green: 0.88, blue: 0.55)
        case .battery:    return charging ? .green : value <= 0.1 ? .red : .orange
        case .capsLock:   return .white
        case .timer:      return Color(red: 1, green: 0.4, blue: 0.35)
        case .auto:       return .green
        case .shelf:      return Color(red: 0.72, green: 0.84, blue: 1.0)
        case .paste, .undo, .redo, .shot: return .white
        case .command: return color ?? .white
        }
    }
    var iconColor: Color { kind == .battery || kind == .timer || kind == .auto || kind == .command ? tint : .white }
    /// Share of the menu bar lit.
    var span: Double {
        switch kind {
        case .capsLock: return muted ? 0 : 0.25
        case .timer: return 0.6
        case .auto: return 0.3
        case .shelf: return 0.35
        case .paste, .undo, .redo, .shot, .command: return 0.25
        default: return muted ? 0 : max(0, min(1, value))
        }
    }
}

/// A new agent session just started: the island plays its launch animation.
struct Arrival: Equatable {
    let agent: String
    let name: String
    let project: String
    let at: Date
}

struct Recap: Equatable {
    let agent: String
    let name: String
    let project: String
    let duration: TimeInterval
    let tools: Int
}
