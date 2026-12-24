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

/// Page list: select, rename (selected row is a text field), icon, reorder, delete, new page.
struct PagesSidebar: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("PAGES").padding(.horizontal, 14)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    ForEach(Array(m.pages.enumerated()), id: \.element.id) { i, p in
                        row(i)
                        if m.iconPickerFor == p.id { iconGrid(i) }
                        if m.pageActionsFor == p.id { actions(i) }
                    }
                }
                .padding(.horizontal, 8)
            }
            if m.newPageOpen {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(HomePage.templates, id: \.name) { t in
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                m.addPage(t)
                                if t.name == "Page" { m.pages[m.pageIndex].name = "Nouvelle page" }
                                m.newPageOpen = false
                            }
                        } label: {
                            Label(t.name == "Page" ? "Page vide" : "Modèle \(t.name)", systemImage: t.symbol)
                                .font(.system(size: 11, weight: .medium)).foregroundColor(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
            Button { withAnimation(.easeOut(duration: 0.15)) { m.newPageOpen.toggle() } } label: {
                Label(m.newPageOpen ? "Annuler" : "Nouvelle page", systemImage: m.newPageOpen ? "xmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.bottom, 4)
        }
    }

    let pageDragType = UTType(exportedAs: "local.buddy-notch.page")

/// Page list drop target: a dragged page moves live into place; a dragged widget moves to that page.
struct PageRowDrop: DropDelegate {
    let m: IslandModel
    let targetID: String
    func dropEntered(info: DropInfo) {
        guard let d = m.dragPage, d != targetID,
              let from = m.pages.firstIndex(where: { $0.id == d }),
              let to = m.pages.firstIndex(where: { $0.id == targetID }) else { return }
        let current = m.pages[m.pageIndex].id
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            m.pages.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            if let ci = m.pages.firstIndex(where: { $0.id == current }), ci != m.pageIndex { m.pageIndex = ci }
        }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        if m.dragPage != nil { m.dragPage = nil; return true }
        // A widget dropped on another page → moves it there.
        guard let w = m.dragCard, let i = m.pages.firstIndex(where: { $0.id == targetID }), i != m.pageIndex else { return false }
        m.homeCards.removeAll { $0 == w }
        if !m.pages[i].widgets.contains(w.id) { m.pages[i].widgets.append(w.id) }
        m.dragCard = nil
        return true
    }
}

/// Move up / down / delete, inline under the row.
    private func actions(_ i: Int) -> some View {
        let id = m.pages[i].id
        func act(_ title: String, _ sym: String, _ enabled: Bool, _ color: Color = .white, _ f: @escaping () -> Void) -> some View {
            Button(action: f) {
                Image(systemName: sym).font(.system(size: 11, weight: .semibold))
                    .foregroundColor(enabled ? color : tertiary)
                    .frame(maxWidth: .infinity).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain).disabled(!enabled)
            .help(sym == "pencil" ? "Renommer" : sym == "trash" ? "Supprimer" : sym == "arrow.up" ? "Monter" : "Descendre")
        }
        return HStack(spacing: 4) {
            act("", "pencil", true) { m.renamingPage = id; m.pageActionsFor = nil }
            act("", "arrow.up", i > 0) { m.pages.swapAt(i, i - 1); m.pageIndex = i - 1 }
            act("", "arrow.down", i < m.pages.count - 1) { m.pages.swapAt(i, i + 1); m.pageIndex = i + 1 }
            act("", "trash", m.pages.count > 1, .red) { withAnimation { m.deletePage(id); m.pageActionsFor = nil } }
        }
        .padding(.horizontal, 4)
    }

    /// Inline icon choice (a menu doesn't open reliably from the non-activating notch panel).
    private func iconGrid(_ i: Int) -> some View {
        let accent = m.theme.tokens.accent
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 4), count: 6), spacing: 4) {
            ForEach(HomePage.symbols, id: \.self) { sym in
                let on = m.pages[i].symbol == sym
                Button {
                    m.pages[i].symbol = sym
                    withAnimation(.easeOut(duration: 0.15)) { m.iconPickerFor = nil }
                } label: {
                    Image(systemName: sym).font(.system(size: 11, weight: .semibold))
                        .foregroundColor(on ? .black : .white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(on ? accent : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
    }

    private func row(_ i: Int) -> some View {
        let p = m.pages[i]
        let on = i == m.pageIndex
        let accent = m.theme.tokens.accent
        return HStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    m.pageIndex = i
                    m.iconPickerFor = m.iconPickerFor == p.id ? nil : p.id
                }
            } label: {
                Image(systemName: p.symbol).font(.system(size: 11, weight: .semibold)).foregroundColor(on ? accent : secondary)
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(m.iconPickerFor == p.id ? 0.15 : 0)))
            }
            .buttonStyle(.plain)
            .help("Changer l'icône")
            if m.renamingPage == p.id {
                // Rename (from "…"): Enter or clicking elsewhere ends it.
                TextField("Nom de la page", text: $m.pages[i].name)
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    .onSubmit { m.renamingPage = nil }
            } else {
                Text(p.name).font(.system(size: 12, weight: on ? .semibold : .medium)).foregroundColor(on ? .white : secondary).lineLimit(1)
                    .help("Glisse pour déplacer")
                Spacer(minLength: 0)
            }
            Text("\(p.widgets.count)").font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundColor(tertiary)
            Image(systemName: "line.3.horizontal").font(.system(size: 9, weight: .semibold)).foregroundColor(tertiary)
                .help("Glisse pour changer l'ordre")
            if on {
                Button { withAnimation(.easeOut(duration: 0.15)) { m.pageActionsFor = m.pageActionsFor == p.id ? nil : p.id } } label: {
                    Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundColor(secondary)
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(m.pageActionsFor == p.id ? 0.15 : 0)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.white.opacity(0.1) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { m.pageIndex = i; if m.renamingPage != p.id { m.renamingPage = nil } } }
        .opacity(m.dragPage == p.id ? 0.4 : 1)
        // Drag the row to reorder pages.
        .onDrag {
            m.dragPage = p.id
            m.renamingPage = nil
            // Private type: a text field can't receive it (it pasted "page:…" into the name before).
            let item = NSItemProvider()
            item.registerDataRepresentation(forTypeIdentifier: pageDragType.identifier, visibility: .ownProcess) { done in
                done(Data(p.id.utf8), nil); return nil
            }
            return item
        } preview: {
            Label(p.name, systemImage: p.symbol).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.22)))
        }
        .onDrop(of: [pageDragType, .text], delegate: PageRowDrop(m: m, targetID: p.id))
    }
}
