import Foundation

// MARK: - Published summary

enum AIAgent: String { case claude = "Claude Code", codex = "Codex" }

/// One named line of a breakdown (model or project).
struct AIUsageLine: Identifiable, Equatable {
    var id: String { name }
    let name: String
    var tokens = 0
    var cost = 0.0
}

/// Tokens of one local day, per agent.
struct AIUsageDay: Identifiable, Equatable {
    var id: Date { day }
    let day: Date
    var claude = 0
    var codex = 0
    var cost = 0.0
    var total: Int { claude + codex }
}

/// Everything the "Conso IA" widget shows; computed off the main thread, published whole.
struct AIUsageSummary: Equatable {
    var loaded = false
    var claudeToday = AIUsageLine(name: AIAgent.claude.rawValue)
    var codexToday = AIUsageLine(name: AIAgent.codex.rawValue)
    var input = 0, output = 0, cacheWrite = 0, cacheRead = 0   // today, both agents
    var models: [AIUsageLine] = []
    var projects: [AIUsageLine] = []
    var week: [AIUsageDay] = []                                 // oldest first, today last
    /// Current Claude Code 5-hour block, if one is running.
    var windowStart: Date?
    var windowTokens = 0
    var windowCost = 0.0
    /// Latest Codex rate limit the CLI logged (percent used, window, reset).
    var codexLimitPercent: Double?
    var codexLimitMinutes = 0
    var codexLimitReset: Date?

    var tokensToday: Int { claudeToday.tokens + codexToday.tokens }
    var costToday: Double { claudeToday.cost + codexToday.cost }
    var hasData: Bool { week.contains { $0.total > 0 } }
    static let window: TimeInterval = 5 * 3600
    var windowEnd: Date? { windowStart.map { $0.addingTimeInterval(Self.window) } }
}

// MARK: - Pricing

/// Approximate list prices, USD per million tokens. Cache writes use 1.25× input (5 min) or 2× (1 h).
struct AIPrice { let input, output, cacheRead: Double }

enum AIPricing {
    // Ordered: the first substring that matches wins, so specific ids come before families.
    private static let table: [(String, AIPrice)] = [
        ("fable-5-2", AIPrice(input: 8, output: 40, cacheRead: 0.2)), ("mythos-5-2", AIPrice(input: 8, output: 40, cacheRead: 0.2)),
        ("fable", AIPrice(input: 10, output: 50, cacheRead: 1)), ("mythos", AIPrice(input: 10, output: 50, cacheRead: 1)),
        ("opus-5-5", AIPrice(input: 4, output: 20, cacheRead: 0.2)),
        ("opus-5", AIPrice(input: 5, output: 25, cacheRead: 0.5)), ("opus-4-5", AIPrice(input: 5, output: 25, cacheRead: 0.5)),
        ("opus-4-6", AIPrice(input: 5, output: 25, cacheRead: 0.5)), ("opus-4-7", AIPrice(input: 5, output: 25, cacheRead: 0.5)),
        ("opus-4-8", AIPrice(input: 5, output: 25, cacheRead: 0.5)), ("opus", AIPrice(input: 15, output: 75, cacheRead: 1.5)),
        ("sonnet-5", AIPrice(input: 2, output: 10, cacheRead: 0.1)), ("sonnet", AIPrice(input: 3, output: 15, cacheRead: 0.3)),
        ("haiku-5", AIPrice(input: 0.1, output: 0.5, cacheRead: 0.01)), ("haiku-4-5", AIPrice(input: 1, output: 5, cacheRead: 0.1)),
        ("haiku", AIPrice(input: 0.8, output: 4, cacheRead: 0.08)),
        // Codex (OpenAI): cached input is billed at 10 %.
        ("mini", AIPrice(input: 0.25, output: 2, cacheRead: 0.025)), ("gpt", AIPrice(input: 1.25, output: 10, cacheRead: 0.125)),
        ("codex", AIPrice(input: 1.25, output: 10, cacheRead: 0.125)), ("o3", AIPrice(input: 2, output: 8, cacheRead: 0.5)),
        ("o4", AIPrice(input: 1.1, output: 4.4, cacheRead: 0.275)),
    ]
    static func price(_ model: String) -> AIPrice {
        let m = model.lowercased()
        return table.first { m.contains($0.0) }?.1 ?? AIPrice(input: 4, output: 20, cacheRead: 0.2)
    }
    static func cost(_ model: String, input: Int, output: Int, write5m: Int, write1h: Int, read: Int) -> Double {
        let p = price(model)
        let micro = Double(input) * p.input + Double(output) * p.output + Double(read) * p.cacheRead
            + Double(write5m) * p.input * 1.25 + Double(write1h) * p.input * 2
        return micro / 1_000_000
    }
}

// MARK: - Service

/// Today's token use of the coding agents, read from their local transcripts only (nothing leaves the Mac).
/// Files are parsed incrementally: each refresh reads only the bytes appended since the last one.
final class AIUsageService: NotchService {
    private struct Entry {
        let ts: Date, agent: AIAgent, model: String, project: String
        let input, output, cacheWrite, cacheRead: Int
        let cost: Double
        var tokens: Int { input + output + cacheWrite + cacheRead }
    }
    private struct FileState {
        var offset: UInt64 = 0
        var mtime = Date.distantPast
        // Codex logs cumulative totals: keep the previous one to take deltas.
        var codexTotal = [Int](repeating: 0, count: 3)   // input, cached, output
        var codexModel = "gpt-5"
        var project = ""
    }

    private let model: IslandModel
    private let queue = DispatchQueue(label: "buddy.aiusage", qos: .utility)
    private var files: [String: FileState] = [:]
    private var entries: [Entry] = []
    private var seen: [String: Date] = [:]              // Claude message ids already counted
    private var codexLimit: (pct: Double, minutes: Int, reset: Date, at: Date)?
    private let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private let isoPlain = ISO8601DateFormatter()

    init(model: IslandModel) { self.model = model }

    func start() {
        refresh()
        Repeating.every(60) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let home = NSHomeDirectory()
            let horizon = Date().addingTimeInterval(-7 * 86400)
            for path in Self.jsonl(under: home + "/.claude/projects", since: horizon) { self.scan(path, agent: .claude) }
            for path in Self.jsonl(under: home + "/.codex/sessions", since: horizon) { self.scan(path, agent: .codex) }
            let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date())) ?? horizon
            self.entries.removeAll { $0.ts < start }
            // Old ids can't come back: their files are past the 7-day horizon or already read past them.
            self.seen = self.seen.filter { $0.value >= horizon.addingTimeInterval(-86400) }
            let summary = self.summarize(now: Date())
            DispatchQueue.main.async { if self.model.aiUsage != summary { self.model.aiUsage = summary } }
        }
    }

    /// `.jsonl` files (any depth, so Claude subagent transcripts count) modified since `since`.
    private static func jsonl(under root: String, since: Date) -> [String] {
        guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: root),
                                                      includingPropertiesForKeys: [.contentModificationDateKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        var out: [String] = []
        for case let url as URL in en where url.pathExtension == "jsonl" {
            if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d >= since {
                out.append(url.path)
            }
        }
        return out
    }

    private func scan(_ path: String, agent: AIAgent) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value, let mtime = attrs[.modificationDate] as? Date else { return }
        var st = files[path] ?? FileState()
        if st.mtime == mtime && st.offset == size { return }
        if size < st.offset { st = FileState() }        // rewritten: start over (Claude ids stay deduplicated)
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: st.offset)
        var carry = Data()
        while let chunk = try? h.read(upToCount: 8 << 20), !chunk.isEmpty {
            carry.append(chunk)
            // Only complete lines; a half-written last line waits for the next refresh.
            guard let lastNL = carry.lastIndex(of: 0x0A) else { continue }
            let complete = carry[carry.startIndex...lastNL]
            for line in complete.split(separator: 0x0A, omittingEmptySubsequences: true) {
                agent == .claude ? claudeLine(Data(line)) : codexLine(Data(line), &st)
            }
            st.offset += UInt64(complete.count)
            carry = Data(carry[carry.index(after: lastNL)...])
        }
        st.mtime = mtime
        files[path] = st
    }

    private static let usageMark = Data("\"output_tokens\"".utf8)
    private static let codexMarks = [Data("\"token_count\"".utf8), Data("\"turn_context\"".utf8), Data("\"session_meta\"".utf8)]

    private func date(_ s: Any?) -> Date? {
        guard let s = s as? String else { return nil }
        return iso.date(from: s) ?? isoPlain.date(from: s)
    }

    private func claudeLine(_ line: Data) {
        // Cheap byte test first: most lines are tool output without usage.
        guard line.range(of: Self.usageMark) != nil,
              let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let msg = j["message"] as? [String: Any], let u = msg["usage"] as? [String: Any],
              let ts = date(j["timestamp"]) else { return }
        let modelID = msg["model"] as? String ?? ""
        if modelID.hasPrefix("<") { return }            // "<synthetic>" placeholders
        // The same API message is logged once per content block: count it once.
        let key = (msg["id"] as? String).map { $0 + ((j["requestId"] as? String) ?? "") } ?? (j["uuid"] as? String ?? "")
        guard !key.isEmpty, seen[key] == nil else { return }
        seen[key] = ts
        func n(_ d: [String: Any]?, _ k: String) -> Int { (d?[k] as? NSNumber)?.intValue ?? 0 }
        let input = n(u, "input_tokens"), output = n(u, "output_tokens")
        let write = n(u, "cache_creation_input_tokens"), read = n(u, "cache_read_input_tokens")
        let split = u["cache_creation"] as? [String: Any]
        let w1h = min(write, n(split, "ephemeral_1h_input_tokens"))
        let cost = AIPricing.cost(modelID, input: input, output: output, write5m: write - w1h, write1h: w1h, read: read)
        let cwd = j["cwd"] as? String ?? ""
        entries.append(Entry(ts: ts, agent: .claude, model: modelID, project: Self.project(cwd),
                             input: input, output: output, cacheWrite: write, cacheRead: read, cost: cost))
    }

    private func codexLine(_ line: Data, _ st: inout FileState) {
        guard Self.codexMarks.contains(where: { line.range(of: $0) != nil }),
              let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let p = j["payload"] as? [String: Any] else { return }
        let type = j["type"] as? String
        if type == "session_meta" || type == "turn_context" {
            if let cwd = p["cwd"] as? String { st.project = Self.project(cwd) }
            if let mdl = p["model"] as? String, !mdl.isEmpty { st.codexModel = mdl }
            return
        }
        guard p["type"] as? String == "token_count", let ts = date(j["timestamp"]) else { return }
        if let rl = p["rate_limits"] as? [String: Any] {
            // Prefer the short (5 h) window when both are logged.
            let wins = [rl["primary"], rl["secondary"]].compactMap { $0 as? [String: Any] }
            let pick = wins.min { ($0["window_minutes"] as? Int ?? .max) < ($1["window_minutes"] as? Int ?? .max) }
            if let w = pick, let pct = (w["used_percent"] as? NSNumber)?.doubleValue,
               let reset = (w["resets_at"] as? NSNumber)?.doubleValue, codexLimit.map({ $0.at <= ts }) ?? true {
                codexLimit = (pct, w["window_minutes"] as? Int ?? 0, Date(timeIntervalSince1970: reset), ts)
            }
        }
        // Totals are cumulative per session and repeated on every event: count only the growth.
        guard let total = (p["info"] as? [String: Any])?["total_token_usage"] as? [String: Any] else { return }
        let now = ["input_tokens", "cached_input_tokens", "output_tokens"].map { (total[$0] as? NSNumber)?.intValue ?? 0 }
        let d = zip(now, st.codexTotal).map { max(0, $0 - $1) }
        st.codexTotal = now
        guard d.contains(where: { $0 > 0 }) else { return }
        let cached = min(d[1], d[0]), fresh = d[0] - cached   // OpenAI input includes the cached part
        let cost = AIPricing.cost(st.codexModel, input: fresh, output: d[2], write5m: 0, write1h: 0, read: cached)
        entries.append(Entry(ts: ts, agent: .codex, model: st.codexModel, project: st.project,
                             input: fresh, output: d[2], cacheWrite: 0, cacheRead: cached, cost: cost))
    }

    /// Folder name of a session's cwd; agent worktrees (`<repo>/.claude/worktrees/<name>`) count as their repo.
    private static func project(_ cwd: String) -> String {
        let base = cwd.components(separatedBy: "/.claude/worktrees/").first ?? cwd
        return (base as NSString).lastPathComponent
    }

    private func summarize(now: Date) -> AIUsageSummary {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var s = AIUsageSummary(loaded: true)
        var models: [String: AIUsageLine] = [:], projects: [String: AIUsageLine] = [:]
        s.week = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today).map { AIUsageDay(day: $0) } }
        for e in entries {
            let day = cal.startOfDay(for: e.ts)
            if let i = s.week.firstIndex(where: { $0.day == day }) {
                if e.agent == .claude { s.week[i].claude += e.tokens } else { s.week[i].codex += e.tokens }
                s.week[i].cost += e.cost
            }
            guard day == today else { continue }
            if e.agent == .claude { s.claudeToday.tokens += e.tokens; s.claudeToday.cost += e.cost }
            else { s.codexToday.tokens += e.tokens; s.codexToday.cost += e.cost }
            s.input += e.input; s.output += e.output; s.cacheWrite += e.cacheWrite; s.cacheRead += e.cacheRead
            let mk = e.model.replacingOccurrences(of: "claude-", with: "")
            models[mk, default: AIUsageLine(name: mk)].tokens += e.tokens; models[mk]!.cost += e.cost
            let pk = e.project.isEmpty ? "—" : e.project
            projects[pk, default: AIUsageLine(name: pk)].tokens += e.tokens; projects[pk]!.cost += e.cost
        }
        s.models = models.values.sorted { $0.cost > $1.cost }
        s.projects = projects.values.sorted { $0.cost > $1.cost }

        // Claude Code 5-hour blocks: a block starts at the hour of the first message after the previous one ended.
        var start: Date?
        for e in entries.lazy.filter({ $0.agent == .claude }).sorted(by: { $0.ts < $1.ts }) {
            if start.map({ e.ts >= $0.addingTimeInterval(AIUsageSummary.window) }) ?? true {
                start = cal.dateInterval(of: .hour, for: e.ts)?.start ?? e.ts
            }
        }
        if let b = start, now < b.addingTimeInterval(AIUsageSummary.window) {
            s.windowStart = b
            for e in entries where e.agent == .claude && e.ts >= b { s.windowTokens += e.tokens; s.windowCost += e.cost }
        }
        if let l = codexLimit, l.reset > now {
            s.codexLimitPercent = l.pct; s.codexLimitMinutes = l.minutes; s.codexLimitReset = l.reset
        }
        return s
    }
}
