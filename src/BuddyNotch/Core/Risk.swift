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

let riskyPatterns: [String] = [
    #"\b(sudo|doas|su|eval|exec|dd|mkfs\S*|diskutil|shutdown|reboot|halt|killall|pkill|launchctl|csrutil|tccutil|osascript|security|crontab|chown)\b"#,
    #"\brm\b.*\s-{1,2}[a-z-]*[rf]"#,
    #"\bfind\b.*\s-(delete|exec|execdir|ok)\b"#,
    #"\bchmod\b.*(\s-\w*R|777)"#,
    #"\bgit\b.*\bpush\b"#,
    #"\bgit\b.*\breset\b.*--hard"#,
    #"\bgit\b.*\b(clean|filter-branch|filter-repo)\b"#,
    #"\bgit\b.*\b(checkout|restore)\b.*\s(\.|--)(\s|$)"#,
    #"\|\s*(\S*/)?(ba|z|da|fi|k)?sh\b"#,
    #"\|\s*(\S*/)?(python\S*|node|ruby|perl|php)\b"#,
    #"\b(ba|z|da|k)?sh\s+-\w*c\b"#,
    #"\b(npm|yarn|pnpm|cargo|gem|twine)\b.*\b(publish|upload|push)\b"#,
    #"\b(terraform|kubectl|helm|aws|gcloud|az)\b"#,
    #"\b(drop|truncate)\s+(table|database|schema)\b"#,
    #"(\.ssh|\.aws|\.gnupg|\.netrc|\.env\b|id_rsa|id_ed25519|/etc/|/dev/r?disk)"#,
]
let simpleReadPattern =
    #"^\s*(ls|pwd|cat|head|tail|wc|grep|rg|which|git[ \t]+(status|diff|log|show))([ \t]+[^;&|<>`$()\n\r]*)?$"#

func isRisky(_ command: String) -> Bool {
    riskyPatterns.contains { command.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
}

func findCommands(_ value: Any) -> [String] {
    if let dict = value as? [String: Any] {
        return dict.flatMap { k, v -> [String] in
            k == "command" ? (v as? String).map { [$0] } ?? [] : findCommands(v)
        }
    }
    if let arr = value as? [Any] { return arr.flatMap { findCommands($0) } }
    if let s = value as? String, s.hasPrefix("{"),
       let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) { return findCommands(obj) }
    return []
}

func containsBypass(_ v: Any) -> Bool {
    if let d = v as? [String: Any] {
        return (d["requestSandboxBypass"] as? Bool == true) || d.values.contains { containsBypass($0) }
    }
    if let a = v as? [Any] { return a.contains { containsBypass($0) } }
    if let s = v as? String { return s.contains("\"requestSandboxBypass\":true") }
    return false
}

func revealHidden(_ text: String) -> String {
    var r = ""
    for s in text.unicodeScalars {
        let c = s.properties.generalCategory
        if (c == .control || c == .format || c == .lineSeparator || c == .paragraphSeparator)
            && s != "\n" && s != "\t" {
            r += "⟨U+\(String(s.value, radix: 16, uppercase: true))⟩"
        } else { r.unicodeScalars.append(s) }
    }
    return r
}


typealias RespondFn = ([String: Any]) -> Void
