import AppKit
import Darwin
import Foundation

/// A local dev server: one of this user's processes listening on TCP, or a Docker container with published ports.
struct DevServer: Identifiable, Equatable {
    enum Source: Equatable { case process(pid_t), container(String) }
    let id: String
    let source: Source
    let name: String              // process or container name
    let kind: String              // Vite, Next.js, Python, Docker…
    let ports: [Int]              // sorted, first one is the one opened
    let folder: String?           // process cwd, or the compose project folder
    let started: Date?
    var port: Int { ports.first ?? 0 }
    var url: URL? { URL(string: "http://localhost:\(port)") }
    var pid: pid_t? { if case .process(let p) = source { return p }; return nil }
    var isContainer: Bool { if case .container = source { return true }; return false }
}

/// Lists dev servers: every 5 s while the island is open, every 30 s otherwise.
final class DevServersService: NotchService {
    private let model: IslandModel
    private let queue = DispatchQueue(label: "devservers", qos: .utility)
    private var busy = false
    private var ticks = 0
    private var dockerRetry = Date.distantPast          // daemon down: not asked again before this
    private var wasOpen = false
    private static let docker = ["/opt/homebrew/bin/docker", "/usr/local/bin/docker",
                                 "/Applications/Docker.app/Contents/Resources/bin/docker"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    init(model: IslandModel) { self.model = model }

    func start() {
        model.devServerStop = { [weak self] s in self?.stop(s) }
        refresh()
        // 1 s tick (cheap mode check) so opening the island refreshes at once, not up to 30 s late.
        Repeating.every(1) { [weak self] in
            guard let self else { return }
            self.ticks += 1
            let open = self.model.mode == .expanded
            defer { self.wasOpen = open }
            if (open && (!self.wasOpen || self.ticks % 5 == 0)) || self.ticks % 30 == 0 { self.refresh() }
        }
    }

    private func refresh() {
        guard !busy else { return }
        busy = true
        let askDocker = Self.docker != nil && Date() >= dockerRetry
        queue.async { [weak self] in
            guard let self else { return }
            let containers = askDocker ? Self.containers() : nil
            var list = containers ?? []
            let taken = Set(list.flatMap(\.ports))
            // Docker's port forwarders show up as listeners too: the container row wins.
            list += Self.processes().filter { Set($0.ports).isDisjoint(with: taken) }
            list.sort { ($0.started ?? .distantPast, $1.port) > ($1.started ?? .distantPast, $0.port) }
            DispatchQueue.main.async {
                self.busy = false
                if askDocker && containers == nil { self.dockerRetry = Date().addingTimeInterval(30) }
                if self.model.devServers != list { self.model.devServers = list }
            }
        }
    }

    /// SIGTERM for this user's own process (re-checked: the pid may have been reused), `docker stop` for a container.
    private func stop(_ s: DevServer) {
        switch s.source {
        case .process(let pid):
            guard let info = Self.bsdInfo(pid), info.pbi_uid == getuid(), pid != getpid(),
                  s.started.map({ Int($0.timeIntervalSince1970) == Int(info.pbi_start_tvsec) }) ?? false else { return }
            kill(pid, SIGTERM)
        case .container(let id):
            guard let docker = Self.docker else { return }
            queue.async { _ = Self.run(docker, ["stop", id], timeout: 20) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.refresh() }
    }

    // MARK: - Processes

    /// System and app listeners that are never dev servers.
    private static let denied: Set<String> = [
        "rapportd", "controlce", "controlcenter", "sharingd", "identityservicesd", "airplay receiver", "airplayxpchelper",
        "spotify", "spotify helper", "claude", "figma_agent", "dropbox", "raycast", "logioptionsplus_agent",
        "adobe desktop service", "creative cloud", "steam", "zoom.us", "teams", "discord", "slack", "1password",
    ]

    private static func processes() -> [DevServer] {
        guard let (data, _) = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"], timeout: 5) else { return [] }
        let me = getpid(), uid = getuid()
        return parseListeners(String(decoding: data, as: UTF8.self)).compactMap { pid, entry in
            guard pid != me, let info = bsdInfo(pid), info.pbi_uid == uid else { return nil }
            let ports = entry.ports.filter { $0 >= 1024 }.sorted()
            guard !ports.isEmpty, !denied.contains(entry.name.lowercased()) else { return nil }
            let exe = path(pid)
            let cwd = cwd(pid)
            // App bundles (helpers, agents) and system binaries are not dev servers; framework
            // runtimes are (Homebrew Python runs from Python.framework/…/Python.app).
            if (exe.contains(".app/") && !exe.contains(".framework/")) || exe.hasPrefix("/System/") || exe.hasPrefix("/usr/libexec/") || exe.hasPrefix("/usr/sbin/") { return nil }
            // Launched by launchd (cwd "/"): a daemon, unless a Homebrew service (postgres, redis…).
            let brew = (exe.hasPrefix("/opt/homebrew/") || exe.hasPrefix("/usr/local/")) && !exe.contains("/Caskroom/")
            if (cwd == nil || cwd == "/") && !brew { return nil }
            let started = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
            let name = exe.isEmpty ? entry.name : (exe as NSString).lastPathComponent
            return DevServer(id: "p\(pid)", source: .process(pid), name: name, kind: kind(exe: exe, args: arguments(pid)),
                             ports: ports, folder: cwd == "/" ? nil : cwd, started: started)
        }
    }

    /// `lsof -F pcn` output: "p<pid>", "c<command>", then "n<addr:port>" per listening socket.
    static func parseListeners(_ text: String) -> [pid_t: (name: String, ports: Set<Int>)] {
        var out: [pid_t: (name: String, ports: Set<Int>)] = [:]
        var pid: pid_t?
        for line in text.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = line.dropFirst()
            switch tag {
            case "p": pid = pid_t(value); if let pid, out[pid] == nil { out[pid] = ("", []) }
            case "c": if let pid { out[pid]?.name = String(value) }
            case "n":
                if let pid, let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) {
                    out[pid]?.ports.insert(port)
                }
            default: break
            }
        }
        return out
    }

    /// Framework from the command line, else the runtime, else the binary name.
    static func kind(exe: String, args: [String]) -> String {
        // Path components and words of every argument: "node_modules/.bin/vite" → "vite".
        let words = Set(args.flatMap { $0.lowercased().split { $0 == "/" || $0 == " " || $0 == "=" }.map(String.init) })
        let frameworks: [(String, String)] = [
            ("vite", "Vite"), ("next", "Next.js"), ("nuxt", "Nuxt"), ("nuxi", "Nuxt"), ("astro", "Astro"), ("remix", "Remix"),
            ("svelte-kit", "SvelteKit"), ("webpack", "Webpack"), ("webpack-dev-server", "Webpack"), ("react-scripts", "React"),
            ("storybook", "Storybook"), ("expo", "Expo"), ("metro", "Metro"), ("ng", "Angular"), ("parcel", "Parcel"),
            ("wrangler", "Wrangler"), ("firebase", "Firebase"), ("nodemon", "Nodemon"), ("tsx", "Node"),
            ("manage.py", "Django"), ("flask", "Flask"), ("uvicorn", "FastAPI"), ("fastapi", "FastAPI"), ("gunicorn", "Gunicorn"),
            ("jupyter-lab", "Jupyter"), ("jupyter-notebook", "Jupyter"), ("jupyter", "Jupyter"), ("streamlit", "Streamlit"),
            ("http.server", "Python"), ("rails", "Rails"), ("puma", "Rails"), ("hugo", "Hugo"), ("jekyll", "Jekyll"),
        ]
        if let f = frameworks.first(where: { words.contains($0.0) }) { return f.1 }
        let bin = (exe as NSString).lastPathComponent.lowercased()
        let runtimes: [(String, String)] = [
            ("node", "Node"), ("bun", "Bun"), ("deno", "Deno"), ("python", "Python"), ("ruby", "Ruby"), ("php", "PHP"),
            ("java", "Java"), ("dotnet", ".NET"), ("postgres", "PostgreSQL"), ("redis-server", "Redis"), ("mysqld", "MySQL"),
            ("mongod", "MongoDB"), ("ollama", "Ollama"), ("beam.smp", "Elixir"),
        ]
        if let r = runtimes.first(where: { bin.hasPrefix($0.0) }) { return r.1 }
        return bin.isEmpty ? "Serveur" : (exe as NSString).lastPathComponent
    }

    static func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }

    private static func cwd(_ pid: pid_t) -> String? {
        var v = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, size) == size else { return nil }
        let p = withUnsafeBytes(of: v.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return p.isEmpty ? nil : p
    }

    /// argv of a process (KERN_PROCARGS2: argc, exec path, padding, then the arguments).
    private static func arguments(_ pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }
        while i < size && buf[i] == 0 { i += 1 }
        var args: [String] = []
        while args.count < argc && i < size {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return args
    }

    // MARK: - Docker

    /// Running containers with published ports; nil when docker fails (daemon stopped, timeout).
    private static func containers() -> [DevServer]? {
        guard let docker, let (data, status) = run(docker, ["ps", "--format", "{{json .}}"], timeout: 3), status == 0 else { return nil }
        let created = DateFormatter()
        created.locale = Locale(identifier: "en_US_POSIX"); created.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let id = j["ID"] as? String else { return nil }
            let ports = publishedPorts(j["Ports"] as? String ?? "")
            guard !ports.isEmpty else { return nil }
            let labels = (j["Labels"] as? String ?? "").split(separator: ",")
            let folder = labels.first { $0.hasPrefix("com.docker.compose.project.working_dir=") }
                .map { String($0.split(separator: "=", maxSplits: 1)[1]) }
            let image = (j["Image"] as? String ?? "").split(separator: ":").first.map(String.init) ?? ""
            // "2026-12-31 10:00:00 +0100 CET": the zone name is dropped.
            let date = (j["CreatedAt"] as? String).flatMap { created.date(from: String($0.prefix(25))) }
            return DevServer(id: "d\(id)", source: .container(id), name: j["Names"] as? String ?? id,
                             kind: image.isEmpty ? "Docker" : "Docker · \((image as NSString).lastPathComponent)",
                             ports: ports, folder: folder, started: date)
        }
    }

    /// Host ports of "0.0.0.0:5432->5432/tcp, :::5432->5432/tcp".
    static func publishedPorts(_ s: String) -> [Int] {
        let re = try! NSRegularExpression(pattern: #":(\d+)->"#)
        let ns = s as NSString
        let ports = re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { Int(ns.substring(with: $0.range(at: 1))) }
        return Array(Set(ports)).sorted()
    }

    // MARK: -

    /// Runs a binary (no shell), killed after `timeout` so a hung daemon never blocks the queue.
    private static func run(_ exe: String, _ args: [String], timeout: TimeInterval) -> (Data, Int32)? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return p.terminationReason == .uncaughtSignal ? nil : (data, p.terminationStatus)
    }
}
