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

struct RemindersCountWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let late = m.reminders.filter { ($0.due ?? .distantFuture) < Date() }.count
        Card(width: 112) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: "checklist").font(.system(size: 14, weight: .semibold)).foregroundColor(.orange)
                Spacer(minLength: 0)
                Text("\(m.reminders.count)").font(.system(size: 38, weight: .bold).monospacedDigit()).foregroundColor(.white)
                Text(late > 0 ? "\(late) en retard" : "à faire").font(.system(size: 11, weight: .medium))
                    .foregroundColor(late > 0 ? .red : secondary)
            }
        }
    }
}

struct PostItWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        WidgetBox(width: 190, padding: 10) {
            LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.45), Color(red: 0.98, green: 0.8, blue: 0.3)],
                           startPoint: .top, endPoint: .bottom)
        } content: {
            ZStack(alignment: .topLeading) {
                if m.note.isEmpty {
                    Text("Écris une note…").font(.system(size: 12, weight: .medium)).foregroundColor(.black.opacity(0.4)).padding(.top, 1)
                }
                TextEditor(text: $m.note)
                    .font(.system(size: 12, weight: .medium)).foregroundColor(Color(red: 0.25, green: 0.2, blue: 0.05))
                    .scrollContentBackground(.hidden).background(Color.clear)
                    .padding(.leading, -5)
            }
            .environment(\.colorScheme, .light)
        }
    }
}

struct PomodoroRingWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 112) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let total = m.pomoDuration(m.pomoPhase), left = m.pomoLeft
                let frac = total > 0 ? 1 - left / total : 0
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                    Circle().trim(from: 0, to: frac)
                        .stroke(m.pomoPhase.color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        let l = Int(left.rounded(.up))
                        Text(String(format: "%02d:%02d", l / 60, l % 60))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundColor(.white)
                        Button { m.pomoToggle() } label: {
                            Image(systemName: m.pomoRunning ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold)).foregroundColor(m.pomoPhase.color)
                                .frame(width: 24, height: 18).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 84, height: 84)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct RemindersCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 190) {
            VStack(alignment: .leading, spacing: 5) {
                WidgetHeader(symbol: "checklist", title: "Rappels")
                if m.reminders.isEmpty {
                    Spacer(minLength: 0)
                    Text("Tout est fait").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("ou accès aux Rappels refusé").font(.system(size: 10)).foregroundColor(tertiary)
                } else {
                    ForEach(m.reminders.prefix(4)) { r in
                        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { m.completeReminder?(r.id) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle").font(.system(size: 11)).foregroundColor(secondary)
                                Text(r.title).font(.system(size: 11)).foregroundColor(.white).lineLimit(1)
                                Spacer(minLength: 0)
                                if let d = r.due {
                                    Text(d, style: .time).font(.system(size: 9)).foregroundColor(d < Date() ? .red : tertiary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct NoteCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 190) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    WidgetHeader(symbol: "pin.fill", title: "Note")
                    Spacer(minLength: 0)
                    Button { m.detail = .note } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9, weight: .bold))
                            .foregroundColor(secondary)
                    }
                    .buttonStyle(.plain).help("Agrandir")
                }
                ZStack(alignment: .topLeading) {
                    if m.note.isEmpty {
                        Text("Écris une note…").font(.system(size: 11)).foregroundColor(tertiary).padding(.top, 1)
                    }
                    TextEditor(text: $m.note)
                        .font(.system(size: 11)).foregroundColor(.white)
                        .scrollContentBackground(.hidden).background(Color.clear)
                        .padding(.leading, -5)
                }
            }
        }
    }
}

struct PomodoroCard: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        Card(width: 150) { PomodoroBody(m: m, big: 24) }
    }
}

struct PomodoroBody: View {
    @ObservedObject var m: IslandModel
    let big: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "timer").font(.system(size: 11, weight: .semibold)).foregroundColor(m.pomoPhase.color)
                Text(m.pomoPhase.title).font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(i < m.pomoDone % 4 ? m.pomoPhase.color : Color.white.opacity(0.15))
                            .frame(width: 5, height: 5)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let left = Int(m.pomoLeft.rounded(.up))
                Text(String(format: "%02d:%02d", left / 60, left % 60))
                    .font(.system(size: big, weight: .semibold).monospacedDigit()).foregroundColor(.white)
            }
            HStack(spacing: 14) {
                ctrl(m.pomoRunning ? "pause.fill" : "play.fill") { m.pomoToggle() }
                ctrl("arrow.counterclockwise") { m.pomoReset() }
                ctrl("forward.end.fill") { m.pomoSkip() }
            }
        }
    }
    private func ctrl(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                .frame(width: 22, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RemindersDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        detailPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 14)).foregroundColor(.orange)
                    TextField("Nouveau rappel… (Entrée pour ajouter)", text: $m.newReminder)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(.white)
                        .onSubmit { m.addReminder?(m.newReminder); m.newReminder = "" }
                    Button { openBundle("com.apple.reminders") } label: {
                        Image(systemName: "arrow.up.forward.app").font(.system(size: 11)).foregroundColor(secondary)
                    }
                    .buttonStyle(.plain).help("Ouvrir Rappels")
                }
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                if m.reminders.isEmpty {
                    Spacer()
                    Text("Tout est fait 🎉").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(m.reminders) { r in
                                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { m.completeReminder?(r.id) } } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "circle").font(.system(size: 13)).foregroundColor(secondary)
                                        Text(r.title).font(.system(size: 12)).foregroundColor(.white).lineLimit(1)
                                        Spacer(minLength: 0)
                                        if let d = r.due {
                                            Text(Self.due(d)).font(.system(size: 10)).foregroundColor(d < Date() ? .red : tertiary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }
    static func due(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "d MMM HH:mm"
        return f.string(from: d)
    }
}

struct NoteDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        detailPanel {
            ZStack(alignment: .topLeading) {
                if m.note.isEmpty {
                    Text("Écris une note…").font(.system(size: 13)).foregroundColor(tertiary).padding(.top, 1)
                }
                TextEditor(text: $m.note)
                    .font(.system(size: 13)).foregroundColor(.white)
                    .scrollContentBackground(.hidden).background(Color.clear)
                    .padding(.leading, -5)
            }
        }
    }
}

struct PomodoroDetail: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        HStack(spacing: 10) {
            detailPanel { PomodoroBody(m: m, big: 46) }
            detailPanel {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Durées").font(.system(size: 11, weight: .semibold)).foregroundColor(secondary)
                    stepper("Focus", 0, 5...90, 5)
                    stepper("Pause", 1, 1...30, 1)
                    stepper("Grande pause", 2, 5...60, 5)
                    Spacer(minLength: 0)
                    Text("\(m.pomoDone) session\(m.pomoDone > 1 ? "s" : "") de focus terminée\(m.pomoDone > 1 ? "s" : "")")
                        .font(.system(size: 10)).foregroundColor(tertiary)
                }
            }
            .frame(width: 210)
        }
    }
    private func stepper(_ title: String, _ i: Int, _ range: ClosedRange<Int>, _ step: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundColor(.white)
            Spacer()
            Button { m.pomoMinutes[i] = max(range.lowerBound, m.pomoMinutes[i] - step) } label: {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                    .frame(width: 20, height: 20).background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            Text("\(m.pomoMinutes[i]) min").font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundColor(.white).frame(width: 52)
            Button { m.pomoMinutes[i] = min(range.upperBound, m.pomoMinutes[i] + step) } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                    .frame(width: 20, height: 20).background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Registration

extension HomeCard {
    static let reminders = HomeCard(rawValue: "reminders")
    static let note = HomeCard(rawValue: "note")
    static let pomodoro = HomeCard(rawValue: "pomodoro")
}

extension WidgetSpec {
    static let reminders = WidgetSpec(.reminders, "Rappels", looks: [(.standard, 190), (.count, 112)],
        view: { m, st in st == .count ? AnyView(RemindersCountWidget(m: m)) : AnyView(RemindersCard(m: m)) },
        detail: { AnyView(RemindersDetail(m: $0)) })
    static let note = WidgetSpec(.note, "Note", looks: [(.standard, 190), (.postit, 190)],
        view: { m, st in st == .postit ? AnyView(PostItWidget(m: m)) : AnyView(NoteCard(m: m)) },
        detail: { AnyView(NoteDetail(m: $0)) })
    static let pomodoro = WidgetSpec(.pomodoro, "Pomodoro", looks: [(.standard, 150), (.ring, 112)],
        view: { m, st in st == .ring ? AnyView(PomodoroRingWidget(m: m)) : AnyView(PomodoroCard(m: m)) },
        detail: { AnyView(PomodoroDetail(m: $0)) })
}
