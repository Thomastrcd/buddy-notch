import Foundation

/// Buddy XP rules (pure: compiled by tests/run.sh too).
enum XPCurve {
    /// XP for one finished turn: 5, +1 per tool call (up to 20), +5 past 2 min, +10 past 10 min. 5…35.
    static func turnXP(duration: TimeInterval, tools: Int) -> Int {
        let long = duration >= 600 ? 10 : duration >= 120 ? 5 : 0
        return 5 + min(max(tools, 0), 20) + long
    }
    /// Total XP needed to reach `level` (1 is free): 25·(level−1)² → 0, 25, 100, 225, 400, 625…
    static func threshold(_ level: Int) -> Int { let n = max(level, 1) - 1; return 25 * n * n }
    static func level(_ xp: Int) -> Int {
        var l = 1
        while threshold(l + 1) <= xp { l += 1 }
        return l
    }
    /// Where `xp` is within its level: (gained since it started, needed for the next one).
    static func progress(_ xp: Int) -> (into: Int, span: Int) {
        let l = level(xp), lo = threshold(l)
        return (xp - lo, threshold(l + 1) - lo)
    }
}
