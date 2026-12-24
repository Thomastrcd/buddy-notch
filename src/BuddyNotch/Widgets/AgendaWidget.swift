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

struct AgendaWidget: View {
    @ObservedObject var m: IslandModel
    var body: some View {
        let today = m.events.filter { Calendar.current.isDateInToday($0.start) || $0.start < Date() }
        Card(width: 220) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Self.weekday()).font(.system(size: 11, weight: .bold)).foregroundColor(.red)
                    Text(Self.dayNumber()).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    Spacer()
                }
                if today.isEmpty {
                    Spacer(minLength: 0)
                    Text("Rien de prévu aujourd'hui").font(.system(size: 11)).foregroundColor(secondary)
                    Spacer(minLength: 0)
                } else {
                    ForEach(today.prefix(3)) { e in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 1.5).fill(e.color).frame(width: 3, height: 20)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.title).font(.system(size: 10, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                                Text(InfoDetail.time(e)).font(.system(size: 9)).foregroundColor(secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
    static func weekday() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE"
        return f.string(from: Date()).uppercased()
    }
    static func dayNumber() -> String {
        let f = DateFormatter(); f.dateFormat = "d"; return f.string(from: Date())
    }
}
