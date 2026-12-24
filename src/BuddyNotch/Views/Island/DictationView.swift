import SwiftUI

/// Pill under the notch while dictating: mic, live waveform, the end of the transcript.
struct DictationView: View {
    @ObservedObject var m: IslandModel
    @ObservedObject var d: DictationState
    init(m: IslandModel) { self.m = m; self.d = m.dictationState }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.red.opacity(0.22)).frame(width: 30, height: 30)
                Image(systemName: d.finishing ? "ellipsis" : "mic.fill")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(.red)
            }
            HStack(alignment: .center, spacing: 2) {
                ForEach(Array(d.levels.enumerated()), id: \.offset) { _, v in
                    Capsule().fill(Color.white.opacity(0.85)).frame(width: 2.5, height: 3 + v * 22)
                }
            }
            .frame(width: 110, height: 28)
            .animation(.linear(duration: 0.07), value: d.levels)
            Text(d.text.isEmpty ? (d.finishing ? "…" : "Je t'écoute…") : String(d.text.suffix(60)))
                .font(.system(size: 13, weight: d.text.isEmpty ? .regular : .semibold))
                .foregroundColor(d.text.isEmpty ? secondary : .white)
                .lineLimit(1).truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !d.language.isEmpty {
                Text(d.language).font(.system(size: 10, weight: .bold)).foregroundColor(secondary)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, m.notchH + 6)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
