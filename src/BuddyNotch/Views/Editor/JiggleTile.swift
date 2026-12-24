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

/// A home widget in edit mode: wiggles, "−" to remove, ◐ to change look, drag to reorder.
struct JiggleTile<C: View>: View {
    @ObservedObject var m: IslandModel
    let w: HomeWidget
    let phase: Double
    let content: C
    init(m: IslandModel, w: HomeWidget, phase: Double, @ViewBuilder content: () -> C) {
        self.m = m; self.w = w; self.phase = phase; self.content = content()
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            content
                .allowsHitTesting(false)
                .rotationEffect(.degrees(m.dragCard == w ? 0 : 1.3 * sin(t * 15 + phase * 1.7)))
                .opacity(m.dragCard == w ? 0.4 : 1)
                .overlay(alignment: .topLeading) {
                    badge("minus", .gray) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { m.homeCards.removeAll { $0 == w } }
                        if m.homeCards.isEmpty { m.jiggle = false }
                    }
                    .offset(x: -6, y: -6)
                    .help("Retirer")
                }
                .overlay(alignment: .topTrailing) {
                    if w.card.styles.count > 1 {
                        badge("circle.lefthalf.filled", .gray) { cycle() }
                            .offset(x: 6, y: -6)
                            .help("Changer de forme")
                    }
                }
        }
        .contentShape(Rectangle())
        .onDrag {
            m.dragCard = w
            return NSItemProvider(object: w.id as NSString)
        }
        .onDrop(of: [.text], delegate: CardDrop(m: m, target: w, toHome: true))
    }

    private func badge(_ symbol: String, _ c: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .black)).foregroundColor(.black)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color(white: 0.85)))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func cycle() {
        var n = w.next
        while n != w && m.homeCards.contains(n) { n = n.next }
        guard n != w, let i = m.homeCards.firstIndex(of: w) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { m.homeCards[i] = n }
    }
}
