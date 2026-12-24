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

struct GitHubWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    var body: some View {
        Card(width: HomeWidget(.github, style).width) {
            if style == .small {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: "arrow.triangle.pull").font(.system(size: 14, weight: .semibold))
                        .foregroundColor(m.ghReviews > 0 ? .orange : secondary)
                    Spacer(minLength: 0)
                    Text("\(m.ghReviews > 0 ? m.ghReviews : m.ghMine)").font(.system(size: 36, weight: .bold).monospacedDigit())
                        .foregroundColor(m.ghReviews > 0 ? .orange : .white)
                    Text(m.ghReviews > 0 ? "PR à relire" : "PR ouvertes").font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        WidgetHeader(symbol: "chevron.left.forwardslash.chevron.right", title: "GitHub")
                        Spacer()
                        if m.ghReviews > 0 {
                            Text("\(m.ghReviews) à relire").font(.system(size: 9, weight: .bold)).foregroundColor(.black)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color.orange))
                        }
                    }
                    if !m.ghError.isEmpty && m.ghRepos.isEmpty {
                        Spacer(minLength: 0)
                        Text(m.ghError).font(.system(size: 10)).foregroundColor(.red).lineLimit(2)
                        Spacer(minLength: 0)
                    } else if m.ghRepos.isEmpty {
                        Spacer(minLength: 0)
                        Text("Aucun dépôt épinglé").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        Text("Clique pour en épingler").font(.system(size: 10)).foregroundColor(secondary)
                        Spacer(minLength: 0)
                    } else {
                        ForEach(m.ghRepos.prefix(3)) { r in
                            HStack(spacing: 7) {
                                Circle().fill(r.ciColor).frame(width: 7, height: 7)
                                Text(r.name).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                Spacer(minLength: 4)
                                if style == .wide {
                                    Label("\(r.issues)", systemImage: "smallcircle.filled.circle").foregroundColor(tertiary)
                                    Label("\(r.stars)", systemImage: "star").foregroundColor(tertiary)
                                }
                                Label("\(r.prs)", systemImage: "arrow.triangle.pull").foregroundColor(r.prs > 0 ? secondary : tertiary)
                            }
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

struct GitHubDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            detailPanel {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        badge("\(m.ghReviews)", "à relire", m.ghReviews > 0 ? .orange : secondary) {
                            openURL("https://github.com/pulls/review-requested")
                        }
                        badge("\(m.ghMine)", "mes PR", .white) { openURL("https://github.com/pulls") }
                        Spacer()
                        Button { m.ghRefresh?() } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundColor(secondary)
                        }
                        .buttonStyle(.plain).help("Actualiser")
                    }
                    if m.ghRepos.isEmpty {
                        Spacer()
                        Text(m.ghError.isEmpty ? "Épingle un dépôt à droite →" : m.ghError)
                            .font(.system(size: 12)).foregroundColor(m.ghError.isEmpty ? secondary : .red).frame(maxWidth: .infinity)
                        Spacer()
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 6) { ForEach(m.ghRepos) { repoRow($0) } }
                        }
                    }
                }
            }
            detailPanel {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ÉPINGLER").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    TextField("owner/dépôt ou filtre", text: $m.ghQuery)
                        .textFieldStyle(.plain).font(.system(size: 11)).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .onSubmit {
                            let q = m.ghQuery.trimmingCharacters(in: .whitespaces)
                            if q.split(separator: "/").count == 2, !m.ghPinned.contains(q) { m.ghPinned.append(q); m.ghQuery = "" }
                        }
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 4) {
                            let q = m.ghQuery.lowercased()
                            ForEach(m.ghRecent.filter { q.isEmpty || $0.lowercased().contains(q) }.prefix(25), id: \.self) { full in
                                let on = m.ghPinned.contains(full)
                                Button {
                                    if on { m.ghPinned.removeAll { $0 == full } } else { m.ghPinned.append(full) }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: on ? "pin.fill" : "pin").font(.system(size: 9))
                                            .foregroundColor(on ? m.theme.tokens.accent : tertiary)
                                        Text(full).font(.system(size: 10)).foregroundColor(on ? .white : secondary).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(width: 210)
        }
    }

    private func badge(_ n: String, _ t: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(n).font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundColor(c)
                Text(t).font(.system(size: 10)).foregroundColor(secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func repoRow(_ r: GHRepo) -> some View {
        Button { openURL(r.url) } label: {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(r.ciColor).frame(width: 8, height: 8).padding(.top, 4)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(r.id).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        Spacer(minLength: 4)
                        Label("\(r.prs)", systemImage: "arrow.triangle.pull")
                        Label("\(r.issues)", systemImage: "smallcircle.filled.circle")
                        Label("\(r.stars)", systemImage: "star")
                    }
                    .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundColor(secondary)
                    HStack(spacing: 6) {
                        Text(r.message).lineLimit(1)
                        Spacer(minLength: 4)
                        if let p = r.pushed { Text(relativeFormatter.localizedString(for: p, relativeTo: Date())) }
                    }
                    .font(.system(size: 9)).foregroundColor(tertiary)
                }
                Button { m.ghPinned.removeAll { $0 == r.id } } label: {
                    Image(systemName: "pin.slash").font(.system(size: 9)).foregroundColor(tertiary)
                }
                .buttonStyle(.plain).help("Désépingler")
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ouvrir sur GitHub")
    }
}

// MARK: - Registration

extension HomeCard { static let github = HomeCard(rawValue: "github") }

extension WidgetSpec {
    static let github = WidgetSpec(.github, "GitHub", looks: [(.standard, 210), (.small, 112), (.wide, 300)],
        view: { AnyView(GitHubWidget(m: $0, style: $1)) }, detail: { AnyView(GitHubDetail(m: $0)) })
}
