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

/// Settings window: every feature, light style and theme, opening, start at login.
struct SettingsView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var login: LoginItem

    var body: some View {
        Form {
            Section("Configuration rapide") {
                SetupList(m: m)
            }
            Section("Buddy Notch") {
                Picker("Ouverture", selection: $m.openMode) {
                    ForEach(OpenMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Démarrer à l'ouverture de session", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                Toggle("Mode réunion automatique (caméra / micro)", isOn: $m.meetingAuto)
            }
            Section("Lumière") {
                Picker("Style", selection: $m.lightStyle) {
                    ForEach(LightStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Couleur", selection: $m.lightTheme) {
                    ForEach(LightTheme.allCases, id: \.self) { th in
                        Label {
                            Text(th.title)
                        } icon: {
                            Image(systemName: th == .rainbow ? "rainbow" : "circle.fill").foregroundStyle(th.color(0))
                        }
                        .tag(th)
                    }
                }
                Toggle("Volume, batterie… gardent leur propre couleur", isOn: $m.levelOwnColors)
                HStack {
                    Text("Intensité")
                    Slider(value: $m.lightIntensity, in: 0.3...1)
                    Button("Tester") { m.previewLight() }
                }
            }
            ForEach(Feature.sections, id: \.0) { section in
                Section(section.0) {
                    ForEach(section.1) { f in
                        Toggle(f.title, isOn: Binding(get: { m.on(f) }, set: { m.set(f, $0) }))
                    }
                }
            }
            Section("Météo") {
                TextField("Ville", text: $m.weatherCity, prompt: Text("Vide = position du Mac"))
                    .onSubmit { m.weatherReload?() }
                Text("Une ville (« Paris », « Lyon ») ou vide pour utiliser la position du Mac (Service de localisation).")
                    .font(.caption).foregroundColor(.secondary)
            }
            Section("Dictée") {
                Picker("Langue", selection: $m.dictationLocale) {
                    ForEach(DictationService.languages, id: \.id) { Text($0.title).tag($0.id) }
                }
                Text("Maintiens ⌥ droite, parle, relâche. Échap annule.").font(.caption).foregroundColor(.secondary)
            }
            Section("YAZIO") {
                if m.yazioState == .ok {
                    HStack {
                        Text("Connecté")
                        Spacer()
                        Button("Déconnecter") { m.yazioLogout?() }
                    }
                } else {
                    YazioLoginForm(m: m)
                }
            }
            Section("Accès macOS") {
                HStack {
                    Text("Surveillance de l'entrée")
                    Spacer()
                    Text(CGPreflightListenEventAccess() ? "Accordé" : "Non accordé").foregroundColor(.secondary)
                }
                HStack {
                    Text("Ignorer les protections (HUD, notifications)")
                    Spacer()
                    Text(AXIsProcessTrusted() ? "Accordé" : "Non accordé").foregroundColor(.secondary)
                }
                HStack {
                    Text("Accès complet au disque (notifications)")
                    Spacer()
                    Text(m.noticeNeedsAccess ? "Non accordé" : "Accordé").foregroundColor(.secondary)
                }
                if m.noticeNeedsAccess {
                    Button("Accorder l'accès complet au disque…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: NSHomeDirectory() + "/.buddy-notch/buddy-notch")])
                    }
                }
                Button("Ouvrir Confidentialité et sécurité") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                }
                Text("Après avoir accordé la surveillance de l'entrée, l'encoche se relance toute seule.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Section {
                Text("Clic droit sur l'encoche → Réglages… pour revenir ici.")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
    }
}

/// Start at login = the LaunchAgent is enabled (`launchctl enable/disable`).
final class LoginItem: ObservableObject {
    static let label = "app.buddynotch.agent"
    private var domain: String { "gui/\(getuid())" }
    @Published private(set) var enabled = true

    init() { refresh() }

    func refresh() {
        let out = run(["print-disabled", domain])
        enabled = !out.contains("\"\(Self.label)\" => disabled") && !out.contains("\"\(Self.label)\" => true")
    }

    func set(_ on: Bool) {
        _ = run([on ? "enable" : "disable", "\(domain)/\(Self.label)"])
        refresh()
        notchLog("start at login \(enabled)")
    }

    @discardableResult private func run(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

final class SettingsWindow {
    private var window: NSWindow?
    private let model: IslandModel
    private let login = LoginItem()
    init(model: IslandModel) { self.model = model }

    func show() {
        login.refresh()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Réglages de l'encoche"
            w.appearance = NSAppearance(named: .darkAqua)   // shared views are drawn for a dark island
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(m: model, login: login))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
