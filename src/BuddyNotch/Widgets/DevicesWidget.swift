import AppKit
import SwiftUI
import IOKit
import IOKit.ps

// MARK: - Data

struct DeviceBattery: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let kind: Kind
    let level: Int                   // 0…100 (lowest earbud for AirPods)
    var detail = ""                  // "G 80 % · D 80 % · Boîtier 19 %"
    var charging = false
    var connected = true
    var updated: Date? = nil         // last report (iPhone file)

    enum Kind { case mac, iphone, mouse, keyboard, trackpad, headphones, other }

    var symbol: String {
        switch kind {
        case .mac: return "laptopcomputer"
        case .iphone: return "iphone"
        case .mouse: return "computermouse.fill"
        case .keyboard: return "keyboard.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.fill"
        case .headphones:
            let n = name.lowercased()
            return n.contains("airpods pro") ? "airpodspro" : n.contains("airpods max") ? "airpodsmax" : n.contains("airpods") ? "airpods" : "headphones"
        case .other: return "battery.75percent"
        }
    }
    var color: Color { charging ? .green : level <= 20 ? .red : level <= 40 ? .orange : .green }
    /// Display name without the owner ("AirPods Pro de Thomas" → "AirPods Pro", "Thomas’s Magic Keyboard" → "Magic Keyboard").
    var short: String {
        var n = name.replacingOccurrences(of: #"\s+(de|d’|d')\s*\S+(\s+\S)?$"#, with: "", options: .regularExpression)
        n = n.replacingOccurrences(of: #"^\S+[’']s\s+"#, with: "", options: .regularExpression)
        return n.isEmpty ? name : n
    }
}

final class DevicesStore: ObservableObject {
    static let shared = DevicesStore()
    @Published var devices: [DeviceBattery] = []
    var lowest: DeviceBattery? { devices.filter(\.connected).min { $0.level < $1.level } ?? devices.first }
}

// MARK: - Service

/// Mac + Bluetooth HID devices (IOKit, every minute), AirPods / headphones (system_profiler, every 5 min,
/// off the main thread) and the iPhone level an iOS Shortcut writes to iCloud Drive.
final class DevicesService: NotchService {
    private let model: IslandModel
    private var bluetooth: [DeviceBattery] = []
    private var lastProfiler = Date.distantPast
    init(model: IslandModel) { self.model = model }

    func start() {
        refresh()
        Repeating.every(60) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        let open = model.mode == .expanded
        if Date().timeIntervalSince(lastProfiler) > (open ? 60 : 300) {
            lastProfiler = Date()
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let list = Self.profiler()
                DispatchQueue.main.async { self?.bluetooth = list; self?.publish() }
            }
        }
        publish()
    }

    private func publish() {
        var all: [DeviceBattery] = []
        if let mac = Self.mac() { all.append(mac) }
        if let phone = Self.iphone() { all.append(phone) }
        let hid = Self.hid()
        all += hid
        all += bluetooth.filter { b in !hid.contains { $0.name == b.name } }
        all.sort { ($0.connected ? 0 : 1, $0.kind == .mac ? 0 : 1) < ($1.connected ? 0 : 1, $1.kind == .mac ? 0 : 1) }
        if DevicesStore.shared.devices != all { DevicesStore.shared.devices = all }
    }

    static func mac() -> DeviceBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return DeviceBattery(name: "MacBook", kind: .mac, level: cur * 100 / max, charging: d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }

    /// Bluetooth mice, keyboards and trackpads report `BatteryPercent` in the IORegistry.
    static func hid() -> [DeviceBattery] {
        var out: [DeviceBattery] = []
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard let pct = prop("BatteryPercent") as? Int, let name = prop("Product") as? String,
                  !name.contains("Internal"), !out.contains(where: { $0.name == name }) else { continue }
            let n = name.lowercased()
            let kind: DeviceBattery.Kind = n.contains("mouse") || n.contains("mx ") ? .mouse
                : n.contains("keyboard") ? .keyboard : n.contains("trackpad") ? .trackpad : .other
            out.append(DeviceBattery(name: name, kind: kind, level: pct))
        }
        return out
    }

    /// AirPods and other Bluetooth audio: levels from system_profiler, also the last known one when disconnected.
    static func profiler() -> [DeviceBattery] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let top = (j["SPBluetoothDataType"] as? [[String: Any]])?.first else { return [] }
        var out: [DeviceBattery] = []
        for (key, connected) in [("device_connected", true), ("device_not_connected", false)] {
            for entry in top[key] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    guard let v = value as? [String: Any] else { continue }
                    func pct(_ k: String) -> Int? { (v[k] as? String).flatMap { Int($0.filter(\.isNumber)) } }
                    let l = pct("device_batteryLevelLeft"), r = pct("device_batteryLevelRight"), c = pct("device_batteryLevelCase")
                    guard let level = [l, r].compactMap({ $0 }).min() ?? pct("device_batteryLevelMain") ?? pct("device_batteryLevel") else { continue }
                    var parts: [String] = []
                    if let l { parts.append("G \(l) %") }
                    if let r { parts.append("D \(r) %") }
                    if let c { parts.append("Boîtier \(c) %") }
                    let minor = (v["device_minorType"] as? String ?? "").lowercased()
                    let kind: DeviceBattery.Kind = minor.contains("head") ? .headphones : minor.contains("mouse") ? .mouse
                        : minor.contains("keyboard") ? .keyboard : .other
                    out.append(DeviceBattery(name: name, kind: kind, level: level, detail: parts.joined(separator: " · "), connected: connected))
                }
            }
        }
        return out
    }

    /// iPhone: macOS gives its level only to Apple's own widget, so an iOS Shortcut automation writes it
    /// to iCloud Drive ("85" or "85 charging"). Either iCloud Drive/Buddy Notch/ or the Shortcuts folder.
    static let iphoneFiles = [
        NSHomeDirectory() + "/Library/Mobile Documents/com~apple~CloudDocs/Buddy Notch/iphone-battery.txt",
        NSHomeDirectory() + "/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/iphone-battery.txt",
    ]
    static func iphone() -> DeviceBattery? {
        for path in iphoneFiles {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8),
                  let level = text.split(whereSeparator: { !$0.isNumber }).first.flatMap({ Int($0) }) else { continue }
            let date = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
            let t = text.lowercased()
            let charging = t.contains("charg") || t.contains("true") || t.contains("oui") || t.contains("yes")
            let fresh = date.map { Date().timeIntervalSince($0) < 3 * 3600 } ?? false
            return DeviceBattery(name: "iPhone", kind: .iphone, level: min(100, level <= 1 && text.contains(".") ? level * 100 : level),
                                 charging: charging, connected: fresh, updated: date)
        }
        return nil
    }
}

// MARK: - Views

private let relative: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "fr_FR"); f.unitsStyle = .short; return f
}()

private struct DeviceRow: View {
    let d: DeviceBattery
    var big = false
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: d.symbol).font(.system(size: big ? 14 : 11, weight: .semibold))
                .foregroundColor(d.connected ? .white : tertiary).frame(width: big ? 22 : 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(d.short).font(.system(size: big ? 12 : 11, weight: .semibold)).foregroundColor(d.connected ? .white : secondary).lineLimit(1)
                if big {
                    let sub = !d.detail.isEmpty ? d.detail : d.updated.map { relative.localizedString(for: $0, relativeTo: Date()) } ?? ""
                    Text(d.connected ? sub : (sub.isEmpty ? "Dernier niveau connu" : "\(sub) · dernier niveau connu"))
                        .font(.system(size: 9)).foregroundColor(tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if d.charging { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)).foregroundColor(.green) }
            Text("\(d.level) %").font(.system(size: big ? 12 : 11, weight: .bold).monospacedDigit())
                .foregroundColor(d.connected ? d.color : tertiary)
        }
    }
}

struct DevicesWidget: View {
    @ObservedObject var s = DevicesStore.shared
    let style: WidgetStyle
    var body: some View {
        Card(width: HomeWidget(.devices, style).width) {
            if s.devices.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "battery.75percent", title: "Batteries")
                    Spacer(minLength: 0)
                    Text("Recherche…").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                }
            } else if style == .small, let d = s.lowest {
                VStack(alignment: .leading, spacing: 2) {
                    ZStack {
                        Ring(value: Double(d.level) / 100, color: d.color, width: 5)
                        Image(systemName: d.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    }
                    .frame(width: 44, height: 44)
                    Spacer(minLength: 0)
                    Text("\(d.level) %").font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    Text(d.short).font(.system(size: 10, weight: .medium)).foregroundColor(secondary).lineLimit(1)
                }
            } else if style == .wide {
                VStack(alignment: .leading, spacing: 7) {
                    WidgetHeader(symbol: "battery.75percent", title: "Batteries")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(s.devices.prefix(6)) { DeviceRow(d: $0) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(symbol: "battery.75percent", title: "Batteries")
                    ForEach(s.devices.prefix(3)) { DeviceRow(d: $0) }
                }
            }
        }
    }
}

struct DevicesDetail: View {
    @ObservedObject var s = DevicesStore.shared
    var body: some View {
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("APPAREILS").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 9) { ForEach(s.devices) { DeviceRow(d: $0, big: true) } }
                    }
                }
            }
            if !s.devices.contains(where: { $0.kind == .iphone }) {
                detailPanel {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Ajouter l'iPhone", systemImage: "iphone").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                        Text("macOS ne donne le niveau de l'iPhone qu'à son propre widget. Une automatisation Raccourcis sur l'iPhone peut l'envoyer :")
                            .font(.system(size: 10)).foregroundColor(secondary).fixedSize(horizontal: false, vertical: true)
                        Text("1. Raccourcis → Automatisation → « Chargeur : connecté / déconnecté » (et/ou « Heure », toutes les heures), exécuter sans confirmer.\n2. Actions : « Obtenir le niveau de batterie », puis « Enregistrer le fichier » dans iCloud Drive › Buddy Notch, nom iphone-battery.txt, remplacer.")
                            .font(.system(size: 10)).foregroundColor(tertiary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(width: 250)
            }
        }
    }
}

// MARK: - Registration

extension HomeCard { static let devices = HomeCard(rawValue: "devices") }

extension WidgetSpec {
    static let devices = WidgetSpec(.devices, "Batteries", looks: [(.standard, 190), (.small, 112), (.wide, 300)],
        view: { _, st in AnyView(DevicesWidget(style: st)) }, detail: { _ in AnyView(DevicesDetail()) })
}
