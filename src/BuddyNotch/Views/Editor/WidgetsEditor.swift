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

func sectionTitle(_ t: String) -> some View {
    Text(t).font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary)
}

/// Widgets page: the home row, then a gallery of every look to add.
struct WidgetsEditor: View {
    @ObservedObject var m: IslandModel
    static let scale: CGFloat = 0.56
    var body: some View {
        let accent = m.theme.tokens.accent
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("SUR CETTE PAGE").padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(m.homeCards) { w in
                        tile(w, onHome: true)
                            .onDrop(of: [.text], delegate: CardDrop(m: m, target: w, toHome: true))
                    }
                    if m.homeCards.isEmpty {
                        Text("Ajoute un widget ci-dessous").font(.system(size: 11)).foregroundColor(tertiary)
                            .frame(height: 112 * Self.scale)
                    }
                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 18)
            }
            .frame(height: 112 * Self.scale + 16)
            .onDrop(of: [.text], delegate: CardDrop(m: m, target: nil, toHome: true))

            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                sectionTitle("AJOUTER")
                ForEach(WidgetRegistry.cards) { c in
                    let on = m.editorType == c
                    Button { withAnimation(.easeOut(duration: 0.15)) { m.editorType = c } } label: {
                        Text(c.title).font(.system(size: 10, weight: .semibold))
                            .foregroundColor(on ? .black : secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(on ? accent : Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18).padding(.top, 4)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(m.editorType.styles, id: \.self) { st in tile(HomeWidget(m.editorType, st), onHome: false) }
                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 18)
            }
            .frame(height: 112 * Self.scale + 16)
            .onDrop(of: [.text], delegate: CardDrop(m: m, target: nil, toHome: false))
        }
    }

    /// Inert scaled widget, its name underneath; controls only on hover.
    private func tile(_ w: HomeWidget, onHome: Bool) -> some View {
        let k = Self.scale
        let added = !onHome && m.homeCards.contains(w)
        let hover = m.editHover == w
        return VStack(spacing: 3) {
            HomeView(m: m).cardView(w)
                .allowsHitTesting(false)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: w.width * k, height: 112 * k, alignment: .topLeading)
                .overlay {
                    if hover && !added {
                        RoundedRectangle(cornerRadius: 20 * k, style: .continuous).fill(Color.black.opacity(0.45))
                        HStack(spacing: 6) {
                            if onHome {
                                if w.card.styles.count > 1 { chip("circle.lefthalf.filled") { cycle(w) } }
                                chip("xmark") { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.homeCards.removeAll { $0 == w } } }
                            } else {
                                chip("plus") { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.homeCards.append(w) } }
                            }
                        }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 20 * k, style: .continuous)
                    .strokeBorder(hover ? m.theme.tokens.accent : .clear, lineWidth: 1.5))
                .opacity(added || m.dragCard == w ? 0.35 : 1)
            Text(added ? "Ajouté" : onHome ? w.card.styleTitle(w.style) : w.card.styleTitle(w.style))
                .font(.system(size: 9, weight: .medium)).foregroundColor(added ? tertiary : secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onHover { h in
            if h { m.editHover = w } else if m.editHover == w && !onHome { m.editHover = nil }
        }
        .onTapGesture {
            // Home tile: click selects it (shows its controls, also without hover). Gallery: click adds.
            if onHome { m.editHover = m.editHover == w ? nil : w; return }
            guard !added else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.homeCards.append(w) }
        }
        .onDrag {
            m.dragCard = w
            return NSItemProvider(object: w.id as NSString)
        } preview: {
            HomeView(m: m).cardView(w).allowsHitTesting(false)
                .environment(\.notchTheme, m.theme.tokens)
                .scaleEffect(0.75).frame(width: w.width * 0.75, height: 112 * 0.75)
        }
    }

    private func chip(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundColor(.black)
                .frame(width: 22, height: 22).background(Circle().fill(Color.white))
        }
        .buttonStyle(.plain)
    }

    private func cycle(_ w: HomeWidget) {
        var n = w.next
        while n != w && m.homeCards.contains(n) { n = n.next }
        guard n != w, let i = m.homeCards.firstIndex(of: w) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.homeCards[i] = n; m.editHover = n }
    }
}

/// Drop target for the home editor: live reorder while hovering, add or remove on drop.
struct CardDrop: DropDelegate {
    let m: IslandModel
    let target: HomeWidget?
    let toHome: Bool

    func dropEntered(info: DropInfo) {
        guard toHome, let d = m.dragCard, let t = target, d != t, let to = m.homeCards.firstIndex(of: t) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if let from = m.homeCards.firstIndex(of: d) {
                m.homeCards.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            } else {
                m.homeCards.insert(d, at: to)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        guard let d = m.dragCard else { return false }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if toHome { if !m.homeCards.contains(d) { m.homeCards.append(d) } }
            else { m.homeCards.removeAll { $0 == d } }
        }
        m.dragCard = nil
        return true
    }
}
