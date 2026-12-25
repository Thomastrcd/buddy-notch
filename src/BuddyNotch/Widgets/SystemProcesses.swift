import AppKit
import Darwin
import SwiftUI

// MARK: - Data

/// One app (all its helper processes together) or one command-line process.
struct AppUsage: Identifiable, Equatable {
    let id: String               // app bundle path, or process name
    let name: String
    let appPath: String?
    var cpu: Double              // % of one core, like Activity Monitor
    var memory: Double           // bytes (physical footprint)
    var processes: Int
    static func == (a: AppUsage, b: AppUsage) -> Bool { a.id == b.id && a.cpu == b.cpu && a.memory == b.memory }
}

enum SysFocus { case cpu, memory }

/// Per-process CPU time and memory for this user's processes (others need root), grouped by app bundle.
final class ProcessSampler {
    private var lastTimes: [pid_t: UInt64] = [:]
    private var lastDate: Date?
    private var names: [pid_t: (name: String, app: String?)] = [:]
    private let toNanos: Double = {
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    func sample() -> [AppUsage] {
        let now = Date()
        let dt = lastDate.map { now.timeIntervalSince($0) } ?? 0
        lastDate = now
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var times: [pid_t: UInt64] = [:]
        var groups: [String: AppUsage] = [:]
        for pid in pids.prefix(count) where pid > 0 {
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard r == 0 else { continue }
            let t = info.ri_user_time + info.ri_system_time
            times[pid] = t
            var cpu = 0.0
            if dt > 0, let old = lastTimes[pid], t >= old { cpu = Double(t - old) * toNanos / (dt * 1e9) * 100 }
            let id = identity(pid)
            let key = id.app ?? id.name
            var g = groups[key] ?? AppUsage(id: key, name: id.name, appPath: id.app, cpu: 0, memory: 0, processes: 0)
            g.cpu += cpu; g.memory += Double(info.ri_phys_footprint); g.processes += 1
            groups[key] = g
        }
        lastTimes = times
        names = names.filter { times[$0.key] != nil }
        return Array(groups.values)
    }

    /// App bundle (outermost ".app") and display name of a process, cached per pid.
    private func identity(_ pid: pid_t) -> (name: String, app: String?) {
        if let c = names[pid] { return c }
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        let path = len > 0 ? String(cString: buf) : ""
        var result: (String, String?)
        if let r = path.range(of: ".app/") {
            let app = String(path[..<r.lowerBound]) + ".app"
            result = ((app as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""), app)
        } else if !path.isEmpty {
            result = ((path as NSString).lastPathComponent, nil)
        } else {
            var nameBuf = [CChar](repeating: 0, count: 256)
            proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            result = (String(cString: nameBuf), nil)
        }
        names[pid] = result
        return result
    }
}

// MARK: - Views

private var iconCache: [String: NSImage] = [:]
private func appIcon(_ path: String) -> NSImage {
    if let i = iconCache[path] { return i }
    let i = NSWorkspace.shared.icon(forFile: path); iconCache[path] = i
    return i
}

/// Top apps by CPU or memory, opened from the System detail page.
struct ProcessList: View {
    @ObservedObject var s: SystemStats
    let focus: SysFocus
    var body: some View {
        let list = s.apps.sorted { focus == .cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }.prefix(12)
        let top = max(focus == .cpu ? (list.first?.cpu ?? 1) : (list.first?.memory ?? 1), 1e-9)
        detailPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button { withAnimation(.easeOut(duration: 0.15)) { s.focus = nil } } label: {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                            .frame(width: 22, height: 22).background(Circle().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    ForEach([SysFocus.cpu, .memory], id: \.self) { f in
                        Button { s.focus = f } label: {
                            Text(f == .cpu ? "Processeur" : "Mémoire").font(.system(size: 11, weight: .bold))
                                .foregroundColor(focus == f ? .black : .white)
                                .padding(.horizontal, 10).frame(height: 22)
                                .background(Capsule().fill(focus == f ? (f == .cpu ? sysTint : Color.purple) : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Text(focus == .cpu ? "\(Int(s.cpu * 100)) % au total" : "\(gb(s.memUsed)) / \(gb(s.memTotal)) Go")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                }
                if list.isEmpty {
                    Text("Mesure en cours…").font(.system(size: 11)).foregroundColor(secondary)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(Array(list)) { a in row(a, ratio: (focus == .cpu ? a.cpu : a.memory) / top) }
                    }
                }
            }
        }
    }

    private func row(_ a: AppUsage, ratio: Double) -> some View {
        HStack(spacing: 8) {
            Group {
                if let p = a.appPath { Image(nsImage: appIcon(p)).resizable() }
                else { Image(systemName: "terminal.fill").font(.system(size: 11)).foregroundColor(secondary) }
            }
            .frame(width: 18, height: 18)
            Text(a.name).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                .frame(width: 150, alignment: .leading)
            GeometryReader { g in
                Capsule().fill((focus == .cpu ? sysTint : Color.purple).opacity(0.85))
                    .frame(width: max(3, g.size.width * min(1, ratio)))
            }
            .frame(height: 5)
            Text(focus == .cpu ? String(format: "%.1f %%", a.cpu).replacingOccurrences(of: ".", with: ",") : memText(a.memory))
                .font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundColor(.white)
                .frame(width: 64, alignment: .trailing)
            if let app = running(a) {
                Button { app.terminate() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(tertiary)
                }
                .buttonStyle(.plain).help("Quitter \(a.name)")
            } else {
                Color.clear.frame(width: 12, height: 12)
            }
        }
    }

    private func memText(_ b: Double) -> String {
        b >= 1_073_741_824 ? "\(gb(b)) Go" : "\(Int(b / 1_048_576)) Mo"
    }
    /// The running GUI app for this row (quit button), never Buddy Notch itself.
    private func running(_ a: AppUsage) -> NSRunningApplication? {
        guard let p = a.appPath else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.path == p && $0.processIdentifier != getpid() && $0.activationPolicy == .regular
        }
    }
}
