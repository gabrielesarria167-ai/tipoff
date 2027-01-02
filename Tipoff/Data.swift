import AppKit
import Observation

struct Rockets: Decodable {
    struct Game: Decodable, Identifiable {
        let id: String, utc: Date, day: String, home: Bool, opp: String, city: String
        let status: Int, us: Int, them: Int, arena: String, arenaCity: String, tv: String?
        var final: Bool { status == 3 }
    }
    struct Team: Decodable, Identifiable {
        let tri: String, city: String, name: String, conf: String, rank: Int, w: Int, l: Int, gb: Double, streak: String, l10: String
        var id: String { tri }
    }
    struct Line: Decodable { let name: String, slug: String, games: Int, pts: Double, reb: Double, ast: Double, from: String?, to: String?, season: Season? }
    struct Season: Decodable { let pts: Double, reb: Double, ast: Double }
    struct Star: Decodable { let name: String, slug: String, pts: Double, reb: Double, ast: Double, stl: Double, fg3: Double }
    struct Matchup: Decodable { let us: Star?, them: Star? }

    struct Player: Decodable, Identifiable {
        struct Played: Decodable, Identifiable { let day: String, opp: String, home: Bool, v: [Double?]; var id: String { day } }
        let id: Int, num: String, name: String, slug: String, pos: String, height: String, age: Int, seasons: Int, games: Int
        let season: [Double?]?, spans: [[Double?]?], log: [Played]
    }

    let updated: Date, games: [Game], standings: [Team], week: Line?, watch: Line?, matchup: Matchup?
    let roster: [Player]? // missing in data saved by version 0.2

    var next: Game? { games.first { !$0.final } }
    func team(_ tri: String) -> Team? { standings.first { $0.tri == tri } }

    static func decode(_ data: Data) throws -> Rockets {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(Rockets.self, from: data)
    }
}

@MainActor @Observable final class Store {
    /// The installed app carries its own Python, scripts and pictures; a build from Xcode uses those in the project folder.
    nonisolated static let inside = Bundle.main.resourceURL.flatMap { FileManager.default.fileExists(atPath: $0.appending(path: "python").path) ? $0 : nil }
    nonisolated static let project = inside ?? URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "ProjectFolder") as? String ?? ".")
    /// Where the fetched data is kept.
    nonisolated static let saved: URL = {
        guard inside != nil else { return project.appending(path: "data") }
        let folder = URL.applicationSupportDirectory.appending(path: "Tipoff")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
    private(set) var data: Rockets?
    private(set) var loading = false
    private(set) var failed = false
    @ObservationIgnored private var pictures: [String: NSImage?] = [:]

    private(set) var live: Live?
    private(set) var odds: [String: Live.Odds] = [:]
    @ObservationIgnored private var oddsAt: [String: Date] = [:] // when each game's odds were last asked for
    private(set) var liveFailed = false
    private(set) var liveBusy = false
    private(set) var tick = Date.now // moves every ten seconds, for the menu bar
    private var picked: String?
    var reading: Int? // the player whose own page is open in the roster
    /// True while a Live screen is open: its game is then fetched every 15 seconds.
    @ObservationIgnored var watching = false { didSet { if watching && !oldValue { due = .distantPast } } }
    @ObservationIgnored private var due = Date.distantPast
    @ObservationIgnored private var seasonDue = Date.distantPast

    /// The starters take turns on today's game screen: the next one each time the window opens, without the player to watch.
    static let starters: [(slug: String, name: String)] = [("jabari-smith-jr", "Jabari Smith Jr."), ("fred-vanvleet", "Fred VanVleet"), ("alperen-sengun", "Alperen Sengun"), ("kevin-durant", "Kevin Durant"), ("amen-thompson", "Amen Thompson")]
    private var turn = UserDefaults.standard.integer(forKey: "starter")
    var starter: (slug: String, name: String) { Self.starters[turn % Self.starters.count] }
    static func turn(after turn: Int, without watch: String?) -> Int {
        let next = (turn + 1) % starters.count
        return starters[next].slug == watch ? (next + 1) % starters.count : next
    }
    func nextStarter() { turn = Self.turn(after: turn, without: data?.watch?.slug); UserDefaults.standard.set(turn, forKey: "starter") }

    init() { read(); readLive() }

    /// Keeps everything up to date for as long as the app runs, also with its window closed.
    func start() {
        Task {
            while true {
                let now = Date.now
                if now.timeIntervalSince(tick) >= 10 { tick = now }
                if now >= seasonDue { seasonDue = now + 1800; Task { await refresh() } }
                if now >= due { Task { await refreshLive() } }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func read() {
        pictures = [:]
        if let raw = try? Data(contentsOf: Self.saved.appending(path: "rockets.json")), let new = try? Rockets.decode(raw) { data = new }
        if starter.slug == data?.watch?.slug { nextStarter() } // the player to watch has just changed
    }
    private func readLive() {
        guard let raw = try? Data(contentsOf: Self.saved.appending(path: "live.json")), let new = try? Live.decode(raw) else { return }
        live = new
        if !new.odds.isEmpty { odds.merge(new.odds) { _, b in b } }
    }

    func refreshAll() { due = .distantPast; oddsAt = [:]; Task { await refresh() } }

    func refreshLive() async {
        guard !liveBusy else { return }
        liveBusy = true; due = .distantFuture
        let game = watching ? chosen?.id : nil
        let wantOdds = game.map { odds[$0] == nil || oddsAt[$0].map { Date.now.timeIntervalSince($0) > 120 } ?? true } ?? false
        let wasOn = live?.mine?.on ?? false
        let ok = await Self.python("live.py", (game.map { [$0] } ?? []) + (wantOdds ? ["--odds"] : []))
        if ok { readLive(); if wantOdds, let game { oddsAt[game] = .now } }
        liveFailed = !ok; liveBusy = false
        // a game picked while this ran is fetched straight away
        due = watching && chosen?.id != game ? .distantPast : .now + pace
        if wasOn, live?.mine?.final == true { await refresh() }
    }
    private var pace: TimeInterval {
        if live?.mine?.on == true || watching && anyOn { return 15 }
        let soon = live?.games.contains { $0.status == 1 && !$0.postponed && $0.utc < .now + 900 } ?? true
        return anyOn || soon ? 60 : 300
    }

    /// Older than 15 minutes: still shown while the new result loads, but named as saved.
    var stale: Bool { live.map { tick.timeIntervalSince($0.updated) >= 900 } ?? true }
    /// A saved result older than six hours is from another game night.
    private var fresh: Live? { live.flatMap { tick.timeIntervalSince($0.updated) < 6 * 3600 ? $0 : nil } }
    private var anyOn: Bool { fresh?.games.contains { $0.on } ?? false }
    /// Today's games: the Rockets, then those being played, those to come and those that are over.
    var games: [Live.Game] {
        let place = { (g: Live.Game) in g.a.tri == "HOU" ? 0 : g.on ? 1 : g.final ? 3 : 2 }
        // the box score runs a few seconds ahead of the list of games
        return (fresh?.games ?? []).map { fresh?.details[$0.id]?.game ?? $0 }.sorted { (place($0), $0.utc, $0.id) < (place($1), $1.utc, $1.id) }
    }
    /// The game on the Live screens; nil while no game is being played.
    var chosen: Live.Game? {
        guard anyOn else { return nil }
        return games.first { $0.id == picked && $0.status > 1 } ?? games.first { $0.on }
    }
    func pick(_ id: String) { picked = id; due = .distantPast }

    /// The Rockets' game while it is played, and after it until their next game day.
    var playing: Live.Game? { fresh?.mine.flatMap { $0.status > 1 && $0.period > 0 ? $0 : nil } }
    /// The Rockets' three best scorers: "Durant 21 points" and "Sengun 16, Thompson 12".
    var top: (String, String)? {
        guard let id = playing?.id, let players = live?.details[id]?.playersA.sorted(by: { $0.pts > $1.pts }).prefix(3), let first = players.first, first.pts > 0 else { return nil }
        return ("\(first.last) \(first.pts) points", players.dropFirst().filter { $0.pts > 0 }.map { "\($0.last) \($0.pts)" }.joined(separator: ", "))
    }

    /// The words in the menu bar: "DAL 4h 04m", "HOU 78–71 Q3" or "HOU 112–104 W".
    var menu: String {
        if !stale, let g = playing { return "HOU \(g.a.score)–\(g.b.score) \(g.final ? g.a.score > g.b.score ? "W" : "L" : g.clock == 0 && g.period == 2 ? "Half" : g.quarter)" }
        return data?.next.map { "\($0.opp) \(When.left(to: $0.utc, tick))" } ?? "Tipoff"
    }

    private func remind() async {
        guard let data else { return }
        await Reminder.schedule(Reminder.plan(data.games, { data.team($0)?.name ?? $0 }, .now))
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        let ok = await Self.python("fetch.py")
        read(); failed = !ok; loading = false
        await remind()
    }

    nonisolated private static func python(_ script: String, _ arguments: [String] = []) async -> Bool {
        await Task.detached {
            let p = Process()
            p.executableURL = project.appending(path: inside == nil ? "data/.venv/bin/python" : "python/bin/python3")
            if let inside {
                // -B: a file written into the app would break its signature
                let own = ["PYTHONHOME": inside.appending(path: "python").path, "PYTHONPATH": "", "PYTHONNOUSERSITE": "1", "PYTHONDONTWRITEBYTECODE": "1", "TIPOFF_DATA": saved.path]
                p.environment = ProcessInfo.processInfo.environment.merging(own) { _, new in new }
            }
            p.arguments = [project.appending(path: "data/\(script)").path] + arguments
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
    }

    func head(_ slug: String) -> NSImage? { picture("heads/\(slug)", ["png"]) }
    func cutout(_ slug: String) -> NSImage? { picture("cutouts/\(slug)", ["png"]) }
    func logo(_ tri: String) -> NSImage? { picture("logos/\(tri)", ["svg", "png", "pdf", "webp"]) }

    private func picture(_ path: String, _ types: [String]) -> NSImage? {
        if let hit = pictures[path] { return hit }
        let image = types.lazy.compactMap { NSImage(contentsOf: Self.project.appending(path: "assets/\(path).\($0)")) }.first
        pictures[path] = image
        return image
    }
}

/// Every date and time phrase in the app. Times are the Mac's own; Houston's sit beside them.
enum When {
    static let houston = TimeZone(identifier: "America/Chicago")!

    static var calendar: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }

    static func text(_ date: Date, _ format: String, _ zone: TimeZone = .current) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.timeZone = zone; f.dateFormat = format
        return f.string(from: date)
    }
    /// "2027-01-01" as "1 Jan".
    static func short(_ day: String) -> String { (try? Date(day, strategy: .iso8601.year().month().day())).map { text($0, "d MMM", .gmt) } ?? day }
    static func inHouston(_ date: Date) -> String { text(date, "h:mm a EEEE", houston) + " in Houston" }
    static func isToday(_ game: Rockets.Game, _ now: Date) -> Bool { game.day == text(now, "yyyy-MM-dd", houston) }

    static func tipoff(_ game: Rockets.Game, _ now: Date, _ zone: TimeZone = .current) -> String {
        guard isToday(game, now) else { return "Tip-off \(text(game.utc, "EEE d MMM, HH:mm", zone))" }
        let hour = Int(text(game.utc, "H", zone))!
        return "Tip-off at \(text(game.utc, "HH:mm", zone)) \(hour < 6 || hour >= 17 ? "tonight" : "today")"
    }
    static func countdown(to date: Date, _ now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "Under way" }
        if minutes >= 48 * 60 { return "Starts in \(minutes / 1440) days" }
        return minutes < 60 ? "Starts in \(minutes) min" : "Starts in \(minutes / 60) h \(minutes % 60) min"
    }
    /// The same in a few letters, for the menu bar: "4h 04m".
    static func left(to date: Date, _ now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "now" }
        return minutes < 60 ? "\(minutes)m" : minutes < 48 * 60 ? String(format: "%dh %02dm", minutes / 60, minutes % 60) : "\(minutes / 1440)d"
    }
    /// How much of the last 24 hours before tip-off has gone by, from 0 to 1.
    static func progress(to date: Date, _ now: Date) -> Double { min(1, max(0, 1 - date.timeIntervalSince(now) / 86400)) }
    /// The days of a month, with nils before the 1st so that it lands under its weekday.
    static func grid(_ month: Date, _ calendar: Calendar = calendar) -> [Date?] {
        let first = calendar.dateInterval(of: .month, for: month)!.start
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + calendar.range(of: .day, in: .month, for: first)!.map { calendar.date(byAdding: .day, value: $0 - 1, to: first) }
    }
    static func ordinal(_ n: Int) -> String {
        let words = ["First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth", "Eleventh", "Twelfth", "Thirteenth", "Fourteenth", "Fifteenth",
                     "Sixteenth", "Seventeenth", "Eighteenth", "Nineteenth", "Twentieth", "Twenty-first", "Twenty-second", "Twenty-third", "Twenty-fourth"]
        return words.indices.contains(n - 1) ? words[n - 1] : "\(n)"
    }
    static func streak(_ s: String) -> String {
        guard let n = Int(s.dropFirst()), n > 0 else { return "" }
        return (s.hasPrefix("W") ? "Won " : "Lost ") + (n == 1 ? "last game" : "last \(n)")
    }
}
