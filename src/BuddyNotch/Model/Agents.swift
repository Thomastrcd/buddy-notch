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

struct AskQuestion: Equatable {
    let question: String
    let header: String
    let options: [String]
    let details: [String]
    let multi: Bool
}

struct PermissionRequest {
    let cmd: String
    let cwd: String
    var agent = "copilot"
    var title = "Copilot veut lancer une commande"
    var session = "copilot"
    var questions: [AskQuestion]? = nil      // AskUserQuestion: answer from the notch
    let started = Date()
    var project: String {
        let p = URL(fileURLWithPath: cwd).lastPathComponent
        return p == "/" ? "" : p
    }
}

enum AgentStatus: Equatable { case idle, approved, denied }

enum AgentState: Equatable { case working, attention, done }

struct AgentSession: Identifiable, Equatable {
    let id: String
    let agent: String          // "claude" / "copilot"
    var project: String
    var state: AgentState
    var message: String
    var since: Date            // start of the current state
    var updated: Date
    var turnStart: Date? = nil // first "working" of the current turn
    var cwd = ""
    var tools = 0              // tool calls in the current turn

    var name: String { agent == "claude" ? "Claude" : agent == "copilot" ? "Copilot" : agent.capitalized }
    var color: Color {
        switch state {
        case .working: return .white
        case .attention: return .orange
        case .done: return .green
        }
    }
    var stateText: String {
        switch state {
        case .working: return "travaille"
        case .attention: return "t'attend"
        case .done: return "terminé"
        }
    }
}
