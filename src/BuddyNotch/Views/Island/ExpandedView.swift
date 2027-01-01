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

struct ExpandedView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                HStack(spacing: 2) {
                    tabButton(.home, m.pages.indices.contains(m.pageIndex) ? m.pages[m.pageIndex].symbol : "house.fill",
                              m.pages.indices.contains(m.pageIndex) ? m.pages[m.pageIndex].name : "Accueil")
                    tabButton(.clipboard, "doc.on.clipboard.fill",
                              m.clips.isEmpty ? "Copies" : "Copies · \(m.clips.count)")
                    tabButton(.shelf, "tray.full.fill", m.shelf.isEmpty ? "Étagère" : "Étagère · \(m.shelf.count)")
                    tabButton(.tools, "square.grid.2x2.fill", "Outils")
                }
                .padding(2)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .opacity((m.editingHome || m.jiggle) && m.tab == .home ? 0 : 1)
                .allowsHitTesting(!((m.editingHome || m.jiggle) && m.tab == .home))
                if m.tab == .home && m.jiggle && !m.editingHome {
                    HStack {
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.editorPage = .widgets; m.editingHome = true } } label: {
                            Label("Personnaliser", systemImage: "plus").font(.system(size: 11, weight: .bold)).foregroundColor(.black)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(.plain).help("Widgets, pages et thèmes")
                        Spacer()
                        PageDots(m: m)
                        Spacer()
                        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.jiggle = false; m.renamingPage = nil } } label: {
                            Text("OK").font(.system(size: 12, weight: .bold)).foregroundColor(.black)
                                .padding(.horizontal, 14).padding(.vertical, 4)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                } else if m.tab == .home && m.editingHome {
                    EditorHeader(m: m)
                } else if m.tab == .home, let d = m.detail {
                    HStack {
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.detail = nil } } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                                Text(d.title).font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                } else if m.tab == .home && m.showInventory {
                    InventoryHeader(m: m)
                } else if m.tab == .home && m.showSetup {
                    HStack {
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.showSetup = false } } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                                Text("Configuration").font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                } else if m.tab == .home {
                    HStack {
                        TimelineView(.periodic(from: .now, by: 2)) { _ in
                            let n = SetupItem.missing(m)
                            if n > 0 {
                                Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.showSetup = true } } label: {
                                    Label(n == 1 ? "1 réglage" : "\(n) réglages", systemImage: "wrench.and.screwdriver.fill")
                                        .font(.system(size: 10, weight: .semibold)).foregroundColor(.orange)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                                }
                                .buttonStyle(.plain).help("Configuration rapide")
                            }
                        }
                        Spacer()
                        if m.pages.count > 1 { PageDots(m: m) }
                        // The scenery's way in, visible (not only in the right-click menu).
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.showInventory = true }
                        } label: {
                            Label("Décor", systemImage: "shippingbox.fill").font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain).help("Décor et personnages : inventaire, niveaux, déplacer les éléments")
                    }
                    .padding(.horizontal, 18)
                }
                if m.tab == .clipboard && !m.clips.isEmpty {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold))
                                .foregroundColor(tertiary)
                            TextField("Rechercher", text: $m.clipQuery)
                                .textFieldStyle(.plain).font(.system(size: 11)).foregroundColor(.white)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .frame(width: 130)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                        Spacer()
                        Button { m.clipClear?() } label: {
                            Text("Effacer").font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                }
            }
            .frame(height: 24)

            switch m.tab {
            case .home:
                if m.showInventory { SceneryInventory(m: m).frame(height: 236) }
                else if m.showSetup {
                    ScrollView(showsIndicators: false) { SetupList(m: m, compact: true).padding(.horizontal, 22).padding(.vertical, 4) }
                        .frame(height: 230)
                } else if let d = m.detail { DetailView(m: m, card: d).transition(.opacity.combined(with: .scale(scale: 0.97))) }
                else if m.editingHome { HomeEditor(m: m) } else { HomeView(m: m) }
            case .clipboard: ClipboardView(m: m)
            case .shelf: ShelfView(m: m)
            case .tools: ToolsView(m: m)
            }
        }
    }

    private func tabButton(_ tab: IslandTab, _ symbol: String, _ title: String) -> some View {
        let on = m.tab == tab
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.tab = tab; m.detail = nil }
        } label: {
            // Only the selected tab shows its title (4 tabs + search field fit).
            Group {
                if on { Label(title, systemImage: symbol) } else { Image(systemName: symbol) }
            }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(on ? .white : secondary)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(on ? m.theme.tokens.accent.opacity(m.theme == .night ? 0.16 : 0.28) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
