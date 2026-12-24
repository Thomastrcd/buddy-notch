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

struct ReminderItem: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
}

enum PomoPhase: Equatable { case focus, shortBreak, longBreak
    var title: String { self == .focus ? "Focus" : self == .shortBreak ? "Pause" : "Grande pause" }
    var color: Color { self == .focus ? Color(red: 1, green: 0.4, blue: 0.35) : .green }
}

/// Small arithmetic parser: + − × ÷ % ^, parentheses, unary minus, "," or "." decimals.
/// Own parser because NSExpression raises (and would crash the daemon) on bad input.
struct Calc {
    private var chars: [Character] = []
    private var i = 0

    static func evaluate(_ text: String) -> Double? {
        var c = Calc()
        c.chars = Array(text.replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").filter { !$0.isWhitespace })
        guard !c.chars.isEmpty, let v = c.expr(), c.i == c.chars.count, v.isFinite else { return nil }
        return v
    }

    private mutating func peek() -> Character? { i < chars.count ? chars[i] : nil }

    private mutating func expr() -> Double? {
        guard var v = term() else { return nil }
        while let ch = peek(), ch == "+" || ch == "-" {
            i += 1
            guard let r = term() else { return nil }
            v = ch == "+" ? v + r : v - r
        }
        return v
    }

    private mutating func term() -> Double? {
        guard var v = power() else { return nil }
        while let ch = peek(), ch == "*" || ch == "/" || ch == "%" {
            i += 1
            guard let r = power() else { return nil }
            if ch == "*" { v *= r } else if ch == "/" { guard r != 0 else { return nil }; v /= r }
            else { guard r != 0 else { return nil }; v = v.truncatingRemainder(dividingBy: r) }
        }
        return v
    }

    private mutating func power() -> Double? {
        guard let b = unary() else { return nil }
        if peek() == "^" { i += 1; guard let e = power() else { return nil }; return pow(b, e) }
        return b
    }

    private mutating func unary() -> Double? {
        if peek() == "-" { i += 1; return unary().map { -$0 } }
        if peek() == "+" { i += 1; return unary() }
        return atom()
    }

    private mutating func atom() -> Double? {
        if peek() == "(" {
            i += 1
            guard let v = expr(), peek() == ")" else { return nil }
            i += 1
            return v
        }
        let start = i
        while let ch = peek(), ch.isNumber || ch == "." { i += 1 }
        guard i > start else { return nil }
        return Double(String(chars[start..<i]))
    }

    static func format(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR"); f.numberStyle = .decimal
        f.maximumFractionDigits = 8; f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}
