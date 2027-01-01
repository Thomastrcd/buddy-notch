import AppKit
import SwiftUI

/// Colour and symbol of a CI state (rollup or single check).
private func ciColor(_ s: String?) -> Color {
    switch s {
    case "SUCCESS": return .green
    case "FAILURE", "ERROR": return .red
    case "PENDING", "EXPECTED": return .orange
    default: return Color.white.opacity(0.3)
    }
}
private func ciSymbol(_ s: String?) -> String {
    switch s {
    case "SUCCESS": return "checkmark.circle.fill"
    case "FAILURE", "ERROR": return "xmark.circle.fill"
    case "PENDING", "EXPECTED": return "clock.fill"
    case "SKIPPED": return "minus.circle"
    default: return "circle.dashed"
    }
}

private struct CIHint: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Spacer(minLength: 0)
            Text(text).font(.system(size: 10, weight: .medium)).foregroundColor(.orange).lineLimit(3)
            Spacer(minLength: 0)
        }
    }
}

/// One line: status icon, repo#n, title; review requests marked with an eye.
private struct CIPRLine: View {
    let p: CIPR
    let review: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: review ? "eye.fill" : ciSymbol(p.ci)).font(.system(size: 9, weight: .bold))
                .foregroundColor(review ? .cyan : ciColor(p.ci)).frame(width: 11)
            Text(p.ref).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white).lineLimit(1)
                .layoutPriority(1)
            Text(p.title).font(.system(size: 10)).foregroundColor(secondary).lineLimit(1)
            Spacer(minLength: 0)
            if p.mergeable == "CONFLICTING" {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)).foregroundColor(.orange)
            }
        }
    }
}

struct CIWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    private var s: CIState { m.ci }
    private var hint: String? { s.mine.isEmpty && s.reviews.isEmpty && !s.error.isEmpty ? s.error : nil }

    var body: some View {
        Card(width: HomeWidget(.ci, style).width) {
            switch style {
            case .small: small
            case .wide: wide
            default: standard
            }
        }
    }

    private var small: some View {
        let (color, n, label): (Color, Int, String) =
            s.failing > 0 ? (.red, s.failing, "CI échouée" + (s.failing > 1 ? "s" : "")) :
            s.running > 0 ? (.orange, s.running, "en cours") :
            !s.reviews.isEmpty ? (.cyan, s.reviews.count, "à relire") :
            (s.mine.isEmpty ? Color.white.opacity(0.3) : .green, s.mine.count, "PR ouvertes")
        return VStack(alignment: .leading, spacing: 2) {
            Circle().fill(color).frame(width: 10, height: 10)
            Spacer(minLength: 0)
            if let hint { Text(hint).font(.system(size: 9)).foregroundColor(.orange).lineLimit(3) }
            else {
                Text("\(n)").font(.system(size: 36, weight: .bold).monospacedDigit()).foregroundColor(.white)
                Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(secondary).lineLimit(1)
            }
        }
    }

    private var standard: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(symbol: "checkmark.seal", title: "CI & PR")
            if let hint { CIHint(text: hint) }
            else if !s.loaded { CIHint(text: "Chargement…") }
            else {
                HStack(spacing: 0) {
                    count(s.running, "en cours", .orange)
                    count(s.failing, "échouées", .red)
                    count(s.reviews.count, "à relire", .cyan)
                }
                Spacer(minLength: 0)
                if let p = s.urgent.first { CIPRLine(p: p, review: s.isReview(p)) }
                else { Text("Aucune PR ouverte").font(.system(size: 10)).foregroundColor(tertiary) }
            }
        }
    }

    private func count(_ n: Int, _ t: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(size: 20, weight: .bold).monospacedDigit()).foregroundColor(n > 0 ? c : tertiary)
            Text(t).font(.system(size: 9)).foregroundColor(secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var wide: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                WidgetHeader(symbol: "checkmark.seal", title: "CI & PR")
                Spacer()
                if s.failing > 0 { pill("\(s.failing) échouée" + (s.failing > 1 ? "s" : ""), .red) }
                if !s.reviews.isEmpty { pill("\(s.reviews.count) à relire", .cyan) }
            }
            if let hint { CIHint(text: hint) }
            else if !s.loaded { CIHint(text: "Chargement…") }
            else if s.urgent.isEmpty {
                Spacer(minLength: 0)
                Text("Aucune PR ouverte").font(.system(size: 12, weight: .semibold)).foregroundColor(secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(s.urgent.prefix(4)) { CIPRLine(p: $0, review: s.isReview($0)) }
                Spacer(minLength: 0)
            }
        }
    }

    private func pill(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 9, weight: .bold)).foregroundColor(.black)
            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(c))
    }
}

struct CIDetail: View {
    @ObservedObject var m: IslandModel
    private var s: CIState { m.ci }
    private var others: [CIPR] { s.reviews.filter { r in !s.mine.contains { $0.id == r.id } } }

    var body: some View {
        detailPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    WidgetHeader(symbol: "checkmark.seal", title: "CI & PR")
                    Spacer()
                    if !s.error.isEmpty && s.loaded { Text(s.error).font(.system(size: 9)).foregroundColor(.orange).lineLimit(1) }
                    Button { m.ciRefresh?() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundColor(secondary)
                    }
                    .buttonStyle(.plain).help("Actualiser")
                }
                if s.mine.isEmpty && others.isEmpty {
                    Spacer()
                    Text(!s.error.isEmpty ? s.error : s.loaded ? "Aucune PR ouverte" : "Chargement…")
                        .font(.system(size: 12)).foregroundColor(s.error.isEmpty ? secondary : .orange).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !others.isEmpty {
                                section("À RELIRE POUR TOI")
                                ForEach(others) { row($0, review: true) }
                            }
                            if !s.mine.isEmpty {
                                section("TES PR")
                                ForEach(s.mine) { row($0, review: false) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func section(_ t: String) -> some View {
        Text(t).font(.system(size: 9, weight: .bold)).kerning(0.6).foregroundColor(tertiary).padding(.top, 2)
    }

    private func reviewText(_ p: CIPR) -> (String, Color)? {
        switch p.review {
        case "APPROVED": return ("approuvée", .green)
        case "CHANGES_REQUESTED": return ("changements demandés", .orange)
        case "REVIEW_REQUIRED": return ("relecture requise", secondary)
        default: return nil
        }
    }

    private func row(_ p: CIPR, review: Bool) -> some View {
        Button { openURL(p.url) } label: {
            VStack(alignment: .leading, spacing: 4) {
                CIPRLine(p: p, review: review)
                HStack(spacing: 8) {
                    Text(p.repo).lineLimit(1)
                    if p.draft { Text("brouillon") }
                    if let (t, c) = reviewText(p) { Text(t).foregroundColor(c) }
                    if p.mergeable == "CONFLICTING" { Text("conflits").foregroundColor(.orange) }
                    Spacer(minLength: 0)
                    if !p.checks.isEmpty {
                        Text("\(p.checks.filter { $0.state == "SUCCESS" }.count)/\(p.checks.count) ok").monospacedDigit()
                    }
                }
                .font(.system(size: 9)).foregroundColor(tertiary)
                if !p.checks.isEmpty {
                    // Two columns keep a dozen checks readable without a long scroll.
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                              alignment: .leading, spacing: 2) {
                        ForEach(p.checks, id: \.self) { c in
                            HStack(spacing: 4) {
                                Image(systemName: ciSymbol(c.state)).font(.system(size: 8)).foregroundColor(ciColor(c.state))
                                Text(c.name).font(.system(size: 9)).foregroundColor(c.state == "FAILURE" ? .white : secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ouvrir la PR sur GitHub")
    }
}

// MARK: - Registration

extension HomeCard { static let ci = HomeCard(rawValue: "ci") }

extension WidgetSpec {
    static let ci = WidgetSpec(.ci, "CI & PR", looks: [(.standard, 170), (.small, 112), (.wide, 300)],
        view: { AnyView(CIWidget(m: $0, style: $1)) }, detail: { AnyView(CIDetail(m: $0)) })
}
