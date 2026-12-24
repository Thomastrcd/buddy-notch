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

/// One macOS access or account the notch needs, with a one-line why and the exact steps.
struct SetupItem: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let why: String
    let steps: String
    let done: Bool
    let button: String
    let action: () -> Void

    static func all(_ m: IslandModel) -> [SetupItem] {
        let binary = URL(fileURLWithPath: NSHomeDirectory() + "/.buddy-notch/buddy-notch")
        func pane(_ anchor: String, reveal: Bool) -> () -> Void {
            {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
                if reveal { NSWorkspace.shared.activateFileViewerSelecting([binary]) }
            }
        }
        let cal = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let rem = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        return [
            SetupItem(id: "fda", symbol: "bell.badge.fill", title: "Notifications des apps",
                      why: "Pour afficher tes notifications (Messages, Mail…) dans l'encoche.",
                      steps: "Accès complet au disque → « + » → choisis buddy-notch (déjà sélectionné dans le Finder) → active-le.",
                      done: !m.noticeNeedsAccess, button: "Ouvrir le réglage", action: pane("Privacy_AllFiles", reveal: true)),
            SetupItem(id: "input", symbol: "keyboard.fill", title: "Touches son et luminosité",
                      why: "Pour afficher le volume et la luminosité quand tu appuies sur les touches.",
                      steps: "Surveillance de l'entrée → « + » → buddy-notch → active-le. L'encoche se relance seule.",
                      done: CGPreflightListenEventAccess(), button: "Ouvrir le réglage", action: pane("Privacy_ListenEvent", reveal: true)),
            SetupItem(id: "hud", symbol: "speaker.wave.2.fill", title: "Masquer le volume / luminosité d'Apple",
                      why: "Pour que seule l'encoche s'affiche quand tu changes le son ou la luminosité.",
                      steps: "Ignorer les protections du système et des apps → « + » → Demandés récemment → buddy-notch → active-le. L'encoche prend le relais toute seule.",
                      done: AXIsProcessTrusted(), button: "Ouvrir le réglage", action: pane("Privacy", reveal: true)),
            SetupItem(id: "dict", symbol: "mic.fill", title: "Dictée",
                      why: "Maintiens ⌥ droite, parle, relâche : le texte s'écrit là où est ton curseur. Tout reste sur le Mac.",
                      steps: DictationService.canAsk ? "Un clic : autorise le micro puis la reconnaissance vocale."
                                                     : "Micro et Reconnaissance vocale → active buddy-notch dans les deux listes.",
                      done: DictationService.micGranted && DictationService.speechGranted, button: "Autoriser",
                      action: DictationService.canAsk ? { DictationService.askAccess() }
                                                      : pane(DictationService.micGranted ? "Privacy_SpeechRecognition" : "Privacy_Microphone", reveal: false)),
            SetupItem(id: "cal", symbol: "calendar", title: "Calendrier et rappels",
                      why: "Pour l'agenda, les réunions et le widget Rappels.",
                      steps: "Calendriers et Rappels → active buddy-notch dans les deux listes.",
                      done: cal && rem, button: "Ouvrir le réglage", action: pane(cal ? "Privacy_Reminders" : "Privacy_Calendars", reveal: false)),
            SetupItem(id: "yazio", symbol: "fork.knife", title: "YAZIO",
                      why: "Calories et macros du jour dans le widget YAZIO.",
                      steps: "Un clic : utilise les identifiants du MCP YAZIO de Claude Desktop.",
                      done: m.yazioState == .ok, button: m.yazioCanImport ? "Connecter" : "Ouvrir le widget",
                      action: { if m.yazioCanImport { m.yazioImport?() } else { m.showSetup = false; m.detail = .yazio } }),
            SetupItem(id: "hevy", symbol: "dumbbell.fill", title: "Hevy",
                      why: "Tes séances dans le widget Hevy.",
                      steps: "Automatique si le MCP Hevy de Claude Desktop a une clé ; sinon colle ta clé d'API.",
                      done: m.hevyState == .ok, button: "Ouvrir le widget", action: { m.showSetup = false; m.detail = .hevy }),
        ]
    }
    static func missing(_ m: IslandModel) -> Int { all(m).filter { !$0.done }.count }
}

/// Setup checklist: status, why, steps and a button per item; refreshes every second.
struct SetupList: View {
    @ObservedObject var m: IslandModel
    var compact = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let items = SetupItem.all(m)
            VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                ForEach(items) { it in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: it.done ? "checkmark.circle.fill" : it.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(it.done ? .green : .orange)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.title).font(.system(size: 12, weight: .semibold)).foregroundColor(compact ? .white : .primary)
                            Text(it.done ? "Prêt" : it.why).font(.system(size: 10)).foregroundColor(.secondary)
                            if !it.done {
                                Text(it.steps).font(.system(size: 10)).foregroundColor(compact ? secondary : .secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 6)
                        if !it.done {
                            if compact {
                                PillButton(title: it.button, primary: true, action: it.action)
                            } else {
                                Button(it.button, action: it.action)
                            }
                        }
                    }
                }
            }
        }
    }
}
