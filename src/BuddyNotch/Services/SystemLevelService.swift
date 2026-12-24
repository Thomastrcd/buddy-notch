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

/// Volume (CoreAudio) and built-in display brightness (DisplayServices, private), polled.
final class SystemLevelService: NotchService {
    private let model: IslandModel
    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    private var lastCaps: Bool?
    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private var getBrightness: GetBrightness?

    init(model: IslandModel) { self.model = model }

    func start() {
        if let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
           let sym = dlsym(h, "DisplayServicesGetBrightness") {
            getBrightness = unsafeBitCast(sym, to: GetBrightness.self)
        }
        poll() // baseline, no HUD
        Repeating.every(0.2) { [weak self] in self?.poll() }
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

    private func volume(_ dev: AudioDeviceID) -> (Float, Bool)? {
        var vol = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(dev, &addr),
              AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr else { return nil }
        var mute = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyMute
        let muted = AudioObjectHasProperty(dev, &addr)
            && AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &mute) == noErr && mute != 0
        return (vol, muted)
    }

    private func poll() {
        if let dev = outputDevice(), let (v, muted) = volume(dev) {
            if let lv = lastVolume, let lm = lastMuted, abs(lv - v) > 0.001 || lm != muted {
                model.showLevel(LevelHUD(kind: .volume, value: Double(v), muted: muted))
            }
            lastVolume = v; lastMuted = muted
        }
        // Caps Lock (no Input Monitoring needed to read the modifier state).
        let caps = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
        if let lc = lastCaps, lc != caps {
            model.showLevel(LevelHUD(kind: .capsLock, value: 1, muted: !caps,
                                     label: caps ? "MAJ activé" : "MAJ désactivé"), duration: 1.2)
        }
        lastCaps = caps

        if let get = getBrightness {
            var b = Float(0)
            if get(CGMainDisplayID(), &b) == 0 {
                // Key presses jump ≥ ~1.5 % per poll; auto-brightness drifts slower and is ignored.
                let showing = model.level?.kind == .brightness
                if let lb = lastBrightness, abs(lb - b) > (showing ? 0.002 : 0.015) {
                    model.showLevel(LevelHUD(kind: .brightness, value: Double(b), muted: false))
                }
                lastBrightness = b
            }
        }
    }
}
