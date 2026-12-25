import Foundation

// Buddy Notch fan helper: a tiny root daemon that writes fan speeds to the SMC (writing needs root).
// It listens on a Unix socket owned by the one user given with --uid, and always gives the fans back
// to macOS: on "auto", on SIGTERM / SIGINT, and when the app stops talking for 45 s (quit, crash, sleep).
//
// Protocol (one line per connection, one line back): "status" | "set <0…1>" | "auto"  →  "ok …" / "err …"

let version = 1
let socketPath = "/var/run/buddy-notch-fan.sock"
let watchdog: TimeInterval = 45

setvbuf(stdout, nil, _IOLBF, 0)
func log(_ s: String) { print("\(Date()) \(s)") }

var uid: uid_t = 0
if let i = CommandLine.arguments.firstIndex(of: "--uid"), i + 1 < CommandLine.arguments.count, let u = UInt32(CommandLine.arguments[i + 1]) { uid = u }
guard uid != 0 else { log("missing --uid"); exit(1) }
guard getuid() == 0 else { log("must run as root"); exit(1) }
guard let smc = SMC() else { log("no SMC"); exit(1) }

let fanCount = Int(smc.value("FNum") ?? 0)
let originalModes = (0..<fanCount).map { smc.value("F\($0)Md") ?? 0 }
var manualLevel: Double?          // nil = macOS controls the fans
var lastContact = Date()
log("start v\(version): \(fanCount) fans, original modes \(originalModes)")

func applyManual(_ level: Double) -> Bool {
    var ok = true
    for i in 0..<fanCount {
        let mn = smc.value("F\(i)Mn") ?? 0, mx = smc.value("F\(i)Mx") ?? 0
        let target = mn + (mx - mn) * level
        if smc.value("F\(i)Md") != 1 {
            if !smc.write("F\(i)Md", 1) {
                smc.write("Ftst", 1)                       // older Apple silicon firmware: unlock first
                usleep(200_000)
                if !smc.write("F\(i)Md", 1) { ok = false; continue }
            }
        }
        if !smc.write("F\(i)Tg", target) { ok = false }
    }
    return ok
}

func restoreAuto() {
    for i in 0..<fanCount { smc.write("F\(i)Md", originalModes[i] == 1 ? 0 : originalModes[i]) }
    smc.write("Ftst", 0)
    manualLevel = nil
    log("fans back to automatic")
}

for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { restoreAuto(); unlink(socketPath); exit(0) }
    src.resume()
    _ = Unmanaged.passRetained(src)
}

func handle(_ line: String) -> String {
    let parts = line.split(separator: " ").map(String.init)
    lastContact = Date()
    switch parts.first ?? "" {
    case "status":
        return "ok v\(version) \(manualLevel.map { String(format: "manual %.2f", $0) } ?? "auto")"
    case "auto":
        restoreAuto(); return "ok auto"
    case "set":
        guard parts.count > 1, let v = Double(parts[1]), v >= 0, v <= 1 else { return "err level" }
        manualLevel = v
        log(String(format: "manual %.2f", v))
        return applyManual(v) ? "ok manual" : "err smc write refused"
    default:
        return "err command"
    }
}

// Socket: owned by the user, nobody else can connect.
unlink(socketPath)
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &addr.sun_path) { buf in
    for (i, b) in socketPath.utf8.enumerated() where i < buf.count - 1 { buf[i] = b }
}
let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
guard bound == 0, listen(fd, 8) == 0 else { log("socket: \(String(cString: strerror(errno)))"); exit(1) }
chown(socketPath, uid, 0); chmod(socketPath, 0o600)

let accept = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
accept.setEventHandler {
    let c = Darwin.accept(fd, nil, nil)
    guard c >= 0 else { return }
    var tv = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    var buf = [UInt8](repeating: 0, count: 256)
    let n = read(c, &buf, buf.count - 1)
    if n > 0 {
        let line = String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = handle(line) + "\n"
        _ = reply.withCString { write(c, $0, strlen($0)) }
    }
    close(c)
}
accept.resume()

// Watchdog + re-apply (the SMC may drift back on its own).
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 5, repeating: 5)
timer.setEventHandler {
    guard let level = manualLevel else { return }
    if Date().timeIntervalSince(lastContact) > watchdog { log("no news from the app"); restoreAuto(); return }
    _ = applyManual(level)
}
timer.resume()

dispatchMain()
