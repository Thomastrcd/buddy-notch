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

/// Volume / brightness: icon on the left, level bar on the right.
struct LevelView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let hud = m.level ?? LevelHUD(kind: .volume, value: 0, muted: false)
        let v = hud.muted ? 0 : max(0, min(1, hud.value))
        HStack(spacing: 0) {
            Image(systemName: hud.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(hud.iconColor)
                .frame(width: IslandModel.echoEar)
            Spacer(minLength: m.notchW)
            if let label = hud.label {
                Text(label).font(.system(size: 11, weight: .semibold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.75)
                    .frame(width: IslandModel.echoEar)
            } else {
            HStack(spacing: 7) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(Color.white).frame(width: 62 * v)
                }
                .frame(width: 62, height: 5)
                Text("\(Int((v * 100).rounded()))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(secondary)
                    .frame(width: 24, alignment: .trailing)
            }
            .frame(width: IslandModel.echoEar)
            .animation(.spring(response: 0.25, dampingFraction: 0.85), value: v)
            }
        }
        .frame(height: m.notchH)
    }
}

/// End-of-turn card: who finished, where, how long, how many tool calls.
struct NoticeView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        if let n = m.notice {
            HStack(spacing: 14) {
                icon(n)
                VStack(alignment: .leading, spacing: 2) {
                    if !n.app.isEmpty {
                        Text(n.app).font(.system(size: 11, weight: .medium)).foregroundColor(tertiary).lineLimit(1)
                    }
                    Text(n.subtitle.isEmpty ? n.title : "\(n.title) · \(n.subtitle)")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    if !n.body.isEmpty {
                        Text(n.body).font(.system(size: 12)).foregroundColor(secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 26)
            .padding(.top, m.notchH + 8)
            .frame(maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture {
                if let b = n.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
                m.dismissNotice()
            }
        }
    }
    @ViewBuilder private func icon(_ n: Notice) -> some View {
        if let b = n.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 44, height: 44)
        } else {
            Image(systemName: "bell.badge.fill").font(.system(size: 18)).foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.12)))
        }
    }
}

/// A banner opened by hovering it: whole text, open the app or dismiss.
struct NoticeFullView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        if let n = m.notice {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    icon(n)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.app.isEmpty ? "Notification" : n.app)
                            .font(.system(size: 12, weight: .medium)).foregroundColor(tertiary).lineLimit(1)
                        Text(n.title).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(2)
                        if !n.subtitle.isEmpty {
                            Text(n.subtitle).font(.system(size: 13, weight: .semibold)).foregroundColor(secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !n.body.isEmpty {
                    Text(n.body).font(.system(size: 13)).foregroundColor(.white.opacity(0.85))
                        .lineLimit(5).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Spacer()
                    Button { m.dismissNotice() } label: {
                        Text("Fermer").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }.buttonStyle(.plain)
                    if let b = n.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
                        Button {
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                            m.dismissNotice()
                        } label: {
                            Text(n.app.isEmpty ? "Ouvrir" : "Ouvrir \(n.app)").font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black).lineLimit(1)
                                .padding(.horizontal, 16).padding(.vertical, 8)
                                .background(Capsule().fill(Color.white))
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    @ViewBuilder private func icon(_ n: Notice) -> some View {
        if let b = n.bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 52, height: 52)
        } else {
            Image(systemName: "bell.badge.fill").font(.system(size: 22)).foregroundColor(.white)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.12)))
        }
    }
}

struct RecapView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        if let r = m.recap {
            let d = Int(r.duration.rounded())
            let time = d >= 3_600 ? "\(d / 3_600) h \(d % 3_600 / 60) min"
                : d >= 60 ? "\(d / 60) min \(d % 60) s" : "\(d) s"
            HStack(spacing: 12) {
                AgentLogo(agent: r.agent, size: 30)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 12))
                            .foregroundColor(.green).background(Circle().fill(Color.black)).offset(x: 3, y: 3)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.project.isEmpty ? "\(r.name) a terminé" : "\(r.name) a terminé · \(r.project)")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    HStack(spacing: 10) {
                        Label(time, systemImage: "clock").font(.system(size: 11)).foregroundColor(secondary)
                        Label("\(r.tools) action\(r.tools > 1 ? "s" : "")", systemImage: "hammer")
                            .font(.system(size: 11)).foregroundColor(secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, m.notchH + 8)
        }
    }
}

/// Copy echo: icon pops in on the left, preview on the right, a light sweeps the bottom edge.
struct EchoView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        let start = m.echoStart
        TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
            let e = max(0, ctx.date.timeIntervalSince(start))
            // Damped spring from 0.4 to 1.
            let pop = 1 - 0.6 * exp(-7 * e) * cos(12 * e)
            let sweep = min(1, e / 0.9)
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    HStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                .scaleEffect(pop)
                            Text("Copié").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                                .opacity(min(1, e * 5))
                        }
                        .frame(width: IslandModel.echoEar)
                        Spacer(minLength: m.notchW)
                        preview.frame(width: IslandModel.echoEar - 12, alignment: .leading)
                            .padding(.trailing, 12)
                            .opacity(min(1, max(0, (e - 0.1) * 5)))
                    }
                    .frame(height: m.notchH)

                    // Light sweep along the bottom edge, once.
                    Capsule()
                        .fill(LinearGradient(colors: [.clear, .white.opacity(0.9), .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 90, height: 2.5)
                        .blur(radius: 1.5)
                        .offset(x: (sweep * 2 - 1) * (geo.size.width / 2 + 45))
                        .opacity(sweep < 1 ? 1 : 0)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let item = m.echo {
            switch item.kind {
            case .text:
                Text(item.preview).font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
            case .image(let thumb, _):
                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            case .files(let urls):
                HStack(spacing: 5) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path))
                        .resizable().frame(width: 18, height: 18)
                    Text(item.preview).font(.system(size: 11)).foregroundColor(secondary).lineLimit(1)
                }
            }
        }
    }
}
