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

struct IslandRoot: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        let mode = m.mode
        let size = m.size(mode)
        let s = m.shoulder(mode)
        let shape = IslandShape(bottomRadius: m.bottomRadius(mode), shoulder: s, roundTop: false)
        // Launch animation → closed island: the buddy sits where its walker appears, so crossfade in place.
        let soft = mode == .arrival || m.afterArrival
        // Closing the open island: it shrinks to the closed size while still showing the open content (the opening in
        // reverse); the closed island's content appears when it is done.
        let closingOpen = m.closing && (mode == .compact || mode == .closed)
        let shown: IslandMode = closingOpen ? .expanded : mode

        // Clock-driven glow (no @State): pulses only while a permission waits.
        let perm = mode == .permission
        let lvl = mode == .level ? m.level : nil
        let preview = m.lightPreview
        let wantPerm = (perm && m.on(.lightPermission)) || preview
        let lit = (wantPerm || (lvl != nil && m.on(.lightLevels))) && !m.quiet && m.lightStyle != .off
        // Permission: whole menu bar. Levels: the lit width follows the value.
        let span: Double = wantPerm ? 1 : lvl?.span ?? 0
        let w = size.width + 2 * s
        let k = m.lightIntensity
        let style = m.lightStyle
        let animate = wantPerm || (lit && m.lightTheme == .rainbow)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animate)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let g = wantPerm ? 0.5 + 0.5 * sin(t * 2.8) : 0.6
            let light: Color = (lvl != nil && !wantPerm && m.levelOwnColors) ? lvl!.tint : m.lightTheme.color(t)
            ZStack(alignment: .top) {
                // Light along the menu bar, brightest at the notch.
                GeometryReader { geo in
                    let full = geo.size.width
                    let bw = max(w + 40, full * span)
                    // Short fixed fade at the ends; none at full width, so it reaches the screen edges.
                    let fade = span >= 0.99 ? 0.0 : min(0.2, 50 / bw)
                    let beam = LinearGradient(stops: [
                        .init(color: light.opacity(fade == 0 ? 1 : 0), location: 0),
                        .init(color: light, location: max(0.0001, fade)),
                        .init(color: light, location: min(0.9999, 1 - fade)),
                        .init(color: light.opacity(fade == 0 ? 1 : 0), location: 1),
                    ], startPoint: .leading, endPoint: .trailing)
                    ZStack(alignment: .top) {
                        // Soft wash hanging from the top edge, fading down the menu bar.
                        beam.frame(width: bw, height: m.notchH)
                            .mask(LinearGradient(colors: [.white, .white.opacity(0)],
                                                 startPoint: .top, endPoint: .bottom))
                            .blur(radius: 8)
                            .opacity(0.6)
                        // Bright line on the very top edge of the screen, with its own glow.
                        beam.frame(width: bw, height: 6).blur(radius: 4)
                        beam.frame(width: bw, height: 2)
                    }
                    .frame(width: full, alignment: .center)
                    .mask(HStack(spacing: 0) {
                        Color.white
                        LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                        Color.clear.frame(width: max(0, w - 28))
                        LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                        Color.white
                    })
                }
                .frame(height: m.notchH + 6)
                .opacity(lit && style == .bar ? (0.6 + 0.4 * g) * k : 0)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: span)
                .animation(.easeInOut(duration: 0.3), value: lit)

                ZStack(alignment: .top) {
                    if shown == .expanded && m.theme.tokens.glass {
                        // Liquid Glass: frosted, darkened glass slab (blurs what is behind) with a bright rim.
                        Color.clear.glassEffect(.regular.tint(.black.opacity(0.38)), in: shape)
                            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.35), .white.opacity(0.12)],
                                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    } else {
                        shape.fill(Color.black)
                    }
                    if shown == .expanded { HomeBackdrop(m: m) }
                    content(shown)
                        .padding(.horizontal, closingOpen ? m.shoulder(.expanded) : s)
                        // While closing, the open content keeps its full size: the island shrinks over it.
                        .frame(width: closingOpen ? m.size(.expanded).width + 2 * m.shoulder(.expanded) : nil,
                               height: closingOpen ? m.size(.expanded).height : nil, alignment: .top)
                        .id(shown)
                        .transition(soft ? .opacity.animation(.easeInOut(duration: 0.45)) : .asymmetric(
                            insertion: shown == .compact || shown == .closed
                                ? .opacity.animation(.easeOut(duration: 0.18))
                                : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                                    .animation(.easeOut(duration: 0.3).delay(0.1)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))))
                    // The buddies are not part of that crossfade (they would blink out and back), nor of the
                    // content's identity (one world, not one per crossfading copy): the open island's walkers
                    // appear at once over the closed row's buddies (same spots), and stay a moment once it is
                    // closed, until the closed row has faded in under them. Always the open island's geometry,
                    // centred on the notch like the island: resized, the world would be rebuilt.
                    if shown == .expanded || m.walkersTail {
                        TopWalkers(m: m)
                            .padding(.horizontal, m.shoulder(.expanded))
                            .frame(width: m.size(.expanded).width + 2 * m.shoulder(.expanded))
                            .transition(.identity)
                    }
                }
                .frame(width: w, height: size.height, alignment: .top)
                .clipShape(shape)
                .contentShape(shape)
                .onTapGesture {
                    if mode == .prompter { m.prompterToggle(); return }
                    if m.openMode == .click, mode != .expanded, mode != .permission { m.hovering = true }
                }
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    loadFileURLs(providers) { m.addToShelf($0) }
                    return true
                }
                .contextMenu {
                    // Native sections and checkmarks (no hand-made "✓" / padded titles).
                    Section("Ouverture du notch") {
                        Picker("Ouverture", selection: $m.openMode) {
                            ForEach(OpenMode.allCases, id: \.self) { o in Text(o.short).tag(o) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                    Section("Réunions") {
                        Toggle("Mode réunion auto (caméra ou micro allumé)", isOn: $m.meetingAuto)
                    }
                    Section("Décor et personnages") {
                        if m.hovering {
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                    m.tab = .home; m.detail = nil; m.showSetup = false; m.showInventory = true
                                }
                            } label: { Label("Ouvrir l'inventaire…", systemImage: "shippingbox") }
                            Toggle("Déplacer les éléments à la souris", isOn: $m.arrangingScenery)
                            Button(role: .destructive) { m.resetScenery() } label: {
                                Label("Remettre le décor d'origine", systemImage: "arrow.counterclockwise")
                            }
                        } else {
                            Text("Ouvre le notch pour gérer le décor")
                        }
                    }
                    Divider()
                    Button { m.openSettings?() } label: { Label("Réglages…", systemImage: "gearshape") }
                }
                // Glow on the lower outline only: the top edge (menu bar) stays dark.
                .overlay(ZStack {
                    shape.stroke(light, lineWidth: 12).blur(radius: 9).opacity(lit ? min(1, (0.7 + 0.3 * g) * k) : 0)
                    shape.stroke(light, lineWidth: 5).blur(radius: 3).opacity(lit ? min(1, (0.6 + 0.3 * g) * k) : 0)
                    shape.stroke(light, lineWidth: 2.2).opacity(lit ? min(1, (0.85 + 0.15 * g) * k) : 0)
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.22),
                                             .init(color: .white, location: 0.6), .init(color: .white, location: 1)],
                                     startPoint: .top, endPoint: .bottom).padding(-16)))
                // Halo style: a wide soft glow under the island.
                .background(shape.fill(light).blur(radius: 26).scaleEffect(1.06, anchor: .top)
                    .opacity(lit && style == .halo ? (0.35 + 0.35 * g) * k : 0))
                .animation(m.afterArrival ? .spring(response: 0.75, dampingFraction: 0.9)
                           : m.closing ? .spring(response: 0.5, dampingFraction: 0.9)      // the opening, in reverse
                           // Opening: gentle, no overshoot.
                           : mode == .expanded ? .spring(response: 0.5, dampingFraction: 0.9) : island, value: mode)
                .shadow(color: Color.black.opacity(mode == .closed || lit ? 0 : 0.4), radius: 14, y: 3)
                .padding(.top, m.topInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.notchTheme, m.theme.tokens)
    }

    @ViewBuilder private func content(_ mode: IslandMode) -> some View {
        switch mode {
        case .closed:     Color.clear
        case .compact:    CompactView(m: m)
        case .echo:       EchoView(m: m)
        case .level:      LevelView(m: m)
        case .recap:      RecapView(m: m)
        case .arrival:    ArrivalView(m: m)
        case .notice:     NoticeView(m: m)
        case .noticeFull: NoticeFullView(m: m).padding(.top, m.notchH + 8)
        case .dictation:  DictationView(m: m)
        case .prompter:   PrompterView(m: m).padding(.top, m.notchH + 6)
        case .drop:       DropZoneView(m: m).padding(.top, m.notchH + 8)
        case .expanded:   ExpandedView(m: m).padding(.top, m.notchH + 8)   // its buddies: TopWalkers, above
        case .permission: PermissionView(m: m).padding(.top, m.notchH + 8)
        }
    }
}
