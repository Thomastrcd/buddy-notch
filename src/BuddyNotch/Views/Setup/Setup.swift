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
        let binary = AppInstall.appURL
        let who = AppInstall.isBundle ? "Buddy Notch" : "buddy-notch"
        func pane(_ anchor: String, reveal: Bool) -> () -> Void {
            {
                // Finder first, then Settings on top: the list to fix stays in front, the app ready to drag.
                if reveal { NSWorkspace.shared.activateFileViewerSelecting([binary]) }
                DispatchQueue.main.asyncAfter(deadline: .now() + (reveal ? 0.5 : 0)) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")!)
                }
            }
        }
        let n = SettingsNames.self
        let cal = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let rem = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        let agentsMissing = HookInstaller.missing
        let uses: (String) -> Bool = { w in m.pages.contains { $0.widgets.contains { $0 == w || $0.hasPrefix(w + ".") } } }
        var items: [SetupItem] = []
        if !HookInstaller.present.isEmpty {
            items.append(SetupItem(id: "hooks", symbol: "sparkles", title: "Brancher tes agents IA",
                      why: "Pour voir \(HookInstaller.present.map(\.name).joined(separator: ", ")) travailler dans l'encoche et répondre à leurs demandes.",
                      steps: agentsMissing.isEmpty ? "Tout est branché."
                          : "Un clic : ajoute les hooks de Buddy Notch à \(agentsMissing.map(\.name).joined(separator: ", ")) (tes autres réglages restent intacts, une copie est gardée).",
                      done: agentsMissing.isEmpty, button: "Brancher", action: {
                          let done = HookInstaller.connectAll()
                          if !done.isEmpty { m.showLevel(LevelHUD(kind: .shelf, value: 1, muted: false, label: "Agents branchés"), duration: 1.5) }
                      }))
        }
        if AppInstall.isBundle {
            items.append(SetupItem(id: "login", symbol: "power", title: "Lancer à l'ouverture de session",
                      why: "Pour que l'encoche soit là dès que tu allumes le Mac.",
                      steps: "Un clic. Modifiable dans Réglages Système → Général → Ouverture.",
                      done: AppInstall.loginItemOn, button: "Activer", action: { AppInstall.setLoginItem(true) }))
        }
        return items + [
            SetupItem(id: "fda", symbol: "bell.badge.fill", title: "Notifications des apps",
                      why: "Pour afficher tes notifications (Messages, Mail…) dans l'encoche.",
                      steps: "\(n.get("ALL_FILES", "Full Disk Access")) → « + » → choisis \(who) (déjà sélectionné dans le Finder) → active-le.",
                      done: !m.noticeNeedsAccess, button: "Ouvrir le réglage", action: pane("Privacy_AllFiles", reveal: true)),
            SetupItem(id: "input", symbol: "keyboard.fill", title: "Touches son et luminosité",
                      why: "Pour afficher le volume et la luminosité quand tu appuies sur les touches.",
                      steps: "\(n.get("LISTEN_EVENT", "Input Monitoring")) → « + » → \(who) → active-le. L'encoche se relance seule.",
                      done: CGPreflightListenEventAccess(), button: "Ouvrir le réglage", action: pane("Privacy_ListenEvent", reveal: true)),
            SetupItem(id: "hud", symbol: "speaker.wave.2.fill", title: "Masquer le volume / luminosité d'Apple",
                      why: "Pour que seule l'encoche s'affiche quand tu changes le son ou la luminosité.",
                      steps: "\(n.get("ACCESSIBILITY", "Accessibility")) → « + » → \(n.get("ACCESSIBILITY_ADD_MENU_RECENTLY_REQUESTED", "Recently Requested")) → \(who) → active-le. L'encoche prend le relais toute seule.",
                      done: AXIsProcessTrusted(), button: "Ouvrir le réglage", action: pane("Privacy_Accessibility", reveal: true)),
            SetupItem(id: "dict", symbol: "mic.fill", title: "Dictée",
                      why: "Maintiens ⌥ droite, parle, relâche : le texte s'écrit là où est ton curseur. Tout reste sur le Mac.",
                      steps: DictationService.canAsk ? "Un clic : autorise le micro puis la reconnaissance vocale."
                                                     : "\(n.get("MICROPHONE", "Microphone")) et \(n.get("SPEECH_RECOGNITION", "Speech Recognition")) → active \(who) dans les deux listes.",
                      done: DictationService.micGranted && DictationService.speechGranted, button: "Autoriser",
                      action: DictationService.canAsk ? { DictationService.askAccess() }
                                                      : pane(DictationService.micGranted ? "Privacy_SpeechRecognition" : "Privacy_Microphone", reveal: false)),
            SetupItem(id: "cal", symbol: "calendar", title: "Calendrier et rappels",
                      why: "Pour l'agenda, les réunions et le widget Rappels.",
                      steps: "\(n.get("CALENDARS", "Calendars")) et \(n.get("REMINDERS", "Reminders")) → active \(who) dans les deux listes.",
                      done: cal && rem, button: "Ouvrir le réglage", action: pane(cal ? "Privacy_Reminders" : "Privacy_Calendars", reveal: false)),
            SetupItem(id: "yazio", symbol: "fork.knife", title: "YAZIO",
                      why: "Calories et macros du jour dans le widget YAZIO.",
                      steps: "Un clic : utilise les identifiants du MCP YAZIO de Claude Desktop.",
                      done: m.yazioState == .ok || !uses("yazio"), button: m.yazioCanImport ? "Connecter" : "Ouvrir le widget",
                      action: { if m.yazioCanImport { m.yazioImport?() } else { m.showSetup = false; m.detail = .yazio } }),
            SetupItem(id: "hevy", symbol: "dumbbell.fill", title: "Hevy",
                      why: "Tes séances dans le widget Hevy.",
                      steps: "Automatique si le MCP Hevy de Claude Desktop a une clé ; sinon colle ta clé d'API.",
                      done: m.hevyState == .ok || !uses("hevy"), button: "Ouvrir le widget", action: { m.showSetup = false; m.detail = .hevy }),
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

/// Names of the Privacy & Security lists exactly as System Settings shows them, in the Mac's language
/// (read from the Settings extension, so they follow renames such as Accessibility → "System & App Protection Override").
enum SettingsNames {
    private static let table: [String: String] = {
        let url = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable")
        guard let all = NSDictionary(contentsOf: url) as? [String: [String: Any]] else { return [:] }
        let lang = Bundle.preferredLocalizations(from: Array(all.keys), forPreferences: Locale.preferredLanguages).first ?? "en"
        return (all[lang] ?? all["en"] ?? [:]).compactMapValues { $0 as? String }
    }()
    static func get(_ key: String, _ fallback: String) -> String { table[key] ?? fallback }
}
