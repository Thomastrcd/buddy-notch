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
    // SMC (read as the user)
    @Published var fans: [SMC.Fan] = []
    @Published var cpuTemp: Double?
    @Published var gpuTemp: Double?
    // Fan control through the root helper
    @Published var helper: FanHelperState = .unknown
    @Published var fanMode = FanMode(rawValue: IslandModel.defaults.string(forKey: "fanMode") ?? "") ?? .auto {
        didSet { IslandModel.defaults.set(fanMode.rawValue, forKey: "fanMode"); FanControl.apply(fanMode) }
    }
    var tempText: String? { cpuTemp.map { "\(Int($0.rounded())) °C" } }
    // Top apps (only measured while the list is shown)
    @Published var focus: SysFocus?
    @Published var apps: [AppUsage] = []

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

enum FanHelperState: Equatable { case unknown, missing, installing, ready, error(String) }

enum FanMode: String, CaseIterable {
    case auto, medium, high, max
    var title: String { switch self { case .auto: return "Auto"; case .medium: return "Moyen"; case .high: return "Fort"; case .max: return "Max" } }
    var level: Double? { switch self { case .auto: return nil; case .medium: return 0.45; case .high: return 0.75; case .max: return 1 } }
}

/// Talks to the root fan helper (Unix socket) and installs / removes it with the admin password.
enum FanControl {
    static let socketPath = "/var/run/buddy-notch-fan.sock"
    static let label = "app.buddynotch.fanhelper"
    private static let queue = DispatchQueue(label: "buddy.fan")

    /// One request, one reply line; nil when the helper is not there.
    static func send(_ line: String) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in socketPath.utf8.enumerated() where i < buf.count - 1 { buf[i] = b }
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { return nil }
        _ = (line + "\n").withCString { write(fd, $0, strlen($0)) }
        var buf = [UInt8](repeating: 0, count: 256)
        let n = read(fd, &buf, buf.count - 1)
        return n > 0 ? String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    /// Sends the mode (also the keep-alive: the helper gives the fans back to macOS after 45 s of silence).
    static func apply(_ mode: FanMode) {
        queue.async {
            let reply = send(mode.level.map { String(format: "set %.2f", $0) } ?? "auto")
            DispatchQueue.main.async {
                let st = SystemStats.shared
                if reply == nil { st.helper = .missing }
                else if reply!.hasPrefix("err") { st.helper = .error(String(reply!.dropFirst(4))) }
                else { st.helper = .ready }
            }
        }
    }

    static func refreshState() {
        queue.async {
            let reply = send("status")
            DispatchQueue.main.async {
                let st = SystemStats.shared
                guard st.helper != .installing else { return }
                st.helper = reply?.hasPrefix("ok") == true ? .ready : .missing
            }
        }
    }

    // The scripts live in the app (not in a user-writable file) since they run as root.
    private static func installScript() -> String {
        let helper = NSHomeDirectory() + "/.buddy-notch/buddy-fan-helper"
        return """
        set -e
        launchctl bootout system/\(label) 2>/dev/null || true
        mkdir -p /Library/PrivilegedHelperTools
        cp '\(helper)' /Library/PrivilegedHelperTools/\(label).new
        chown root:wheel /Library/PrivilegedHelperTools/\(label).new
        chmod 755 /Library/PrivilegedHelperTools/\(label).new
        mv -f /Library/PrivilegedHelperTools/\(label).new /Library/PrivilegedHelperTools/\(label)
        cat > /Library/LaunchDaemons/\(label).plist <<'PLIST'
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Label</key><string>\(label)</string>
        <key>ProgramArguments</key><array><string>/Library/PrivilegedHelperTools/\(label)</string><string>--uid</string><string>\(getuid())</string></array>
        <key>RunAtLoad</key><true/>
        <key>KeepAlive</key><true/>
        <key>ThrottleInterval</key><integer>5</integer>
        <key>StandardOutPath</key><string>/var/log/buddy-notch-fan.log</string>
        <key>StandardErrorPath</key><string>/var/log/buddy-notch-fan.log</string>
        </dict></plist>
        PLIST
        chown root:wheel /Library/LaunchDaemons/\(label).plist
        chmod 644 /Library/LaunchDaemons/\(label).plist
        launchctl bootstrap system /Library/LaunchDaemons/\(label).plist
        """
    }
    private static let uninstallScript = """
        launchctl bootout system/\(label) 2>/dev/null || true
        rm -f /Library/LaunchDaemons/\(label).plist /Library/PrivilegedHelperTools/\(label) /var/run/buddy-notch-fan.sock
        """

    static func install() { runAsAdmin(installScript(), installing: true) }
    static func uninstall() { send("auto").map { _ in () }; runAsAdmin(uninstallScript, installing: false) }

    /// macOS password dialog, then the script as root.
    private static func runAsAdmin(_ script: String, installing: Bool) {
        SystemStats.shared.helper = installing ? .installing : .missing
        queue.async {
            let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges with prompt \"Buddy Notch veut installer son assistant de ventilateurs.\""]
            let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
            do { try p.run() } catch { return }
            p.waitUntilExit()
            let msg = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            notchLog("fan helper \(installing ? "install" : "uninstall"): exit \(p.terminationStatus) \(msg.prefix(120))")
            // launchd refuses the very first spawn of a new binary, then retries after 5 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + (installing ? 7 : 1)) {
                let st = SystemStats.shared
                if p.terminationStatus != 0 {
                    st.helper = msg.contains("-128") ? .missing : .error("installation refusée")
                    return
                }
                st.helper = .unknown
                if installing { apply(st.fanMode) } else { st.fanMode = .auto }
                refreshState()
            }
        }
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
    private let smc = SMC()
    private let processes = ProcessSampler()
    init(model: IslandModel) { self.model = model }

    func start() {
        FanControl.refreshState()
        if SystemStats.shared.fanMode != .auto { FanControl.apply(SystemStats.shared.fanMode) }
        sample()
        Repeating.every(2) { [weak self] in
            guard let self else { return }
            self.count += 1
            if self.model.mode == .expanded || self.count % 8 == 0 { self.sample() }
            let st = SystemStats.shared
            if st.focus != nil && self.model.mode == .expanded && self.model.detail == .system {
                st.apps = self.processes.sample()
            }
            if self.count % 10 == 0 {                       // every 20 s: keep-alive for the fan helper
                let st = SystemStats.shared
                if st.fanMode != .auto { FanControl.apply(st.fanMode) } else { FanControl.refreshState() }
            }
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
        if let smc {
            let f = smc.fans(); if f != s.fans { s.fans = f }
            s.cpuTemp = smc.cpuTemp(); s.gpuTemp = smc.gpuTemp()
        }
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

let sysTint = Color(red: 0.45, green: 0.8, blue: 1)
func gb(_ b: Double) -> String { String(format: "%.1f", b / 1_073_741_824).replacingOccurrences(of: ".", with: ",") }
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
                        HStack(spacing: 8) {
                            Label(s.tempText ?? s.thermalText, systemImage: "thermometer.medium").foregroundColor(s.thermalColor)
                            if !s.fans.isEmpty {
                                Label("\(Int(s.fans.map(\.actual).max() ?? 0)) tr/min", systemImage: "fanblades.fill")
                                    .foregroundColor(s.fanMode == .auto ? secondary : .orange)
                            }
                        }
                        .font(.system(size: 9, weight: .semibold))
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        WidgetHeader(symbol: "cpu", title: "Système", tint: sysTint)
                        Spacer(minLength: 0)
                        if let t = s.tempText { Text(t).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundColor(s.thermalColor) }
                    }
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
        Group {
            if let f = s.focus { ProcessList(s: s, focus: f) } else { overview }
        }
        // Reset only when the whole page closes (not when the overview swaps for the list).
        .onDisappear { s.focus = nil }
    }

    /// "Apps ›" hint on the panels that open the process list.
    private func appsHint(_ f: SysFocus) -> some View {
        HStack(spacing: 2) { Text("Apps"); Image(systemName: "chevron.right") }
            .font(.system(size: 9, weight: .bold)).foregroundColor(tertiary)
    }

    private func open(_ f: SysFocus) {
        SystemStats.shared.apps = []
        withAnimation(.easeOut(duration: 0.15)) { s.focus = f }
    }

    private var overview: some View {
        HStack(spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("PROCESSEUR · 2 MIN").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                        Spacer(); appsHint(.cpu)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int(s.cpu * 100)) %").font(.system(size: 28, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        Spacer(minLength: 0)
                        if let t = s.tempText { Text(t).font(.system(size: 15, weight: .bold).monospacedDigit()).foregroundColor(s.thermalColor) }
                    }
                    Sparkline(points: s.cpuHistory, color: sysTint, minValue: 0, maxValue: 1)
                    HStack {
                        Label(s.thermalText, systemImage: "thermometer.medium").foregroundColor(s.thermalColor)
                        Spacer(minLength: 0)
                        if let g = s.gpuTemp { Text("GPU \(Int(g.rounded())) °C").foregroundColor(secondary) }
                    }
                    .font(.system(size: 10, weight: .semibold))
                }
            }
            .contentShape(Rectangle()).onTapGesture { open(.cpu) }
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("MÉMOIRE").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                        Spacer(); appsHint(.memory)
                    }
                    Text("\(gb(s.memUsed)) Go").font(.system(size: 22, weight: .bold).monospacedDigit()).foregroundColor(.white)
                    Meter(label: "sur \(gb(s.memTotal)) Go", value: s.memRatio, text: "\(Int(s.memRatio * 100)) %", color: .purple)
                    Spacer(minLength: 0)
                    Text("RÉSEAU").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    HStack(spacing: 10) {
                        Label(rate(s.netIn), systemImage: "arrow.down")
                        Label(rate(s.netOut), systemImage: "arrow.up")
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                    Sparkline(points: s.netHistory, color: .purple, minValue: 0).frame(height: 34)
                }
            }
            .contentShape(Rectangle()).onTapGesture { open(.memory) }
            FanPanel(s: s).frame(width: 200)
        }
    }
}

/// Fan speeds and the Auto / Moyen / Fort / Max control.
private struct FanPanel: View {
    @ObservedObject var s: SystemStats
    var body: some View {
        detailPanel {
            VStack(alignment: .leading, spacing: 7) {
                Text("VENTILATEURS").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                if s.fans.isEmpty {
                    Text("Ce Mac n'a pas de ventilateur.").font(.system(size: 11)).foregroundColor(secondary)
                } else {
                    ForEach(Array(s.fans.enumerated()), id: \.offset) { i, f in
                        Meter(label: s.fans.count == 2 ? (i == 0 ? "Gauche" : "Droit") : "Ventilateur \(i + 1)",
                              value: f.max > 0 ? f.actual / f.max : 0,
                              text: f.actual < 1 ? "Arrêté" : "\(Int(f.actual)) tr/min", color: s.fanMode == .auto ? sysTint : .orange)
                    }
                    Spacer(minLength: 0)
                    switch s.helper {
                    case .ready, .unknown:
                        HStack(spacing: 4) {
                            ForEach(FanMode.allCases, id: \.self) { mode in
                                Button { s.fanMode = mode } label: {
                                    Text(mode.title).font(.system(size: 10, weight: .bold))
                                        .foregroundColor(s.fanMode == mode ? .black : .white)
                                        .frame(maxWidth: .infinity).frame(height: 24)
                                        .background(RoundedRectangle(cornerRadius: 7)
                                            .fill(s.fanMode == mode ? (mode == .auto ? sysTint : .orange) : Color.white.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Button("Retirer l'assistant") { FanControl.uninstall() }
                            .buttonStyle(.plain).font(.system(size: 9)).foregroundColor(tertiary)
                    case .installing:
                        Text("Installation…").font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                    case .missing, .error:
                        if case .error(let e) = s.helper {
                            Text(e).font(.system(size: 9, weight: .medium)).foregroundColor(.orange)
                        }
                        PillButton(title: "Activer le pilotage", primary: true) { FanControl.install() }
                        Text("Mot de passe administrateur, une fois. Les ventilateurs repassent en auto si l'app s'arrête.")
                            .font(.system(size: 8)).foregroundColor(tertiary).fixedSize(horizontal: false, vertical: true)
                    }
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
