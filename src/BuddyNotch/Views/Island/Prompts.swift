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

struct PillButton: View {
    let title: String
    let primary: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundColor(primary ? .black : .white)
                .padding(.horizontal, 16).padding(.vertical, 7)
                .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// AskUserQuestion from the notch: one row of option pills per question.
struct QuestionView: View {
    @ObservedObject var m: IslandModel
    let r: PermissionRequest
    let qs: [AskQuestion]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AgentLogo(agent: r.agent, size: 18)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "questionmark.circle.fill").font(.system(size: 9))
                            .foregroundColor(.orange).background(Circle().fill(Color.black)).offset(x: 3, y: 3)
                    }
                Text(r.title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                Spacer()
                if !r.project.isEmpty {
                    Text(r.project).font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
            }
            ForEach(Array(qs.enumerated()), id: \.offset) { i, q in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if !q.header.isEmpty {
                            Text(q.header.uppercased()).font(.system(size: 9, weight: .bold)).foregroundColor(.orange)
                        }
                        Text(q.question).font(.system(size: 12, weight: .medium)).foregroundColor(.white).lineLimit(2)
                        if q.multi { Text("plusieurs choix").font(.system(size: 9)).foregroundColor(tertiary) }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(q.options.enumerated()), id: \.offset) { j, label in
                                let on = (m.picks[i] ?? []).contains(label)
                                Button { m.togglePick(i, label, multi: q.multi) } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: on ? (q.multi ? "checkmark.square.fill" : "largecircle.fill.circle")
                                                             : (q.multi ? "square" : "circle"))
                                            .font(.system(size: 10))
                                        Text(label).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                    }
                                    .foregroundColor(on ? .black : .white)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.1)))
                                }
                                .buttonStyle(.plain)
                                .help(q.details[j])
                            }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button(action: m.terminal) {
                    Label("Répondre dans Claude", systemImage: "terminal")
                        .font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                }
                .buttonStyle(.plain)
                Spacer()
                PillButton(title: "Envoyer", primary: true, action: m.sendAnswers)
                    .opacity(m.canSend ? 1 : 0.4).disabled(!m.canSend)
            }
            .disabled(!m.buttonsEnabled)
        }
        .padding(.horizontal, 18)
    }
}

struct PermissionView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        if let r = m.request, let qs = r.questions {
            QuestionView(m: m, r: r, qs: qs)
        } else if let r = m.request {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    AgentLogo(agent: r.agent, size: 18)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 9))
                                .foregroundColor(.orange).background(Circle().fill(Color.black)).offset(x: 3, y: 3)
                        }
                    Text(r.title)
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Spacer()
                    if m.waitingCount > 0 {
                        Text("+\(m.waitingCount) en attente").font(.system(size: 10, weight: .semibold)).foregroundColor(.orange)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(Color.orange.opacity(0.14)))
                            .help("D'autres sessions attendent une réponse : elles s'afficheront ensuite.")
                    }
                    if !r.project.isEmpty {
                        Text(r.project).font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                }

                MaybeScroll(.vertical) {
                    Text(r.cmd).font(.system(size: 12, design: .monospaced)).foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: 58)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))

                HStack(spacing: 10) {
                    Button(action: m.terminal) {
                        Label("Répondre dans le terminal", systemImage: "terminal")
                            .font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                    }
                    .buttonStyle(.plain)
                    TimelineView(.periodic(from: r.started, by: 1)) { ctx in
                        let s = max(0, Int(ctx.date.timeIntervalSince(r.started)))
                        Text(String(format: "%d:%02d", s / 60, s % 60))
                            .font(.system(size: 11).monospacedDigit()).foregroundColor(tertiary)
                    }
                    Spacer()
                    PillButton(title: "Refuser", primary: false, action: m.deny)
                    if m.on(.autoApprove) {
                    PillButton(title: "Toujours", primary: false, action: m.allowAlways)
                        .help("Autoriser et faire confiance à cette session : ses prochaines commandes passent seules (les commandes à risque demandent toujours).")
                    }
                    PillButton(title: "Autoriser", primary: true, action: m.allow)
                }
                .disabled(!m.buttonsEnabled)
                .opacity(m.buttonsEnabled ? 1 : 0.5)
            }
            .padding(.horizontal, 18)
        }
    }
}
