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

struct AgentsCountWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let active = m.sessions.filter { $0.state != .done }
        let waiting = m.sessions.contains { $0.state == .attention }
        Card(width: 112) {
            VStack(alignment: .leading, spacing: 2) {
                if m.sessions.isEmpty {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundColor(secondary)
                } else {
                    LumiRow(sessions: Array(m.sessions.prefix(4)), size: 10)   // Lumi: one firefly per agent
                }
                Spacer(minLength: 0)
                Text("\(active.count)").font(.system(size: 38, weight: .bold).monospacedDigit())
                    .foregroundColor(waiting ? .orange : .white)
                Text(waiting ? "t'attend" : active.count > 1 ? "agents actifs" : active.count == 1 ? "agent actif" : "au repos")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(waiting ? .orange : secondary)
            }
        }
    }
}

struct AgentsWideWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 300) {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(symbol: "sparkles", title: "Agents")
                if m.sessions.isEmpty {
                    Spacer(minLength: 0)
                    Text("Aucun agent actif").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Spacer(minLength: 0)
                } else {
                    ForEach(m.sessions.prefix(3)) { s in
                        HStack(spacing: 8) {
                            AgentDot(session: s, size: 12).frame(width: 18)
                            Text(s.project.isEmpty ? s.name : s.project)
                                .font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                            Text(s.message.isEmpty ? s.stateText : s.message)
                                .font(.system(size: 10)).foregroundColor(s.state == .working ? secondary : s.color).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct AgentsDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        if m.sessions.isEmpty {
            detailPanel {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 22)).foregroundColor(tertiary)
                    Text("Aucun agent actif").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("Lance Claude Code ou Copilot CLI : leurs sessions apparaîtront ici.")
                        .font(.system(size: 11)).foregroundColor(secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(m.sessions) { s in row(s) }
                }
            }
        }
    }
    private func row(_ s: AgentSession) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AgentDot(session: s, size: 18).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(s.project.isEmpty ? s.name : "\(s.name) · \(s.project)")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(s.stateText).font(.system(size: 11, weight: .medium)).foregroundColor(s.state == .working ? secondary : s.color)
                    Spacer(minLength: 0)
                    TimelineView(.periodic(from: s.since, by: 1)) { ctx in
                        Text(Self.ago(ctx.date.timeIntervalSince(s.turnStart ?? s.since)))
                            .font(.system(size: 10).monospacedDigit()).foregroundColor(tertiary)
                    }
                }
                if !s.message.isEmpty {
                    Text(s.message).font(.system(size: 11)).foregroundColor(secondary).lineLimit(2)
                }
                HStack(spacing: 12) {
                    if s.tools > 0 { Label("\(s.tools) outils", systemImage: "wrench.and.screwdriver").foregroundColor(tertiary) }
                    if !s.cwd.isEmpty {
                        Button { NSWorkspace.shared.open(URL(fileURLWithPath: s.cwd)) } label: {
                            Label(Self.short(s.cwd), systemImage: "folder").foregroundColor(secondary)
                        }
                        .buttonStyle(.plain).help("Ouvrir le dossier dans le Finder")
                    }
                    Spacer(minLength: 0)
                    if m.on(.autoApprove) {
                        let key = m.trustKey(s), on = m.trusted.contains(key)
                        Button { if on { m.trusted.remove(key) } else { m.trusted.insert(key) } } label: {
                            Label(on ? "Auto-approve actif" : "Auto-approve", systemImage: on ? "bolt.shield.fill" : "bolt.shield")
                                .foregroundColor(on ? .green : secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Les commandes non risquées de cette session passent sans demander")
                    }
                }
                .font(.system(size: 10, weight: .medium))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }
    static func ago(_ t: TimeInterval) -> String {
        let s = Int(max(0, t)); return s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min" : "\(s / 3600) h \(s / 60 % 60)"
    }
    static func short(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

/// Standard look of the widget.
struct AgentsCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 150) {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(symbol: "sparkles", title: "Agents",
                             tint: m.sessions.contains { $0.state == .attention } ? .orange : nil)
                if m.sessions.isEmpty {
                    Spacer(minLength: 0)
                    Text(m.agent == .approved ? "Autorisé" : m.agent == .denied ? "Refusé" : "Au repos")
                        .font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    Text("Aucun agent actif").font(.system(size: 11)).foregroundColor(secondary)
                } else {
                    ForEach(m.sessions.prefix(3)) { s in
                        HStack(spacing: 7) {
                            AgentDot(session: s, size: 14).frame(width: 22)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(s.project.isEmpty ? s.name : "\(s.name) · \(s.project)")
                                    .font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                Text(s.stateText).font(.system(size: 10)).foregroundColor(s.state == .working ? secondary : s.color)
                            }
                            if m.trusted.contains(m.trustKey(s)) {
                                Spacer(minLength: 0)
                                Button { m.trusted.remove(m.trustKey(s)) } label: {
                                    Image(systemName: "bolt.shield.fill").font(.system(size: 11)).foregroundColor(.green)
                                }
                                .buttonStyle(.plain)
                                .help("Auto-approve actif — clic pour le retirer")
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

}


// MARK: - Registration

extension HomeCard { static let agents = HomeCard(rawValue: "agents") }

extension WidgetSpec {
    static let agents = WidgetSpec(.agents, "Agents", looks: [(.standard, 150), (.count, 112), (.wide, 300)],
        view: { m, st in
            switch st {
            case .count: return AnyView(AgentsCountWidget(m: m))
            case .wide: return AnyView(AgentsWideWidget(m: m))
            default: return AnyView(AgentsCard(m: m))
            }
        },
        detail: { AnyView(AgentsDetail(m: $0)) })
}
