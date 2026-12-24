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
    static let claude: NSImage? = {
        let path = "/Applications/Claude.app"
        return FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path) : nil
    }()
    static let cursor: NSImage? = {
        let path = "/Applications/Cursor.app"
        return FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path) : nil
    }()
    static let codex: NSImage? = {
        for path in ["/Applications/Codex.app", "/Applications/ChatGPT.app"] where FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }()
    static let copilot: NSImage? = {
        let path = NSString(string: "~/.buddy-notch/icons/copilot.svg").expandingTildeInPath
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
