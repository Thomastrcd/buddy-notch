import AppKit
import SwiftUI
import Foundation

/// One check of a PR's latest commit (CheckRun or legacy StatusContext), state normalised.
struct CICheck: Equatable, Hashable {
    let name: String
    let state: String       // SUCCESS, FAILURE, PENDING, SKIPPED
    let url: String?
}

struct CIPR: Identifiable, Equatable {
    var id: String { url }
    let repo: String        // owner/name
    let number: Int
    let title: String
    let url: String
    let draft: Bool
    let ci: String?         // statusCheckRollup: SUCCESS, FAILURE, ERROR, PENDING, EXPECTED; nil = no checks
    let review: String?     // APPROVED, CHANGES_REQUESTED, REVIEW_REQUIRED
    let mergeable: String?  // MERGEABLE, CONFLICTING, UNKNOWN
    let checks: [CICheck]
    var ref: String { "\(repo.split(separator: "/").last.map(String.init) ?? repo)#\(number)" }
    var failing: Bool { ci == "FAILURE" || ci == "ERROR" }
    var running: Bool { ci == "PENDING" || ci == "EXPECTED" }
}

struct CIState: Equatable {
    var mine: [CIPR] = []
    var reviews: [CIPR] = []    // review requested from the user
    var error = ""              // French hint when gh is missing / logged out / silent
    var loaded = false
    var failing: Int { mine.filter(\.failing).count }
    var running: Int { mine.filter(\.running).count }
    /// What needs the user first: broken CI, then reviews owed, then conflicts, then running CI.
    var urgent: [CIPR] {
        let rank: (CIPR, Bool) -> Int = { p, review in
            if !review && p.failing { return 0 }
            if review { return 1 }
            if p.mergeable == "CONFLICTING" || p.review == "CHANGES_REQUESTED" { return 2 }
            if p.running { return 3 }
            return 4
        }
        let all = mine.map { ($0, false) } + reviews.filter { r in !mine.contains { $0.id == r.id } }.map { ($0, true) }
        return all.enumerated().sorted { (rank($0.element.0, $0.element.1), $0.offset) < (rank($1.element.0, $1.element.1), $1.offset) }
            .map(\.element.0)
    }
    func isReview(_ p: CIPR) -> Bool { reviews.contains { $0.id == p.id } && !mine.contains { $0.id == p.id } }
}

/// Runs the gh CLI: stdout kept (even on failure when `partial`, GraphQL answers what it can), stderr read apart.
enum GHCLI {
    static let path: String? = {
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/gh" }
        return (["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"] + env)
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    struct Result { let out: Data; let err: String; let ok: Bool }

    static func run(_ args: [String], timeout: TimeInterval = 25) -> Result? {
        guard let path else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["GH_PROMPT_DISABLED"] = "1"; env["NO_COLOR"] = "1"   // never wait on a prompt
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { return nil }
        // stderr drained in parallel: a full pipe would block gh.
        var errData = Data()
        let g = DispatchGroup(); g.enter()
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); g.wait(); kill.cancel()
        return Result(out: data, err: String(data: errData, encoding: .utf8) ?? "", ok: p.terminationStatus == 0)
    }
}

/// Own open PRs with their CI rollup, and PRs waiting for the user's review, via one `gh api graphql`.
final class CIService: NotchService {
    private let model: IslandModel
    private let queue = DispatchQueue(label: "notch.ci")
    private var last = Date.distantPast
    private var busy = false
    private var seen: [String: String]?     // PR url → last rollup; nil until the first load (no HUD then)
    init(model: IslandModel) { self.model = model }

    func start() {
        model.ciRefresh = { [weak self] in
            guard let self, Date().timeIntervalSince(self.last) > 15 else { return }
            self.refresh()
        }
        refresh()
        Repeating.every(20) { [weak self] in
            guard let self else { return }
            let age = Date().timeIntervalSince(self.last)
            // Fast while a check runs (to catch its end), slower otherwise.
            if age > 115 || (self.model.ci.running > 0 && age > 18) || (self.model.hovering && age > 45) { self.refresh() }
        }
    }

    private static let query = """
    query { \
    mine: search(query: "is:pr is:open author:@me archived:false sort:updated-desc", type: ISSUE, first: 25) { nodes { ...P } } \
    reviews: search(query: "is:pr is:open review-requested:@me archived:false sort:updated-desc", type: ISSUE, first: 25) { nodes { ...P } } } \
    fragment P on PullRequest { number title url isDraft reviewDecision mergeable repository { nameWithOwner } \
    commits(last: 1) { nodes { commit { statusCheckRollup { state contexts(first: 50) { nodes { __typename \
    ... on CheckRun { name conclusion status detailsUrl } ... on StatusContext { context state targetUrl } } } } } } } }
    """

    private func refresh() {
        guard !busy else { return }
        busy = true; last = Date()
        queue.async { [weak self] in
            guard let self else { return }
            let r = GHCLI.run(["api", "graphql", "-f", "query=\(Self.query)"])
            let j = r.flatMap { $0.out.isEmpty ? nil : try? JSONSerialization.jsonObject(with: $0.out) as? [String: Any] }?["data"] as? [String: Any]
            let error: String
            if GHCLI.path == nil { error = "Installe et connecte gh : gh auth login" }
            else if j == nil, let e = r?.err.lowercased(), e.contains("auth login") || e.contains("not logged") || e.contains("401") {
                error = "Installe et connecte gh : gh auth login"
            } else if j == nil { error = "gh n'a pas répondu (gh auth status)" }
            else { error = "" }
            let mine = Self.prs(j?["mine"]), reviews = Self.prs(j?["reviews"])
            DispatchQueue.main.async {
                self.busy = false
                guard j != nil else { self.model.ci.error = error; return }
                self.notify(mine)
                self.model.ci = CIState(mine: mine, reviews: reviews, error: "", loaded: true)
            }
        }
    }

    /// HUD when one of the user's PRs leaves PENDING for a verdict.
    private func notify(_ mine: [CIPR]) {
        defer { seen = Dictionary(mine.map { ($0.url, $0.ci ?? "") }, uniquingKeysWith: { a, _ in a }) }
        guard let seen else { return }
        let done = mine.filter { p in (seen[p.url] == "PENDING" || seen[p.url] == "EXPECTED") && (p.failing || p.ci == "SUCCESS") }
        guard let p = done.first(where: \.failing) ?? done.first else { return }
        model.showLevel(LevelHUD(kind: .command, value: 1, muted: false,
                                 label: p.failing ? "CI échouée · \(p.ref)" : "CI réussie · \(p.ref)",
                                 icon: p.failing ? "xmark.octagon.fill" : "checkmark.seal.fill",
                                 color: p.failing ? .red : .green), duration: 3)
    }

    static func prs(_ search: Any?) -> [CIPR] {
        let nodes = (search as? [String: Any])?["nodes"] as? [[String: Any]] ?? []
        return nodes.compactMap { n in
            guard let url = n["url"] as? String, let num = n["number"] as? Int else { return nil }
            let commit = (((n["commits"] as? [String: Any])?["nodes"] as? [[String: Any]])?.first?["commit"]) as? [String: Any]
            let rollup = commit?["statusCheckRollup"] as? [String: Any]
            let ctx = ((rollup?["contexts"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            let checks: [CICheck] = ctx.compactMap { c in
                if c["__typename"] as? String == "StatusContext" {
                    guard let name = c["context"] as? String else { return nil }
                    let s = c["state"] as? String ?? ""
                    return CICheck(name: name, state: s == "ERROR" ? "FAILURE" : s == "EXPECTED" ? "PENDING" : s,
                                   url: c["targetUrl"] as? String)
                }
                guard let name = c["name"] as? String else { return nil }
                let state: String
                if c["status"] as? String != "COMPLETED" { state = "PENDING" }
                else {
                    switch c["conclusion"] as? String {
                    case "SUCCESS": state = "SUCCESS"
                    case "NEUTRAL", "SKIPPED", "STALE": state = "SKIPPED"
                    default: state = "FAILURE"     // FAILURE, CANCELLED, TIMED_OUT, ACTION_REQUIRED, STARTUP_FAILURE
                    }
                }
                return CICheck(name: name, state: state, url: c["detailsUrl"] as? String)
            }
            return CIPR(repo: (n["repository"] as? [String: Any])?["nameWithOwner"] as? String ?? "",
                        number: num, title: n["title"] as? String ?? "", url: url,
                        draft: n["isDraft"] as? Bool ?? false, ci: rollup?["state"] as? String,
                        review: n["reviewDecision"] as? String, mergeable: n["mergeable"] as? String,
                        // Failures first: they are what the detail page is read for.
                        checks: checks.enumerated().sorted { (Self.order($0.element.state), $0.offset) < (Self.order($1.element.state), $1.offset) }.map(\.element))
        }
    }
    private static func order(_ s: String) -> Int { s == "FAILURE" ? 0 : s == "PENDING" ? 1 : s == "SUCCESS" ? 2 : 3 }
}
