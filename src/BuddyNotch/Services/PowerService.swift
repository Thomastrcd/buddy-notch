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

/// Battery thresholds + plug/unplug, and "keep awake while an agent works".
final class PowerService: NotchService {
    private let model: IslandModel
    private var lastPercent: Int?
    private var lastAC: Bool?
    private var assertion: IOPMAssertionID = 0
    private var awake = false

    init(model: IslandModel) { self.model = model }

    func start() {
        poll() // baseline
        Repeating.every(5) { [weak self] in self?.poll() }
        model.onSessionsChange = { [weak self] sessions in
            guard let self else { return }
            self.keepAwake(self.model.on(.keepAwake) && sessions.contains { $0.state != .done })
        }
    }

    private func battery() -> (percent: Int, ac: Bool, charging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let ac = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (cur * 100 / max, ac, d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }

    private func poll() {
        guard let b = battery() else { return }
        defer { lastPercent = b.percent; lastAC = b.ac }
        guard let lp = lastPercent, let la = lastAC else { return }
        let v = Double(b.percent) / 100
        if b.ac && !la {
            model.showLevel(LevelHUD(kind: .battery, value: v, muted: false, charging: true,
                                     label: "En charge · \(b.percent) %"), duration: 2.5)
        } else if !b.ac && ((lp > 20 && b.percent <= 20) || (lp > 10 && b.percent <= 10)) {
            model.showLevel(LevelHUD(kind: .battery, value: v, muted: false,
                                     label: "Batterie \(b.percent) %"), duration: 3)
        }
    }

    /// Like `caffeinate -i`: no idle system sleep while an agent works or waits.
    private func keepAwake(_ on: Bool) {
        guard on != awake else { return }
        awake = on
        if on {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Buddy Notch : un agent IA travaille" as CFString, &assertion)
        } else if assertion != 0 {
            IOPMAssertionRelease(assertion); assertion = 0
        }
    }
}
