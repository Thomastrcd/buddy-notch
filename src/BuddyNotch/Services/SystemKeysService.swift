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

/// Accessibility trust, asked once and polled until granted.
enum AXTrust {
    static var granted: Bool { AXIsProcessTrusted() }
    static func ask() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

/// One keyboard event tap (needs Accessibility):
/// - ⌘V / ⌘Z / ⇧⌘Z / ⇧⌘3-4-5 → small echo (listen only, never swallowed);
/// - volume and brightness keys → swallowed and applied here, so the macOS HUD stays hidden
///   and only the notch shows the level. If applying fails the key goes to macOS as usual.
final class SystemKeysService: NotchService {
    private let model: IslandModel
    private var tap: CFMachPort?
    private var tapActive = false      // true = can swallow keys (override access), false = listen only
    private var askedAX = false
    private var askedListen = false
    private typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private var setBrightness: SetBrightness?
    private var getBrightness: GetBrightness?

    init(model: IslandModel) { self.model = model }

    func start() {
        if let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY) {
            if let s = dlsym(h, "DisplayServicesSetBrightness") { setBrightness = unsafeBitCast(s, to: SetBrightness.self) }
            if let g = dlsym(h, "DisplayServicesGetBrightness") { getBrightness = unsafeBitCast(g, to: GetBrightness.self) }
        }
        Repeating.every(3) { [weak self] in self?.check() }
        check()
    }

    private var wanted: Bool { model.on(.pasteEcho) || model.on(.systemHUD) }

    /// macOS 27: swallowing keys needs "System & App Protection Override"; watching shortcuts
    /// only needs "Input Monitoring". Use the best tap available, upgrade when access arrives.
    private func check() {
        guard wanted else { return }
        let ax = AXTrust.granted
        // Ask for the override access once ever (not at every start); the settings window can ask again.
        if model.on(.systemHUD) && !ax && !askedAX && !IslandModel.defaults.bool(forKey: "askedOverride") {
            askedAX = true; IslandModel.defaults.set(true, forKey: "askedOverride")
            AXTrust.ask(); notchLog("keys: asking override access")
        }
        let listen = CGPreflightListenEventAccess()
        if model.on(.pasteEcho) && !listen && !ax && !askedListen {
            askedListen = true; _ = CGRequestListenEventAccess(); notchLog("keys: asking Input Monitoring")
        }
        if let t = tap {
            guard ax && !tapActive else { return }
            CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t); tap = nil   // upgrade
        }
        if ax { install(active: true) } else if listen { install(active: false) }
        else if model.on(.pasteEcho) && askedListen && IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
            // Granted while running: the tap only works in a new process. Exit 1 → launchd restarts us.
            notchLog("keys: Input Monitoring granted, restarting"); exit(1)
        }
    }

    private func install(active: Bool) {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << 14) // 14 = NSEventTypeSystemDefined
        let info = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: active ? .defaultTap : .listenOnly,
                                        eventsOfInterest: CGEventMask(mask),
                                        callback: { _, type, event, info in
            let me = Unmanaged<SystemKeysService>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type, event)
        }, userInfo: info) else { notchLog("keys: tap failed"); return }
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t; tapActive = active
        notchLog("keys: tap installed (\(active ? "active" : "listen only"))")
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown {
            if model.on(.pasteEcho), event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { shortcut(event) }
            return Unmanaged.passUnretained(event)
        }
        // Only when the notch will show the level (not in meeting mode, not with the level HUD off).
        if type.rawValue == 14, tapActive, model.on(.systemHUD), model.on(.volumeHUD), !model.quiet, mediaKey(event) { return nil }
        return Unmanaged.passUnretained(event)
    }

    private func shortcut(_ e: CGEvent) {
        if model.dictationPasting { return }
        let f = e.flags
        guard f.contains(.maskCommand), !f.contains(.maskControl), !f.contains(.maskAlternate) else { return }
        let shift = f.contains(.maskShift)
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        var hud: LevelHUD?
        switch (code, shift) {
        case (9, false): hud = LevelHUD(kind: .paste, value: 1, muted: false, label: "Collé")
        case (6, false): hud = LevelHUD(kind: .undo, value: 1, muted: false, label: "Annulé")
        case (6, true):  hud = LevelHUD(kind: .redo, value: 1, muted: false, label: "Rétabli")
        case (20, true), (21, true), (23, true): hud = LevelHUD(kind: .shot, value: 1, muted: false, label: "Capture")
        default:
            if let (label, icon, color) = Self.commands[shift ? -code - 1 : code] {
                let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
                hud = LevelHUD(kind: .command, value: 1, muted: false,
                               label: app.isEmpty ? label : "\(label) · \(app)", icon: icon, color: color)
            }
        }
        if let h = hud { DispatchQueue.main.async { [model] in model.showLevel(h, duration: 1.1) } }
    }

    /// ⌘ + key code → label, symbol, light. Shift variants use `-code - 1`. (⌘C is the copy echo.)
    private static let blue = Color(red: 0.55, green: 0.75, blue: 1), green = Color(red: 0.4, green: 0.9, blue: 0.55)
    private static let violet = Color(red: 0.75, green: 0.6, blue: 1), orange = Color(red: 1, green: 0.65, blue: 0.3)
    private static let red = Color(red: 1, green: 0.42, blue: 0.4)
    static let commands: [Int64: (String, String, Color)] = [
        1: ("Enregistré", "square.and.arrow.down.fill", green),
        -1 - 1: ("Enregistrer sous…", "square.and.arrow.down.on.square.fill", green),
        0: ("Tout sélectionné", "selection.pin.in.out", blue),
        7: ("Coupé", "scissors", orange),
        3: ("Rechercher", "magnifyingglass", blue),
        5: ("Suivant", "arrow.down.circle.fill", blue),
        45: ("Nouveau", "plus.square.fill", violet),
        -45 - 1: ("Nouveau dossier", "folder.fill.badge.plus", violet),
        17: ("Nouvel onglet", "plus.rectangle.on.rectangle", violet),
        -17 - 1: ("Onglet rouvert", "arrow.counterclockwise.circle.fill", violet),
        13: ("Fermé", "xmark.square.fill", red),
        12: ("Quitter", "power", red),
        35: ("Imprimer", "printer.fill", .white),
        15: ("Actualisé", "arrow.clockwise", blue),
        11: ("Gras", "bold", .white),
        34: ("Italique", "italic", .white),
        32: ("Souligné", "underline", .white),
        43: ("Réglages", "gearshape.fill", .white),
        24: ("Zoom +", "plus.magnifyingglass", blue),
        27: ("Zoom −", "minus.magnifyingglass", blue),
        29: ("Taille réelle", "1.magnifyingglass", blue),
        46: ("Réduit", "arrow.down.right.and.arrow.up.left", .white),
        4: ("Masqué", "eye.slash.fill", .white),
        31: ("Ouvrir", "folder.fill", violet),
        51: ("Mis à la corbeille", "trash.fill", red),
    ]

    /// NX_KEYTYPE: 0 sound up, 1 sound down, 7 mute, 2 brightness up, 3 brightness down.
    private func mediaKey(_ event: CGEvent) -> Bool {
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return false }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        guard [0, 1, 7, 2, 3].contains(key) else { return false }
        if !down { return true }   // swallow the key-up of a key we handle
        // ⇧⌥ = quarter steps, like macOS.
        let fine = ns.modifierFlags.contains(.shift) && ns.modifierFlags.contains(.option)
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch key {
        case 0: return changeVolume(+step)
        case 1: return changeVolume(-step)
        case 7: return toggleMute()
        case 2: return changeBrightness(+step)
        case 3: return changeBrightness(-step)
        default: return false
        }
    }

    private func outputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        return id
    }

    private func setMute(_ dev: AudioDeviceID, _ on: Bool) -> Bool {
        var v = UInt32(on ? 1 : 0)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(dev, &addr) else { return false }
        return AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    private func isMuted(_ dev: AudioDeviceID) -> Bool {
        var v = UInt32(0); var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr && v != 0
    }

    private func changeVolume(_ delta: Float) -> Bool {
        guard let dev = outputDevice() else { return false }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(dev, &addr), AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr,
              settable.boolValue else { return false }   // e.g. HDMI: let macOS handle it
        var vol = Float32(0); var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr else { return false }
        let n = 1 / abs(delta)
        var new = ((vol * n).rounded() + (delta > 0 ? 1 : -1)) / n
        new = min(1, max(0, new))
        guard AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &new) == noErr else { return false }
        if isMuted(dev) && delta > 0 { _ = setMute(dev, false) }
        if new == 0 { _ = setMute(dev, true) }
        return true   // SystemLevelService sees the change and shows the notch HUD
    }

    private func toggleMute() -> Bool {
        guard let dev = outputDevice() else { return false }
        return setMute(dev, !isMuted(dev))
    }

    private func changeBrightness(_ delta: Float) -> Bool {
        guard let get = getBrightness, let set = setBrightness else { return false }
        var b = Float(0)
        guard get(CGMainDisplayID(), &b) == 0 else { return false }
        let n = 1 / abs(delta)
        let new = min(1, max(0, ((b * n).rounded() + (delta > 0 ? 1 : -1)) / n))
        return set(CGMainDisplayID(), new) == 0
    }
}
