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

/// Debug: offscreen render of every home page (what the expanded island shows).
@MainActor func notchSnapshot(_ m: IslandModel) {
    let keep = m.pageIndex
    for i in m.pages.indices {
        m.pageIndex = i
        let w: CGFloat = 576, h = m.notchH + 168
        let view = ZStack(alignment: .top) {
            Color.black
            HomeBackdrop(m: m)
            ExpandedView(m: m).padding(.top, m.notchH + 8).padding(.horizontal, 8)
        }
        .frame(width: w, height: h)
        .environment(\.colorScheme, .dark)
        .environment(\.notchTheme, m.theme.tokens)
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "/tmp/notch-snap-\(i).png"))
        }
    }
    m.pageIndex = keep
    widgetGallery(m)
    notchLog("snapshot written")
}

/// Debug: every registered widget in every look, one row per widget → /tmp/notch-widgets.png.
@MainActor func widgetGallery(_ m: IslandModel) {
    let view = VStack(alignment: .leading, spacing: 10) {
        // Every sky condition, to judge the weather animation.
        HStack(spacing: 8) {
            ForEach(["sun.max.fill", "cloud.sun.fill", "cloud.fill", "cloud.rain.fill", "cloud.bolt.rain.fill",
                     "cloud.snow.fill", "cloud.fog.fill", "moon.stars.fill"], id: \.self) { sym in
                SkyView(symbol: sym).frame(width: 150, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        ForEach(WidgetRegistry.all, id: \.card.rawValue) { spec in
            HStack(alignment: .top, spacing: 10) {
                ForEach(spec.looks, id: \.style) { look in spec.view(m, look.style) }
            }
        }
    }
    .padding(14)
    .background(Color(white: 0.08))
    .environment(\.colorScheme, .dark)
    .environment(\.notchTheme, m.theme.tokens)
    let r = ImageRenderer(content: view)
    r.scale = 2
    if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: "/tmp/notch-widgets.png"))
    }
}
