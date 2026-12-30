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

/// GitHub pinned repos, review requests and own open PRs through `gh api graphql`.
final class GitHubService: NotchService {
    private let model: IslandModel
    private let queue = DispatchQueue(label: "notch.github")
    private var last = Date.distantPast
    private let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"].first { FileManager.default.isExecutableFile(atPath: $0) }
    init(model: IslandModel) { self.model = model }

    func start() {
        model.ghRefresh = { [weak self] in
            guard let self, Date().timeIntervalSince(self.last) > 30 else { return }
            self.refresh()
        }
        refresh()
        Repeating.every(300) { [weak self] in self?.refresh() }
    }

    /// `partial`: keep the output even when gh fails (GraphQL answers the parts it could, plus errors).
    private func run(_ args: [String], partial: Bool = false) -> Data? {
        guard let gh else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: gh)
        p.arguments = args
        // stderr unread would fill its pipe and block gh: dropped.
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 || (partial && !data.isEmpty) ? data : nil
    }

    private func refresh() {
        last = Date()
        let pinned = model.ghPinned
        queue.async { [weak self] in
            guard let self else { return }
            guard self.gh != nil else {
                DispatchQueue.main.async { self.model.ghError = "gh introuvable (brew install gh)" }; return
            }
            var parts = [
                "reviews: search(query: \"is:pr is:open review-requested:@me archived:false\", type: ISSUE) { issueCount }",
                "mine: search(query: \"is:pr is:open author:@me archived:false\", type: ISSUE) { issueCount }",
            ]
            for (i, full) in pinned.enumerated() {
                let p = full.split(separator: "/").map(String.init)
                // GitHub names only (also keeps a stray quote out of the query).
                guard p.count == 2, p.allSatisfy({ $0.range(of: #"^[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil })
                else { continue }
                parts.append("""
                r\(i): repository(owner: "\(p[0])", name: "\(p[1])") { nameWithOwner url stargazerCount pushedAt \
                pullRequests(states: OPEN) { totalCount } issues(states: OPEN) { totalCount } \
                defaultBranchRef { target { ... on Commit { messageHeadline statusCheckRollup { state } } } } }
                """)
            }
            // A renamed or deleted pinned repo is an error for its part only: the rest still shows.
            let data = self.run(["api", "graphql", "-f", "query=query { \(parts.joined(separator: " ")) }"], partial: true)
            let recent = self.run(["api", "user/repos?per_page=40&sort=pushed"])
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["data"] as? [String: Any]
            let iso = ISO8601DateFormatter()
            var repos: [GHRepo] = []
            for i in pinned.indices {
                guard let r = j?["r\(i)"] as? [String: Any], let name = r["nameWithOwner"] as? String else { continue }
                let target = (r["defaultBranchRef"] as? [String: Any])?["target"] as? [String: Any]
                repos.append(GHRepo(id: name, url: r["url"] as? String ?? "https://github.com/\(name)",
                                    stars: r["stargazerCount"] as? Int ?? 0,
                                    prs: (r["pullRequests"] as? [String: Any])?["totalCount"] as? Int ?? 0,
                                    issues: (r["issues"] as? [String: Any])?["totalCount"] as? Int ?? 0,
                                    ci: (target?["statusCheckRollup"] as? [String: Any])?["state"] as? String,
                                    message: target?["messageHeadline"] as? String ?? "",
                                    pushed: (r["pushedAt"] as? String).flatMap { iso.date(from: $0) }))
            }
            let names = (recent.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? [])
                .compactMap { $0["full_name"] as? String }
            DispatchQueue.main.async {
                if j == nil { self.model.ghError = "gh n'a pas répondu (gh auth status)" ; return }
                self.model.ghError = ""
                self.model.ghRepos = repos
                self.model.ghReviews = (j?["reviews"] as? [String: Any])?["issueCount"] as? Int ?? 0
                self.model.ghMine = (j?["mine"] as? [String: Any])?["issueCount"] as? Int ?? 0
                if !names.isEmpty { self.model.ghRecent = names }
            }
        }
    }
}
