import SwiftUI

@main struct TipoffApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    @State private var store: Store
    @State private var updater: Updater

    init() {
        #if DEBUG
        Checks.runIfAsked()
        #endif
        let store = Store(); store.start()
        _store = State(initialValue: store)
        let updater = Updater(); updater.start()
        _updater = State(initialValue: updater)
    }
    var body: some Scene {
        Window("Tipoff", id: "main") {
            MainView().environment(store).environment(updater).preferredColorScheme(.light).frame(minWidth: 1000, minHeight: 625)
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .appInfo) { Button("Check for Updates…") { Task { await updater.ask() } }.disabled(!Updater.works || updater.busy) }
            CommandGroup(after: .newItem) { Button("Refresh") { store.refreshAll() }.keyboardShortcut("r") }
        }
        MenuBarExtra { MenuCard().environment(store) } label: { Text(store.menu).monospacedDigit() }.menuBarExtraStyle(.window)
    }
}

enum Stop: String, CaseIterable, Identifiable {
    case game = "Today's game", score = "Live", plays, odds, matchup = "Matchup", week = "Player of the week", watch = "Player to watch", roster = "Roster", schedule = "Schedule", standings = "Standings"
    var id: Self { self }
    /// The menu bar takes the colours of the screen below it.
    var wall: Color { switch self { case .matchup, .schedule, .odds: .ink; case .week, .roster: .team; case .watch, .plays: .mustard; case .game, .score, .standings: .cream } }
    var text: Color { switch self { case .matchup, .schedule, .week, .odds, .roster: .cream; case .watch, .game, .score, .plays, .standings: .ink } }
    /// Live is one name in the bar and three screens.
    var live: Bool { [.score, .plays, .odds].contains(self) }
    static let named = allCases.filter { $0 != .plays && $0 != .odds }
    var section: String { switch self { case .score: "Score and stats"; case .plays: "Shining player and plays"; case .odds: "Odds and props"; default: rawValue } }

    @MainActor @ViewBuilder func page(_ data: Rockets, now: Date = .now) -> some View {
        switch self {
        case .game: TonightPage(data: data, now: now)
        case .score: ScorePage(now: now)
        case .plays: PlaysPage(now: now)
        case .odds: OddsPage(now: now)
        case .matchup: MatchupPage(data: data)
        case .week: PlayerPage(wall: .team, text: .cream, floor: .ink, line: data.week, title: rawValue, note: "\(Stop.range(data.week)), \(Stop.over(data.week))")
        case .watch: PlayerPage(wall: .mustard, text: .ink, floor: .team, onRight: true, line: data.watch, title: rawValue, note: "Averages over his last \(data.watch?.games ?? 0) games. \(Stop.season(data.watch?.season))")
        case .roster: RosterPage(data: data)
        case .schedule: SchedulePage(data: data, now: now)
        case .standings: StandingsPage(data: data)
        }
    }
    private static func over(_ line: Rockets.Line?) -> String { line.map { $0.games == 1 ? "one game" : "averages over \($0.games) games" } ?? "" }
    private static func season(_ s: Rockets.Season?) -> String {
        let f = { (x: Double) in x.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_GB"))) }
        return s.map { "Season: \(f($0.pts)) points, \(f($0.reb)) rebounds, \(f($0.ast)) assists" } ?? ""
    }
    private static func range(_ line: Rockets.Line?) -> String {
        let day = { (s: String?) in s.flatMap { try? Date($0, strategy: .iso8601.year().month().day()) } }
        guard let a = day(line?.from), let b = day(line?.to) else { return "" }
        let utc = TimeZone.gmt, sameMonth = When.text(a, "M", utc) == When.text(b, "M", utc)
        return When.text(a, sameMonth ? "d" : "d MMM", utc) + "–" + When.text(b, sameMonth ? "d MMMM" : "d MMM", utc)
    }
}

struct MainView: View {
    @Environment(Store.self) private var store
    @Environment(Updater.self) private var updater
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var stop: Stop?
    @State private var refreshes = 0
    @State private var liveOpen = false // scrolling shows only the results; the Live button or a tab opens the other two
    @Namespace private var line
    @State private var seen: Set<Stop> = [] // an entrance plays once, then the facts are just there

    private let frozen: Date?
    /// `frozen` shows one screen as it is at that time, without scrolling, for pictures.
    init(_ stop: Stop = .game, frozen: Date? = nil) { _stop = State(initialValue: stop); self.frozen = frozen }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if let data = store.data, let frozen, let stop {
                stop.page(data, now: frozen)
            } else if let data = store.data {
                ScrollViewReader { pages in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(stops) { s in
                                TimelineView(.periodic(from: .now, by: 30)) { s.page(data, now: $0.date) }.containerRelativeFrame([.horizontal, .vertical])
                                    .environment(\.shown, still || seen.contains(s))
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging).scrollPosition(id: $stop).scrollIndicators(.never)
                    .environment(\.go, go)
                    .onScrollPhaseChange { _, phase in if phase == .idle, stop?.live != true { liveOpen = false } }
                    .onChange(of: stop?.live ?? false, initial: true) { _, on in store.watching = on }
                    .onDisappear { store.watching = false }
                    .onChange(of: stops) {
                        if let s = stop, !stops.contains(s) { stop = .score }
                        if let stop { pages.scrollTo(stop, anchor: .top) } // pages above this one came or went
                    }
                    .task(id: stop) { if (try? await Task.sleep(for: .seconds(0.15))) != nil, let stop { seen.insert(stop) } }
                }
            } else {
                Text(store.loading ? "Loading the season…" : "Could not reach NBA.com. Check your connection, then press Command-R.")
                    .type(20, .bold).foregroundStyle(Color.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.cream).ignoresSafeArea()
        .onAppear { if frozen == nil { store.nextStarter() } }
    }
    /// The plays and the odds are there only while a game is being played, and after a click.
    private var stops: [Stop] { store.chosen == nil || !liveOpen ? Stop.named : Stop.allCases }
    private func go(_ s: Stop) {
        if s.live { liveOpen = true } else if still { liveOpen = false } // without the animation no scrolling ends
        withAnimation(still ? nil : .smooth) { stop = s; if s == .roster { store.reading = nil } }
    }

    /// Where the facts on this screen come from, and from when.
    private var source: String {
        let time = { (d: Date?) in d.map { When.text($0, "HH:mm") } ?? "not loaded yet" }
        let here = stop ?? .game
        if here == .odds {
            guard let odds = store.chosen.flatMap({ store.odds[$0.id] }) else { return "Odds from ESPN" }
            return "\(odds.live ? "Live odds" : "Odds from before the game"): \(odds.book), from ESPN, \(time(odds.at))"
        }
        if store.stale, here.live || here == .game && store.playing != nil {
            return (store.liveFailed ? "Update failed. " : "Updating. ") + (store.live.map { "Saved from NBA.com, \(When.text($0.updated, "d MMM HH:mm"))" } ?? "")
        }
        if here.live || here == .game && store.playing != nil { return (store.liveFailed ? "Update failed. " : "") + "Live from NBA.com, \(time(store.live?.updated))" }
        return store.failed ? "Update failed. Stats: NBA.com, \(store.data.map { When.text($0.updated, "d MMM HH:mm") } ?? "")" : "Stats: NBA.com, \(time(store.data?.updated))"
    }

    private var bar: some View {
        let here = stop ?? .game, page = here == .roster && store.reading != nil // a player's own page is cream
        let wall = page ? Color.cream : here.wall, text = page ? Color.ink : here.text
        return HStack(spacing: 4) {
            ForEach(Array(Stop.named.enumerated()), id: \.element) { i, s in
                let on = s == here || s == .score && here.live
                Button { go(s) } label: {
                    Text(s.rawValue).type(14, on ? .heavy : .semibold)
                        .overlay(alignment: .bottom) { if on { Capsule().frame(height: 3).matchedGeometryEffect(id: "here", in: line).offset(y: 5) } }
                        .padding(.horizontal, 7).frame(height: 32).contentShape(.rect)
                }
                .buttonStyle(Lively(tint: text)).keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
            if let new = updater.new {
                Button { Task { await updater.update() } } label: {
                    Text(updater.busy ? "Updating…" : "Update to \(new.version)").type(12, .heavy).fixedSize().padding(.horizontal, 12).frame(height: 26)
                        .foregroundStyle(Color.cream).background(Capsule().fill(Color.team))
                        .overlay { if wall == .team { Capsule().strokeBorder(Color.cream, lineWidth: 1.5) } } // red on a red page
                        .contentShape(.capsule)
                }
                .buttonStyle(Lively()).allowsHitTesting(!updater.busy).padding(.trailing, 8) // not disabled: that would fade it while it says "Updating…"
            }
            if store.data != nil {
                let text = Text(source).type(12, source.hasPrefix("Update failed") ? .heavy : .semibold)
                // in a small window the page names stay whole, and this is cut short or left out
                ViewThatFits(in: .horizontal) { text; text.frame(minWidth: 80, idealWidth: 80, maxWidth: .infinity, alignment: .trailing); Color.clear.frame(width: 0, height: 0) }.layoutPriority(-1)
            }
            Button { store.refreshAll(); if !still { refreshes += 1 } } label: { Image(systemName: "arrow.clockwise").symbolEffect(.rotate, value: refreshes).frame(width: 28, height: 28).contentShape(.rect) }
                .buttonStyle(Lively(tint: text, grow: 1.1)).disabled(store.loading).accessibilityLabel("Refresh")
        }
        .lineLimit(1).padding(.leading, 84).padding(.trailing, 14).frame(height: 40)
        .foregroundStyle(text).background(wall).animation(still ? nil : .easeInOut(duration: 0.25), value: stop).animation(still ? nil : .easeOut(duration: 0.15), value: page)
    }
}
