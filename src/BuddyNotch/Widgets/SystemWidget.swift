import Darwin
import SwiftUI

// MARK: - Data

final class SystemStats: ObservableObject {
    static let shared = SystemStats()
    @Published var cpu: Double = 0                     // 0…1
    @Published var memUsed: Double = 0                 // bytes
    let memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var netIn: Double = 0                   // bytes / s
    @Published var netOut: Double = 0
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 60)
    @Published var netHistory: [Double] = Array(repeating: 0, count: 60)
    @Published var thermal = ProcessInfo.processInfo.thermalState
    var memRatio: Double { memTotal > 0 ? memUsed / memTotal : 0 }

    var thermalText: String {
        switch thermal {
        case .nominal: return "Normale"
        case .fair: return "Tiède"
        case .serious: return "Chaude"
        case .critical: return "Critique"
        @unknown default: return "—"
        }
    }
    var thermalColor: Color {
        switch thermal { case .nominal: return .green; case .fair: return .yellow; case .serious: return .orange; default: return .red }
    }
}

// MARK: - Service

/// CPU (mach ticks), memory (VM stats), network (interface byte counters), thermal state.
/// Every 2 s while the island is open, every 16 s otherwise (keeps a coarse history, costs nothing).
final class SystemMonitorService: NotchService {
    private let model: IslandModel
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastBytes: [String: (i: UInt32, o: UInt32)] = [:]
    private var lastSample = Date()
    private var count = 0
    init(model: IslandModel) { self.model = model }

    func start() {
        sample()
        Repeating.every(2) { [weak self] in
            guard let self else { return }
            self.count += 1
            if self.model.mode == .expanded || self.count % 8 == 0 { self.sample() }
        }
    }

    private func sample() {
        let s = SystemStats.shared
        let now = Date(), dt = max(0.5, now.timeIntervalSince(lastSample))
        lastSample = now
        if let t = Self.cpuTicks() {
            if let l = lastTicks, t.total > l.total {
                s.cpu = Double(t.busy - l.busy) / Double(t.total - l.total)
            }
            lastTicks = t
        }
        s.memUsed = Self.memoryUsed()
        let (din, dout) = netDelta()
        s.netIn = Double(din) / dt; s.netOut = Double(dout) / dt
        s.cpuHistory = Array((s.cpuHistory + [s.cpu]).suffix(60))
        s.netHistory = Array((s.netHistory + [s.netIn + s.netOut]).suffix(60))
        let th = ProcessInfo.processInfo.thermalState
        if th != s.thermal { s.thermal = th }
    }

    static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks       // user, system, idle, nice
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        return (busy, busy + UInt64(t.2))
    }

    /// Like Activity Monitor's "Memory Used": app memory + wired + compressed.
    static func memoryUsed() -> Double {
        var vm = vm_statistics64()
        var n = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let page = Double(vm_kernel_page_size)
        let app = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        return (max(0, app) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
    }

    /// Bytes in / out since the last sample, all non-loopback interfaces (32-bit counters may wrap).
    private func netDelta() -> (UInt64, UInt64) {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return (0, 0) }
        defer { freeifaddrs(ifap) }
        var din: UInt64 = 0, dout: UInt64 = 0
        var seen: [String: (i: UInt32, o: UInt32)] = [:]
        var p = ifap
        while let a = p {
            defer { p = a.pointee.ifa_next }
            guard let addr = a.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let raw = a.pointee.ifa_data else { continue }
            let name = String(cString: a.pointee.ifa_name)
            guard !name.hasPrefix("lo") else { continue }
            let d = raw.assumingMemoryBound(to: if_data.self).pointee
            let cur = (i: d.ifi_ibytes, o: d.ifi_obytes)
            seen[name] = cur
            if let old = lastBytes[name] {
                din += UInt64(cur.i &- old.i); dout += UInt64(cur.o &- old.o)   // wrapping subtraction handles rollover
            }
        }
        lastBytes = seen
        return (din, dout)
    }
}

// MARK: - Views

private let sysTint = Color(red: 0.45, green: 0.8, blue: 1)
private func gb(_ b: Double) -> String { String(format: "%.1f", b / 1_073_741_824).replacingOccurrences(of: ".", with: ",") }
private func rate(_ b: Double) -> String {
    if b < 1024 { return "\(Int(b)) o/s" }
    if b < 1_048_576 { return "\(Int(b / 1024)) Ko/s" }
    return String(format: "%.1f Mo/s", b / 1_048_576).replacingOccurrences(of: ".", with: ",")
}

private struct Meter: View {
    let label: String
    let value: Double
    let text: String
    var color = sysTint
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 10, weight: .semibold)).foregroundColor(secondary)
                Spacer()
                Text(text).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundColor(.white)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(color).frame(width: max(3, g.size.width * min(1, value)))
                }
            }
            .frame(height: 5)
        }
    }
}

struct SystemWidget: View {
    @ObservedObject var s = SystemStats.shared
    let style: WidgetStyle
    var body: some View {
        Card(width: HomeWidget(.system, style).width) {
            switch style {
            case .small:
                VStack(spacing: 4) {
                    ZStack {
                        Ring(value: s.cpu, color: sysTint, width: 6)
                        VStack(spacing: -1) {
                            Text("\(Int(s.cpu * 100))").font(.system(size: 17, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            Text("CPU %").font(.system(size: 7, weight: .bold)).foregroundColor(secondary)
                        }
                    }
                    .frame(width: 58, height: 58)
                    Text("RAM \(Int(s.memRatio * 100)) %").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .wide:
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetHeader(symbol: "cpu", title: "Processeur", tint: sysTint)
                        Text("\(Int(s.cpu * 100)) %").font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        Sparkline(points: s.cpuHistory, color: sysTint, minValue: 0, maxValue: 1).frame(height: 34)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Meter(label: "Mémoire", value: s.memRatio, text: "\(gb(s.memUsed))/\(gb(s.memTotal)) Go")
                        Text("↓ \(rate(s.netIn))   ↑ \(rate(s.netOut))").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                        Sparkline(points: s.netHistory, color: .purple, minValue: 0).frame(height: 20)
                        Label(s.thermalText, systemImage: "thermometer.medium").font(.system(size: 9, weight: .semibold)).foregroundColor(s.thermalColor)
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 7) {
                    WidgetHeader(symbol: "cpu", title: "Système", tint: sysTint)
                    Meter(label: "CPU", value: s.cpu, text: "\(Int(s.cpu * 100)) %")
                    Meter(label: "RAM", value: s.memRatio, text: "\(gb(s.memUsed)) Go", color: .purple)
                    Text("↓ \(rate(s.netIn))  ↑ \(rate(s.netOut))").font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundColor(secondary).lineLimit(1)
                }
            }
        }
    }
}

struct SystemDetail: View {
    @ObservedObject var s = SystemStats.shared
    var body: some View {
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PROCESSEUR · 2 MIN").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    Text("\(Int(s.cpu * 100)) %").font(.system(size: 30, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    Sparkline(points: s.cpuHistory, color: sysTint, minValue: 0, maxValue: 1)
                    Label("Température : \(s.thermalText)", systemImage: "thermometer.medium")
                        .font(.system(size: 10, weight: .semibold)).foregroundColor(s.thermalColor)
                }
            }
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("MÉMOIRE").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    Text("\(gb(s.memUsed)) Go").font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    Meter(label: "sur \(gb(s.memTotal)) Go", value: s.memRatio, text: "\(Int(s.memRatio * 100)) %", color: .purple)
                    Spacer(minLength: 0)
                    Text("RÉSEAU").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    HStack(spacing: 14) {
                        Label(rate(s.netIn), systemImage: "arrow.down").foregroundColor(.white)
                        Label(rate(s.netOut), systemImage: "arrow.up").foregroundColor(.white)
                    }
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    Sparkline(points: s.netHistory, color: .purple, minValue: 0).frame(height: 40)
                }
            }
        }
    }
}

// MARK: - Registration

extension HomeCard { static let system = HomeCard(rawValue: "system") }

extension WidgetSpec {
    static let system = WidgetSpec(.system, "Système", looks: [(.standard, 190), (.small, 112), (.wide, 300)],
        view: { _, st in AnyView(SystemWidget(style: st)) }, detail: { _ in AnyView(SystemDetail()) })
}
