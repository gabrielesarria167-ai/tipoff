import Foundation

/// What data/live.py writes. `a` is shown first: the Rockets when they play, otherwise the away team.
struct Live: Decodable {
    struct Side: Decodable { let tri: String, city: String, name: String, score: Int }
    struct Game: Decodable, Identifiable {
        let id: String, utc: Date, status: Int, postponed: Bool, period: Int, clock: Int, a: Side, b: Side
        var on: Bool { status == 2 }
        var final: Bool { status == 3 }
    }
    struct Player: Decodable, Identifiable {
        let id: Int, tri: String, first: String, last: String, slug: String, key: String, on: Bool
        let min: Int, pts: Int, reb: Int, ast: Int, stl: Int, blk: Int, fg: String, thr: Int, tpa: Int
    }
    struct Play: Decodable, Identifiable { let id: Int, period: Int, clock: Int, tri: String, text: String, score: String? }
    struct Detail: Decodable {
        let game: Game, playersA: [Player], playersB: [Player], shining: Int?, plays: [Play]
        var best: Player? { (playersA + playersB).first { $0.id == shining } }
        private enum Key: CodingKey { case playersA, playersB, shining, plays }
        init(from decoder: Decoder) throws {
            game = try Game(from: decoder)
            let c = try decoder.container(keyedBy: Key.self)
            playersA = try c.decode([Player].self, forKey: .playersA); playersB = try c.decode([Player].self, forKey: .playersB)
            shining = try c.decodeIfPresent(Int.self, forKey: .shining); plays = try c.decode([Play].self, forKey: .plays)
        }
    }
    struct Odds: Decodable {
        struct Line: Decodable { let line: Double, odds: [Double] } // over, then under
        struct Prop: Decodable { let key: String, name: String, tri: String, lines: [String: Line] }
        let win: [Double?], spread: [Double?], spreadOdds: [Double?], total: Double?, totalOdds: [Double?], book: String, live: Bool, at: Date, props: [Prop]
    }
    let updated: Date, ours: String?, games: [Game], details: [String: Detail], odds: [String: Odds]

    /// Today's Rockets game, or their last one on a day without.
    var mine: Game? { ours.flatMap { id in details[id]?.game ?? games.first { $0.id == id } } }

    static func decode(_ data: Data) throws -> Live {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(Live.self, from: data)
    }
}

extension Live.Game {
    private static func nth(_ n: Int) -> String { ["1st", "2nd", "3rd"].indices.contains(n - 1) ? ["1st", "2nd", "3rd"][n - 1] : "\(n)th" }
    static func time(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    /// "3rd quarter, 4:12 left"
    func moment(_ now: Date) -> String {
        if final { return period > 4 ? "Final, after overtime" : "Final" }
        if !on || period == 0 { return start(now) }
        let part = period <= 4 ? "\(Self.nth(period)) quarter" : period == 5 ? "overtime" : "\(Self.nth(period - 4)) overtime"
        if clock == 0 { return period == 2 ? "Half-time" : "End of \(part)" }
        return part.prefix(1).uppercased() + part.dropFirst() + ", \(Self.time(clock)) left"
    }
    /// "Q3 4:12", for small places
    func short(_ now: Date) -> String {
        if final { return "Final" }
        if !on || period == 0 { return start(now) }
        if clock == 0 { return period == 2 ? "Half-time" : "End \(quarter)" }
        return "\(quarter) \(Self.time(clock))"
    }
    var quarter: String { period <= 4 ? "Q\(period)" : period == 5 ? "OT" : "\(period - 4)OT" }
    private func start(_ now: Date) -> String { postponed ? "Postponed" : utc > now ? "Starts \(When.text(utc, "HH:mm"))" : "About to start" }

    /// How much of the game has been played, from 0 to 1. Each overtime adds five minutes to it.
    var progress: Double {
        if final { return 1 }
        guard period > 0 else { return 0 }
        let played = period <= 4 ? period * 720 - clock : 2880 + (period - 4) * 300 - clock
        return min(1, max(0, Double(played) / Double(2880 + max(0, period - 4) * 300)))
    }
    /// "Rockets lead by 7"
    var margin: String {
        if a.score == b.score { return "Tied" }
        return "\((a.score > b.score ? a : b).name) \(final ? "won" : "lead") by \(abs(a.score - b.score))"
    }
}
