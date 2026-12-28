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

/// One dot per agent session: white pulse = working, orange pulse = needs you, green = done.
/// Agent logos: Claude's app icon (read from macOS at runtime), Copilot's octicon (MIT, ~/.buddy-notch/icons).
enum AgentIcons {
    /// App icon flattened to a plain 128 px bitmap (workspace icons are lazy multi-rep images that offscreen renders mishandle).
    private static func appIcon(_ paths: [String]) -> NSImage? {
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: path)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 128, pixelsHigh: 128, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(x: 0, y: 0, width: 128, height: 128))
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: 128, height: 128)); img.addRepresentation(rep)
        return img
    }
    static let claude = appIcon(["/Applications/Claude.app"])
    static let cursor = appIcon(["/Applications/Cursor.app"])
    static let codex = appIcon(["/Applications/Codex.app", "/Applications/ChatGPT.app"])
    static let antigravity = appIcon(["/Applications/Antigravity.app"])
    static let copilot: NSImage? = {
        let path = AppInstall.resource("icons/copilot.svg")
        let img = NSImage(contentsOfFile: path)
        img?.isTemplate = true
        return img
    }()
}

struct AgentLogo: View {
    let agent: String
    let size: CGFloat
    var body: some View {
        if agent == "claude", let img = AgentIcons.claude {
            Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
        } else if agent == "cursor", let img = AgentIcons.cursor {
            Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
        } else if agent == "codex", let img = AgentIcons.codex {
            Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
        } else if agent == "antigravity", let img = AgentIcons.antigravity {
            Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
        } else if agent == "antigravity" {
            Image(systemName: "arrow.up.circle.fill").font(.system(size: size * 0.8, weight: .semibold))
                .foregroundColor(.white).frame(width: size, height: size)
        } else if agent == "codex" {
            Image(systemName: "terminal.fill").font(.system(size: size * 0.62, weight: .semibold))
                .foregroundColor(.white).frame(width: size, height: size)
        } else if agent == "copilot", let img = AgentIcons.copilot {
            Image(nsImage: img).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                .foregroundColor(.white).frame(width: size * 0.9, height: size * 0.9)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "sparkles").font(.system(size: size * 0.7, weight: .semibold))
                .foregroundColor(.white).frame(width: size, height: size)
        }
    }
}
