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

let kcalFmt: NumberFormatter = {
    let f = NumberFormatter(); f.locale = Locale(identifier: "fr_FR"); f.numberStyle = .decimal; f.maximumFractionDigits = 0
    return f
}()
func kcal(_ v: Double) -> String { kcalFmt.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v))" }

let yazioGreen = Color(red: 0.36, green: 0.84, blue: 0.47)
let macroColors: [Color] = [Color(red: 0.98, green: 0.45, blue: 0.4), Color(red: 1, green: 0.76, blue: 0.3), Color(red: 0.45, green: 0.7, blue: 1)]

struct Ring: View {
    let value: Double
    let color: Color
    var width: CGFloat = 7
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: width)
            Circle().trim(from: 0, to: min(1, max(0, value)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if value > 1 {   // over goal: second lap in a deeper tone
                Circle().trim(from: 0, to: min(1, value - 1))
                    .stroke(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

struct MacroBar: View {
    let title: String
    let value: Double
    let goal: Double
    let color: Color
    var showGrams = true
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(secondary)
                Spacer(minLength: 0)
                if showGrams {
                    Text("\(Int(value.rounded()))/\(Int(goal.rounded())) g").font(.system(size: 9).monospacedDigit()).foregroundColor(tertiary)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color).frame(width: g.size.width * min(1, goal > 0 ? value / goal : 0))
                }
            }
            .frame(height: 4)
        }
    }
}

/// Login form shared by the YAZIO widget page and the settings window.
struct YazioLoginForm: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connecte ton compte YAZIO").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            Text("API non officielle de l'app. Le mot de passe sert une fois à obtenir un jeton, gardé sur ton Mac (fichier privé) ; il n'est jamais enregistré.")
                .font(.system(size: 10)).foregroundColor(tertiary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("E-mail", text: $m.yazioEmail).textFieldStyle(.roundedBorder).frame(width: 190)
                SecureField("Mot de passe", text: $m.yazioPassword).textFieldStyle(.roundedBorder).frame(width: 150)
                    .onSubmit { m.yazioLogin?() }
                PillButton(title: m.yazioState == .loading ? "…" : "Connexion", primary: true) { m.yazioLogin?() }
            }
            if m.yazioCanImport {
                Button { m.yazioImport?() } label: {
                    Label("Utiliser les identifiants de Claude Desktop (MCP YAZIO)", systemImage: "key.fill")
                        .font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            if case .error(let e) = m.yazioState {
                Text(e).font(.system(size: 10, weight: .medium)).foregroundColor(.red)
            }
        }
    }
}

struct YazioWidget: View {
    @ObservedObject var m: IslandModel
    let style: WidgetStyle
    var body: some View {
        let d = m.yazio
        let frac = d.kcalGoal > 0 ? d.kcal / d.kcalGoal : 0
        let connected = m.yazioState == .ok || (m.yazioState == .loading && d.kcalGoal > 0)
        Card(width: HomeWidget(.yazio, style).width) {
            if !connected {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetHeader(symbol: "fork.knife", title: "YAZIO", tint: yazioGreen)
                    Spacer(minLength: 0)
                    Text(m.yazioState == .loading ? "Chargement…" : "Non connecté")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("Clique pour te connecter").font(.system(size: 10)).foregroundColor(secondary)
                }
            } else if style == .small {
                ZStack {
                    Ring(value: frac, color: yazioGreen, width: 7)
                    VStack(spacing: 0) {
                        Text(kcal(abs(d.remaining))).font(.system(size: 17, weight: .bold).monospacedDigit()).foregroundColor(.white)
                        Text(d.remaining >= 0 ? "restantes" : "en trop").font(.system(size: 8, weight: .medium)).foregroundColor(secondary)
                    }
                }
                .frame(width: 84, height: 84).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    ZStack {
                        Ring(value: frac, color: yazioGreen, width: 6)
                        VStack(spacing: 0) {
                            Text(kcal(abs(d.remaining))).font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            Text(d.remaining >= 0 ? "restant" : "en trop").font(.system(size: 7, weight: .medium)).foregroundColor(secondary)
                        }
                    }
                    .frame(width: 66, height: 66)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(kcal(d.kcal)).font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundColor(.white)
                            Text("/ \(kcal(d.kcalGoal)) kcal").font(.system(size: 9)).foregroundColor(tertiary)
                        }
                        MacroBar(title: "Protéines", value: d.protein, goal: d.proteinGoal, color: macroColors[0], showGrams: style == .wide)
                        MacroBar(title: "Glucides", value: d.carb, goal: d.carbGoal, color: macroColors[1], showGrams: style == .wide)
                        MacroBar(title: "Lipides", value: d.fat, goal: d.fatGoal, color: macroColors[2], showGrams: style == .wide)
                    }
                    if style == .wide {
                        VStack(alignment: .leading, spacing: 8) {
                            stat("drop.fill", .cyan, "\(kcal(d.water)) ml", "/ \(kcal(d.waterGoal))")
                            stat("figure.walk", .orange, kcal(d.steps), "pas")
                            stat("flame.fill", .red, kcal(d.activity), "kcal")
                        }
                        .frame(width: 70, alignment: .leading)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
    private func stat(_ symbol: String, _ c: Color, _ v: String, _ unit: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundColor(c)
            VStack(alignment: .leading, spacing: 0) {
                Text(v).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                Text(unit).font(.system(size: 8)).foregroundColor(tertiary)
            }
        }
    }
}

struct YazioDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let d = m.yazio
        if m.yazioState != .ok && d.kcalGoal == 0 {
            detailPanel { YazioLoginForm(m: m) }
        } else {
            HStack(spacing: 10) {
                detailPanel {
                    VStack(spacing: 6) {
                        ZStack {
                            Ring(value: d.kcalGoal > 0 ? d.kcal / d.kcalGoal : 0, color: yazioGreen, width: 10)
                            VStack(spacing: 0) {
                                Text(kcal(abs(d.remaining))).font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundColor(.white)
                                Text(d.remaining >= 0 ? "kcal restantes" : "kcal en trop").font(.system(size: 9, weight: .medium)).foregroundColor(secondary)
                            }
                        }
                        .frame(width: 120, height: 120)
                        Text("\(kcal(d.kcal)) mangées · \(kcal(d.activity)) brûlées").font(.system(size: 10)).foregroundColor(secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: 170)
                detailPanel {
                    VStack(alignment: .leading, spacing: 9) {
                        MacroBar(title: "Protéines", value: d.protein, goal: d.proteinGoal, color: macroColors[0])
                        MacroBar(title: "Glucides", value: d.carb, goal: d.carbGoal, color: macroColors[1])
                        MacroBar(title: "Lipides", value: d.fat, goal: d.fatGoal, color: macroColors[2])
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                        ForEach(d.meals) { meal in
                            HStack {
                                Text(meal.title).font(.system(size: 11, weight: .medium)).foregroundColor(.white)
                                Spacer()
                                Text("\(kcal(meal.kcal)) / \(kcal(meal.goal))").font(.system(size: 10).monospacedDigit())
                                    .foregroundColor(meal.kcal > meal.goal * 1.1 ? .orange : secondary)
                            }
                        }
                    }
                }
                detailPanel {
                    VStack(alignment: .leading, spacing: 10) {
                        row("drop.fill", .cyan, "Eau", "\(kcal(d.water)) / \(kcal(d.waterGoal)) ml")
                        row("figure.walk", .orange, "Pas", "\(kcal(d.steps)) / \(kcal(d.stepsGoal))")
                        row("flame.fill", .red, "Activité", "\(kcal(d.activity)) kcal")
                        if d.weight > 0 {
                            row("scalemass.fill", yazioGreen, "Poids", String(format: "%.1f kg", d.weight))
                            if d.startWeight > d.weight {
                                Text(String(format: "−%.1f kg depuis le début", d.startWeight - d.weight))
                                    .font(.system(size: 10, weight: .semibold)).foregroundColor(yazioGreen)
                            }
                        }
                        Spacer(minLength: 0)
                        HStack {
                            Button { m.yazioRefresh?() } label: {
                                Image(systemName: "arrow.clockwise").font(.system(size: 10)).foregroundColor(secondary)
                            }
                            .buttonStyle(.plain).help("Actualiser")
                            Spacer()
                            Button("Déconnecter") { m.yazioLogout?() }
                                .buttonStyle(.plain).font(.system(size: 10)).foregroundColor(tertiary)
                        }
                    }
                }
                .frame(width: 190)
            }
        }
    }
    private func row(_ symbol: String, _ c: Color, _ t: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundColor(c).frame(width: 16)
            Text(t).font(.system(size: 11)).foregroundColor(secondary)
            Spacer(minLength: 4)
            Text(v).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundColor(.white)
        }
    }
}

// MARK: - Registration

extension HomeCard { static let yazio = HomeCard(rawValue: "yazio") }

extension WidgetSpec {
    static let yazio = WidgetSpec(.yazio, "YAZIO", looks: [(.standard, 210), (.small, 112), (.wide, 300)],
        view: { AnyView(YazioWidget(m: $0, style: $1)) }, detail: { AnyView(YazioDetail(m: $0)) })
}
