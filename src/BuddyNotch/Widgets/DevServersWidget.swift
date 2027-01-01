import AppKit
import SwiftUI

// MARK: - Helpers

private func openServer(_ s: DevServer) { if let u = s.url { NSWorkspace.shared.open(u) } }

/// "~/dev/app" for display.
private func shortPath(_ p: String) -> String {
    let home = NSHomeDirectory()
    return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
}

private func uptime(_ start: Date?, _ now: Date) -> String {
    guard let start else { return "—" }
    let m = max(0, Int(now.timeIntervalSince(start) / 60))
    if m < 1 { return "< 1 min" }
    if m < 60 { return "\(m) min" }
    if m < 1440 { return String(format: "%d h %02d", m / 60, m % 60) }
    return "\(m / 1440) j"
}

private func serverSymbol(_ s: DevServer) -> String { s.isContainer ? "shippingbox.fill" : "server.rack" }

/// Row waiting for the second tap on its stop button (one at a time, shared by cards and detail).
private final class StopConfirm: ObservableObject {
    static let shared = StopConfirm()
    @Published var id: String?
}

/// Stop button with an in-place confirmation: first tap asks "Arrêter ?", second one stops.
private struct StopButton: View {
    @ObservedObject var m: IslandModel
    let server: DevServer
    @ObservedObject var c = StopConfirm.shared
    var body: some View {
        let asking = c.id == server.id
        Button {
            if asking { c.id = nil; m.devServerStop?(server) }
            else {
                c.id = server.id
                // Unanswered question fades back to the plain button.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [c, id = server.id] in if c.id == id { c.id = nil } }
            }
        } label: {
            if asking {
                Text("Arrêter ?").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 6).frame(height: 15).background(Capsule().fill(Color.red.opacity(0.85)))
            } else {
                Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundColor(tertiary)
            }
        }
        .buttonStyle(.plain).help(server.isContainer ? "docker stop" : "Arrêter (SIGTERM)")
    }
}

/// Compact row on the cards: port, kind, project folder; click opens the browser.
private struct ServerRow: View {
    @ObservedObject var m: IslandModel
    let server: DevServer
    let font: CGFloat
    let showFolder: Bool
    var body: some View {
        HStack(spacing: 5) {
            Button { openServer(server) } label: {
                HStack(spacing: 5) {
                    Text(":\(server.port)").font(.system(size: font, weight: .bold).monospacedDigit())
                        .foregroundColor(m.theme.tokens.accent)
                    Text(server.kind).font(.system(size: font, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    if showFolder, let f = server.folder {
                        Text((f as NSString).lastPathComponent).font(.system(size: font - 1)).foregroundColor(secondary).lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Ouvrir http://localhost:\(server.port)")
            StopButton(m: m, server: server)
        }
    }
}

// MARK: - Views

struct DevServersWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    var body: some View {
        let list = m.devServers
        let accent = m.theme.tokens.accent
        Card(width: HomeWidget(.devServers, style).width) {
            if list.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "server.rack", title: style == .small ? "Serveurs" : "Serveurs locaux", tint: accent)
                    Spacer(minLength: 0)
                    Text("Aucun").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Lance npm run dev…").font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
                }
            } else {
                switch style {
                case .small:
                    VStack(alignment: .leading, spacing: 1) {
                        Image(systemName: "server.rack").font(.system(size: 13, weight: .semibold)).foregroundColor(accent)
                        Spacer(minLength: 0)
                        Text("\(list.count)").font(.system(size: 34, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        // Newest first: the server just started.
                        Button { openServer(list[0]) } label: {
                            Text(":\(list[0].port) · \(list[0].kind)").font(.system(size: 10, weight: .medium))
                                .foregroundColor(secondary).lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                case .wide:
                    VStack(alignment: .leading, spacing: 1) {
                        header(list.count, accent).padding(.bottom, 2)
                        ForEach(list.prefix(5)) { s in
                            ServerRow(m: m, server: s, font: 10.5, showFolder: true).frame(height: 13)
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 3) {
                        header(list.count, accent).padding(.bottom, 3)
                        ForEach(list.prefix(3)) { s in
                            ServerRow(m: m, server: s, font: 11, showFolder: false).frame(height: 17)
                        }
                    }
                }
            }
        }
    }

    private func header(_ n: Int, _ tint: Color) -> some View {
        WidgetHeader(symbol: "server.rack", title: n > 1 ? "\(n) serveurs" : "1 serveur", tint: tint)
    }
}

struct DevServersDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let list = m.devServers, now = m.clock
        detailPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SERVEURS LOCAUX").font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
                    Spacer()
                    Text(list.isEmpty ? "" : "\(list.count) en écoute").font(.system(size: 10, weight: .semibold)).foregroundColor(secondary)
                }
                if list.isEmpty {
                    Text("Aucun serveur de développement en écoute (ports ≥ 1024).").font(.system(size: 11)).foregroundColor(secondary)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) { ForEach(list) { s in row(s, now) } }
                }
            }
        }
    }

    private func row(_ s: DevServer, _ now: Date) -> some View {
        HStack(spacing: 8) {
            Image(systemName: serverSymbol(s)).font(.system(size: 13, weight: .semibold)).foregroundColor(m.theme.tokens.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(s.ports.map { ":\($0)" }.joined(separator: " ")).font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundColor(.white).lineLimit(1)
                    Text(s.kind).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary).lineLimit(1)
                    Text(s.name).font(.system(size: 10)).foregroundColor(tertiary).lineLimit(1)
                }
                Text(s.folder.map(shortPath) ?? "—").font(.system(size: 9)).foregroundColor(tertiary)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text(uptime(s.started, now)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                Text(s.pid.map { "PID \($0)" } ?? "Docker").font(.system(size: 9).monospacedDigit()).foregroundColor(tertiary)
            }
            Button { openServer(s) } label: {
                Image(systemName: "safari").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 24, height: 22).background(Capsule().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain).help("Ouvrir http://localhost:\(s.port)")
            StopButton(m: m, server: s).frame(minWidth: 16)
        }
    }
}

// MARK: - Registration

extension HomeCard { static let devServers = HomeCard(rawValue: "devServers") }

extension WidgetSpec {
    static let devServers = WidgetSpec(.devServers, "Serveurs locaux", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(DevServersWidget(m: $0, style: $1)) }, detail: { AnyView(DevServersDetail(m: $0)) })
}
