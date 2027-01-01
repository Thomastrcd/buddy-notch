import SwiftUI
import AppKit

/// Header of the scenery inventory: back, arrange, reset.
struct InventoryHeader: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.showInventory = false; m.arrangingScenery = false }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("Inventaire du décor").font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            Spacer()
            Button { m.arrangingScenery.toggle() } label: {
                Label(m.arrangingScenery ? "Terminer" : "Arranger", systemImage: m.arrangingScenery ? "checkmark" : "hand.draw.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(m.arrangingScenery ? .black : .white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(m.arrangingScenery ? Color.white : Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain).help("Glisse les éléments posés le long de l'encoche")
            Button { m.resetScenery() } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 10, weight: .semibold)).foregroundColor(secondary)
                    .padding(5).background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain).help("Remettre le décor d'origine")
        }
        .padding(.horizontal, 18)
    }
}

/// Every piece of furniture: put it out or away, and "▶" an action to see a buddy do it, up in the band.
struct SceneryInventory: View {
    @ObservedObject var m: IslandModel
    private let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let _ = m.sceneryVersion
        let placed = Set(LumiHost.placed)
        ScrollView(showsIndicators: false) {
            LevelsSection(m: m)
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(LumiHost.catalog, id: \.id) { f in
                    if BuddyXP.unlocked(f) { card(f, out: placed.contains(f.id)) } else { locked(f) }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 4)
            Text("Les éléments posés apparaissent en haut, de part et d'autre de l'encoche. « Arranger » pour les déplacer.")
                .font(.system(size: 10)).foregroundColor(tertiary).padding(.horizontal, 18).padding(.bottom, 6)
        }
    }

    /// Not unlocked yet: greyed, no placing, no preview; what it takes.
    private func locked(_ f: Furniture) -> some View {
        let left = max(0, f.unlockXP - BuddyXP.total)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FurnitureSprite(id: f.id)
                    .frame(width: 58, height: 34)
                    .saturation(0).opacity(0.3)
                    .overlay(Image(systemName: "lock.fill").font(.system(size: 13, weight: .bold)).foregroundColor(.white.opacity(0.75)))
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.name).font(.system(size: 12, weight: .semibold)).foregroundColor(secondary)
                    Text("Niveau \(XPCurve.level(f.unlockXP)) requis").font(.system(size: 10)).foregroundColor(tertiary)
                }
                Spacer(minLength: 4)
            }
            HStack(spacing: 4) {
                Image(systemName: "sparkles").font(.system(size: 9))
                Text("encore \(left) XP").font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
                Spacer(minLength: 0)
            }
            .foregroundColor(tertiary)
            .padding(.vertical, 3)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.025)))
        .help("Les tours terminés de tous les agents font monter l'XP du décor")
    }

    private func card(_ f: Furniture, out: Bool) -> some View {
        let accent = m.theme.tokens.accent
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FurnitureSprite(id: f.id)
                    .frame(width: 58, height: 34)
                    .opacity(out ? 1 : 0.6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(out ? accent.opacity(0.22) : Color.white.opacity(0.05)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.name).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    Text(f.blurb).font(.system(size: 10)).foregroundColor(secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button { withAnimation(.easeOut(duration: 0.2)) { m.setFurniture(f.id, out: !out) } } label: {
                    Text(out ? "Ranger" : "Poser").font(.system(size: 10, weight: .bold))
                        .foregroundColor(out ? .white : .black)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Capsule().fill(out ? Color.white.opacity(0.12) : Color.white))
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 5) {
                ForEach(f.actions, id: \.id) { a in
                    Button { m.previewFurniture(a.id) } label: {
                        Label(a.name, systemImage: a.duo != nil ? "person.2.fill" : "play.fill")
                            .font(.system(size: 9.5, weight: .semibold)).foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(out ? "Voir un personnage le faire" : "Pose l'élément et montre l'action")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(out ? 0.07 : 0.035)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(out ? accent.opacity(0.45) : .clear, lineWidth: 1))
    }
}

/// The piece itself, drawn (and animated) exactly as in the band, scaled up to fit.
struct FurnitureSprite: NSViewRepresentable {
    let id: String
    func makeNSView(context: Context) -> SpriteView { SpriteView(id: id) }
    func updateNSView(_ v: SpriteView, context: Context) {}

    final class SpriteView: NSView {
        /// Draws with the band's helpers (never shown itself).
        static let drawer = LumiHost(frame: .zero)
        static let canvas = CGSize(width: 44, height: 24), ground: CGFloat = 22
        let id: String
        private var drawn = CGSize.zero
        init(id: String) { self.id = id; super.init(frame: .zero); wantsLayer = true }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            guard bounds.size != drawn, bounds.width > 0, let root = layer, let f = LumiHost.furniture(id) else { return }
            drawn = bounds.size
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            let cv = Self.canvas
            let c = CALayer()
            c.anchorPoint = .zero
            c.bounds = CGRect(origin: .zero, size: cv)
            var p = Prop(x: cv.width / 2)
            f.draw(Self.drawer, c, &p, cv.width / 2, Self.ground)
            let k = min(bounds.width / cv.width, bounds.height / cv.height)
            c.transform = CATransform3DMakeScale(k, k, 1)
            c.position = CGPoint(x: (bounds.width - cv.width * k) / 2, y: (bounds.height - cv.height * k) / 2)
            root.addSublayer(c)
        }
    }
}
