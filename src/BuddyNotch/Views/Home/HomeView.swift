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

struct HomeView: View {
    @ObservedObject var m: IslandModel

    var body: some View {
        if m.jiggle { currentPage } else { pager }
    }

    /// All pages side by side, shifted by layout (padding), not by `offset`: offset content inside a clip
    /// made SwiftUI cull card backgrounds and rings on screen.
    private var pager: some View {
        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 0) {
                ForEach(Array(m.pages.enumerated()), id: \.element.id) { i, p in
                    Group {
                        if abs(i - m.pageIndex) <= 1 {
                            pageRow(i, p.widgets.compactMap { HomeWidget(id: $0) }, width: w)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: w, height: 112)
                    .allowsHitTesting(i == m.pageIndex)
                }
            }
            .frame(width: w * CGFloat(m.pages.count), height: 112, alignment: .leading)
            .padding(.leading, -CGFloat(m.pageIndex) * w + m.pageDrag)
            .frame(width: w, height: 112, alignment: .leading)
        }
        .frame(height: 112)
        .clipped()
    }

    /// One page: a native horizontal scroll (inertia, correct clipping); its edges hand over to page swipes.
    private func pageRow(_ index: Int, _ cards: [HomeWidget], width: CGFloat) -> some View {
        MaybeScroll {
            HStack(spacing: 10) {
                ForEach(cards) { card in
                    cardView(card)
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture { guard !m.dragScrolled else { return }; withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.detail = card.card } }
                        .onLongPressGesture(minimumDuration: 0.45) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { m.jiggle = true }
                        }
                }
                if cards.isEmpty {
                    Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.editorPage = .widgets; m.editingHome = true } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundColor(secondary)
                            Text("Page vide : ajoute des widgets").font(.system(size: 11)).foregroundColor(secondary)
                        }
                        .frame(width: width - 28, height: 112)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        // Soft fade on a side where more widgets continue. The mask sits on the fixed scroll view frame,
        // not on the moving content (that is what culled card backgrounds before).
        .mask {
            let cur = index == m.pageIndex
            let fadeL = cur && !m.rowAtStart, fadeR = cur ? !m.rowAtEnd : m.rowOverflow(index, visible: width - 28) > 1
            HStack(spacing: 0) {
                LinearGradient(colors: [fadeL ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                Color.black
                LinearGradient(colors: [.black, fadeR ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            }
        }
        // The page before the current one shows its end, so the pages read as one strip.
        .defaultScrollAnchor(index < m.pageIndex ? .trailing : .leading)
        // The current page's row can also be driven by a mouse drag (NotchController).
        .scrollPosition(index == m.pageIndex ? $m.rowScroll : .constant(ScrollPosition(edge: index < m.pageIndex ? .trailing : .leading)))
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            let maxX = g.contentSize.width - g.containerSize.width
            return [g.contentOffset.x <= 1 ? 1 : 0, g.contentOffset.x >= maxX - 1 ? 1 : 0, g.contentOffset.x]
        } action: { _, v in
            if index == m.pageIndex { m.rowAtStart = v[0] == 1; m.rowAtEnd = v[1] == 1; m.rowX = v[2] }
        }
    }

    private var currentPage: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(m.homeCards.enumerated()), id: \.element) { i, card in
                    if m.jiggle {
                        JiggleTile(m: m, w: card, phase: Double(i)) { cardView(card) }
                    } else {
                        cardView(card)
                        // Click on the card background (buttons keep their own action) → detail page.
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture { guard !m.dragScrolled else { return }; withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.detail = card.card } }
                        .onLongPressGesture(minimumDuration: 0.45) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { m.jiggle = true }
                        }
                    }
                }
                if m.homeCards.isEmpty && !m.jiggle {
                    Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.editorPage = .widgets; m.editingHome = true } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundColor(secondary)
                            Text("Page vide : ajoute des widgets").font(.system(size: 11)).foregroundColor(secondary)
                        }
                        .frame(width: 520, height: 112)
                    }
                    .buttonStyle(.plain)
                }
                if m.jiggle {
                    // Empty slot at the end: drop here, or click to add.
                    Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.editorPage = .widgets; m.editingHome = true } } label: {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundColor(Color.white.opacity(0.25))
                            .overlay(Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundColor(secondary))
                            .frame(width: 90, height: 112)
                    }
                    .buttonStyle(.plain)
                    .onDrop(of: [.text], delegate: CardDrop(m: m, target: nil, toHome: true))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, m.jiggle ? 9 : 0)   // room for the badges above the widgets
        }
        // Same position as the row it replaces (entering / leaving edit mode keeps where you were).
        .scrollPosition($m.rowScroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in m.rowX = x }
        .frame(height: m.jiggle ? 124 : 112)
    }

    func cardView(_ w: HomeWidget) -> some View { WidgetView(m: m, widget: w) }
}

/// Offscreen renders (docs screenshots) can't draw ScrollView content: lay the row out plainly there.
struct DocRenderKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var docRender: Bool { get { self[DocRenderKey.self] } set { self[DocRenderKey.self] = newValue } }
}
struct MaybeScroll<Content: View>: View {
    @Environment(\.docRender) var doc
    let axis: Axis.Set
    let content: Content
    init(_ axis: Axis.Set = .horizontal, @ViewBuilder _ content: () -> Content) { self.axis = axis; self.content = content() }
    var body: some View {
        if doc {
            content.fixedSize(horizontal: axis == .horizontal, vertical: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        } else {
            ScrollView(axis, showsIndicators: false) { content }
        }
    }
}
