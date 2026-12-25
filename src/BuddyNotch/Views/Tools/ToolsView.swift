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

struct ToolsView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 6) {
                tool(.calculator, "plus.forwardslash.minus")
                tool(.pomodoro, "timer")
                tool(.prompter, "text.alignleft")
            }
            Group {
                switch m.toolTab {
                case .calculator: CalculatorView(m: m)
                case .pomodoro: PomodoroBody(m: m, big: 30)
                case .prompter: PrompterEditor(m: m)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Surface(radius: 20))
        }
        .padding(.horizontal, 14)
        .frame(height: 112)
    }
    private func tool(_ t: ToolTab, _ symbol: String) -> some View {
        let on = m.toolTab == t
        return Button { m.toolTab = t } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundColor(on ? .black : .white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(on ? Color.white : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}

struct CalculatorView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let value = Calc.evaluate(m.calcInput)
        VStack(alignment: .leading, spacing: 6) {
            TextField("Calcul, ex. (12 + 8) × 3", text: $m.calcInput)
                .textFieldStyle(.plain).font(.system(size: 13, design: .monospaced)).foregroundColor(.white)
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline) {
                Text(value.map { "= " + Calc.format($0) } ?? (m.calcInput.isEmpty ? "= 0" : "…"))
                    .font(.system(size: 26, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Spacer()
                if let v = value {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Calc.format(v), forType: .string)
                    } label: {
                        Label("Copier", systemImage: "doc.on.doc").font(.system(size: 11, weight: .medium)).foregroundColor(secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PrompterEditor: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if m.prompterText.isEmpty {
                    Text("Colle ton texte ici…").font(.system(size: 11)).foregroundColor(tertiary).padding(.top, 1)
                }
                TextEditor(text: $m.prompterText)
                    .font(.system(size: 11)).foregroundColor(.white)
                    .scrollContentBackground(.hidden).background(Color.clear)
                    .padding(.leading, -5)
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { m.prompterRewind(); m.prompterToggle() } label: {
                    Label("Lancer", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(.black)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
                Text("Vitesse \(Int(m.prompterSpeed))").font(.system(size: 10)).foregroundColor(secondary)
                Slider(value: $m.prompterSpeed, in: 3...80).frame(width: 110).controlSize(.mini)
                HStack(spacing: 5) {
                    ForEach(IslandModel.prompterColors.indices, id: \.self) { i in
                        Button { m.prompterColor = i } label: {
                            Circle().fill(IslandModel.prompterColors[i]).frame(width: 13, height: 13)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: m.prompterColor == i ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 3)
            }
            .frame(width: 120)
        }
    }
}

/// Teleprompter under the notch: text scrolls up; click or Esc stops.
struct PrompterView: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let start = m.prompterStart, base = m.prompterOffset, speed = m.prompterSpeed
        let color = IslandModel.prompterColors[min(max(0, m.prompterColor), IslandModel.prompterColors.count - 1)]
        let lead = base == 0 ? IslandModel.prompterLeadIn : 0
        GeometryReader { geo in
            // Reading line at 40 % of the height: the first line starts there, then the text climbs.
            let line = geo.size.height * 0.4
            TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
                let y = base + max(0, ctx.date.timeIntervalSince(start) - lead) * speed
                Text(m.prompterText)
                    .font(.system(size: 19, weight: .semibold)).foregroundColor(color)
                    .multilineTextAlignment(.center).lineSpacing(6)
                    .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
                    .offset(y: line - 12 - y)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.35), location: 0.18),
                                                 .init(color: .white, location: 0.32), .init(color: .white, location: 0.62),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            }
            // Reading line markers
            ForEach([0, 1], id: \.self) { side in
                Image(systemName: side == 0 ? "arrowtriangle.right.fill" : "arrowtriangle.left.fill")
                    .font(.system(size: 8)).foregroundColor(color.opacity(0.6))
                    .position(x: side == 0 ? 14 : geo.size.width - 14, y: line)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text("clic pour arrêter").font(.system(size: 9)).foregroundColor(tertiary).padding(8)
        }
    }
}
