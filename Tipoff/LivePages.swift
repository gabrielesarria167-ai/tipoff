import SwiftUI

extension EnvironmentValues {
    /// Scrolls to another screen.
    @Entry var go: (Stop) -> Void = { _ in }
}

/// Today's games, and the three sections of the chosen one. On top of each Live screen.
private struct LiveTop: View {
    @Environment(Store.self) private var store
    @Environment(\.go) private var go
    let here: Stop, u: CGFloat
    var now = Date.now
    var body: some View {
        let games = store.games, text = here.text, wall = here.wall
        VStack(alignment: .leading, spacing: 14 * u) {
            if games.count > 6 {
                ScrollView(.horizontal) { HStack(spacing: 8 * u) { ForEach(games) { tile($0) } }.padding(4 * u) }.padding(-4 * u).scrollIndicators(.never).frame(width: 1200 * u)
            } else {
                HStack(spacing: 8 * u) { ForEach(games) { tile($0) } }
            }
            HStack(spacing: 0) {
                ForEach([Stop.score, .plays, .odds]) { s in
                    Button { go(s) } label: {
                        Text(s.section).type(16 * u, .heavy).padding(.horizontal, 18 * u).frame(height: 34 * u)
                            .foregroundStyle(s == here ? wall : text).background(Capsule().fill(s == here ? text : .clear)).contentShape(.rect)
                    }
                    .buttonStyle(Lively(tint: text)).accessibilityAddTraits(s == here ? .isSelected : [])
                }
            }
        }
        .offset(x: 40 * u, y: 10 * u)
    }
    private func tile(_ g: Live.Game) -> some View {
        let chosen = g.id == store.chosen?.id, dark = chosen && here == .plays
        return Button { store.pick(g.id) } label: {
            VStack(alignment: .leading, spacing: 1 * u) {
                row(g.a, g); row(g.b, g)
                Text(g.short(now)).type(12 * u, .semibold).padding(.leading, 32 * u)
            }
            .lineLimit(1).padding(.horizontal, 12 * u).frame(width: (store.games.count > 6 ? 176 : 193) * u, height: 76 * u) // the seventh peeks in, to show that the row scrolls
            .foregroundStyle(dark ? Color.cream : .ink).background(RoundedRectangle(cornerRadius: 12 * u).fill(dark ? Color.ink : chosen ? .mustard : .oat)).contentShape(.rect)
        }
        .buttonStyle(Lively(grow: 1.03)).allowsHitTesting(g.status > 1).accessibilityElement(children: .ignore)
        .accessibilityLabel("\(g.a.name) \(g.a.score), \(g.b.name) \(g.b.score), \(g.moment(now))").accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
    private func row(_ s: Live.Side, _ g: Live.Game) -> some View {
        HStack(spacing: 8 * u) {
            Logo(tri: s.tri, size: 22 * u)
            Text(s.name).type(15 * u, .heavy).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            if g.status > 1 { Text("\(s.score)").type(15 * u, .heavy) }
        }
    }
}

/// Shown while no game is being played: when today's start.
private struct StartTimes: View {
    @Environment(Store.self) private var store
    let now: Date
    var body: some View {
        let games = store.games.sorted { $0.utc < $1.utc }, wide = games.count <= 8
        Page(wall: .cream, text: .ink) { u in
            Text(games.isEmpty ? store.stale ? store.liveFailed ? "Could not load the games" : "Loading today's games…" : "No games today" : "No games on now").type(76 * u, .black).offset(x: 50 * u, y: 40 * u)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48 * u), count: wide ? 1 : 2), spacing: 0) {
                ForEach(games) { g in
                    VStack(spacing: 0) {
                        Color.sand.frame(height: 1)
                        HStack(spacing: 14 * u) {
                            Logo(tri: g.a.tri, size: 44 * u); Logo(tri: g.b.tri, size: 44 * u)
                            Text(wide ? "\(g.a.city) \(g.a.name) and \(g.b.city) \(g.b.name)" : "\(g.a.name) and \(g.b.name)").type(20 * u, .bold).frame(maxWidth: .infinity, alignment: .leading)
                            Text(g.final ? "\(g.a.score)–\(g.b.score), final" : g.postponed ? "Postponed" : g.utc > now ? When.text(g.utc, "HH:mm") : "About to start").type(26 * u, .heavy)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).frame(height: 70 * u)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(width: 1168 * u).offset(x: 56 * u, y: 150 * u)
        }
    }
}

struct ScorePage: View {
    @Environment(Store.self) private var store
    var now = Date.now
    var body: some View {
        if let game = store.chosen {
            let detail = store.live?.details[game.id], g = detail?.game ?? game
            Page(wall: .cream, text: .ink) { u in
                LiveTop(here: .score, u: u, now: now)
                Text(g.moment(now)).type(18 * u, .heavy).frame(width: 400 * u, alignment: .trailing).offset(x: 840 * u, y: 106 * u)
                team(g.a, detail?.playersA, detail?.shining, u).offset(x: 40 * u, y: 152 * u)
                team(g.b, detail?.playersB, detail?.shining, u).offset(x: 660 * u, y: 152 * u)
            }
        } else {
            StartTimes(now: now)
        }
    }
    private func team(_ s: Live.Side, _ players: [Live.Player]?, _ best: Int?, _ u: CGFloat) -> some View {
        let height = min(37, 512 / CGFloat(max(1, players?.count ?? 1))) * u
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16 * u) {
                Logo(tri: s.tri, size: 76 * u)
                Text("\(s.city) \(s.name)").type(30 * u, .heavy).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(s.score)").type(84 * u, .black).fixedSize()
            }
            .frame(height: 92 * u).accessibilityElement(children: .combine)
            if let players {
                row(["Player", "Min", "Pts", "Reb", "Ast", "Stl", "Blk", "Shots", "Threes"], u).font(.system(size: 14 * u, weight: .semibold)).frame(height: 26 * u).accessibilityHidden(true)
                ForEach(players) { p in
                    VStack(spacing: 0) {
                        Color.sand.frame(height: 1)
                        row(["\(p.first.prefix(1)). \(p.last)", "\(p.min)", "\(p.pts)", "\(p.reb)", "\(p.ast)", "\(p.stl)", "\(p.blk)", p.fg, "\(p.thr)–\(p.tpa)"], u, on: p.on).frame(maxHeight: .infinity)
                    }
                    .frame(height: height).pill(p.id == best ? Color.mustard : .clear).rowHover(.ink)
                    .font(.system(size: 17 * u, weight: p.id == best ? .heavy : .semibold).monospacedDigit())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(p.first) \(p.last)\(p.on ? ", on court" : ""), \(p.pts) points, \(p.reb) rebounds, \(p.ast) assists, \(p.stl) steals, \(p.blk) blocks, \(p.min) minutes")
                }
            } else {
                Text(store.liveBusy ? "Loading the stats…" : "Player stats appear once NBA.com has them").type(18 * u, .semibold).padding(.top, 20 * u)
            }
        }
        .frame(width: 580 * u)
    }
    private func row(_ c: [String], _ u: CGFloat, on: Bool = false) -> some View {
        HStack(spacing: 0) {
            Circle().fill(on ? Color.team : .clear).frame(width: 8 * u).padding(.trailing, 8 * u)
            Text(c[0]).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(1..<9, id: \.self) { i in Text(c[i]).fontWeight(i == 2 && c[i] != "Pts" ? .black : nil).frame(width: [0, 42, 42, 44, 42, 38, 38, 72, 66][i] * u, alignment: .trailing) }
        }
        .lineLimit(1).padding(.trailing, 4 * u)
    }
}

struct PlaysPage: View {
    @Environment(Store.self) private var store
    var now = Date.now
    var body: some View {
        if let game = store.chosen {
            let detail = store.live?.details[game.id], g = detail?.game ?? game
            Page(wall: .mustard, text: .ink) { u in
                Color.ink.frame(width: 4000 * u, height: 4000 * u).offset(x: 760 * u, y: 100 * u)
                LiveTop(here: .plays, u: u, now: now)
                if let p = detail?.best {
                    Group {
                        if store.cutout(p.slug) != nil { Cutout(slug: p.slug, name: "\(p.first) \(p.last)", height: 616 * u) } else { Logo(tri: p.tri, size: 300 * u).padding(.bottom, 130 * u) }
                    }
                    .frame(width: 360 * u, height: 616 * u, alignment: .bottom).offset(x: 390 * u, y: 166 * u)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(p.first)\n\(p.last)\n\(g.final ? "shone" : "is shining")").type(50 * u, .heavy).lineLimit(3).minimumScaleFactor(0.6).frame(width: 350 * u, height: 184 * u, alignment: .topLeading)
                        stat(p.pts, "points", u); stat(p.reb, "rebounds", u); stat(p.ast, "assists", u)
                    }
                    .offset(x: 40 * u, y: 180 * u)
                } else {
                    Text(detail == nil && store.liveBusy ? "Loading the players…" : "No one is shining yet").type(50 * u, .heavy).frame(width: 600 * u, alignment: .leading).offset(x: 40 * u, y: 180 * u)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(g.moment(now)).type(28 * u, .heavy).padding(.bottom, 14 * u)
                    ForEach(detail?.plays ?? []) { play($0, g, u) }
                    if detail?.plays.isEmpty ?? true { Text(detail == nil && store.liveBusy ? "Loading the plays…" : "The plays appear here as they happen").type(18 * u, .semibold) }
                }
                .foregroundStyle(Color.cream).frame(width: 444 * u, alignment: .leading).offset(x: 796 * u, y: 134 * u)
            }
        }
    }
    private func stat(_ n: Int, _ label: String, _ u: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // two digits wide, so a single digit sits under the right-hand one
            Text("00").type(86 * u, .black).hidden().overlay(alignment: .trailing) { Text("\(n)").type(86 * u, .black).fixedSize() }.frame(width: 124 * u, alignment: .leading)
            Text(label).type(22 * u, .semibold)
        }
        .frame(height: 94 * u).accessibilityElement(children: .combine)
    }
    private func play(_ p: Live.Play, _ g: Live.Game, _ u: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.cream.opacity(0.25).frame(height: 1)
            HStack(spacing: 12 * u) {
                Text(Live.Game.time(p.clock)).frame(width: 50 * u, alignment: .leading)
                Badge(tri: p.tri, u: u)
                Text(p.text).frame(maxWidth: .infinity, alignment: .leading)
                if let score = p.score { Text(score) }
            }
            .font(.system(size: 18 * u, weight: p.score == nil ? .semibold : .heavy).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8).frame(height: 46 * u)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small logo on a cream disc, readable on black.
private struct Badge: View {
    let tri: String, u: CGFloat
    var body: some View { Logo(tri: tri, size: 22 * u).frame(width: 30 * u, height: 30 * u).background(Circle().fill(Color.cream)) }
}

struct OddsPage: View {
    @Environment(Store.self) private var store
    var now = Date.now
    @State private var stat = "pts"
    @Namespace private var tab
    @Environment(\.accessibilityReduceMotion) private var still
    private static let stats = [("pts", "Points"), ("reb", "Rebounds"), ("ast", "Assists"), ("thr", "Threes")]
    var body: some View {
        if let game = store.chosen {
            let detail = store.live?.details[game.id], g = detail?.game ?? game, odds = store.odds[game.id]
            Page(wall: .ink, text: .cream) { u in
                LiveTop(here: .odds, u: u, now: now)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Logo(tri: g.a.tri, size: 50 * u).frame(width: 62 * u, height: 62 * u).background(Circle().fill(Color.cream))
                        Text("\(g.a.score)–\(g.b.score)").type(42 * u, .black).fixedSize().frame(maxWidth: .infinity)
                        Logo(tri: g.b.tri, size: 50 * u).frame(width: 62 * u, height: 62 * u).background(Circle().fill(Color.cream))
                    }
                    .frame(height: 92 * u)
                    Text(g.moment(now)).type(17 * u, .semibold).frame(maxWidth: .infinity).padding(.bottom, 14 * u)
                    if let odds {
                        bet("Who wins", (g.a.name, odds.win[0]), (g.b.name, odds.win[1]), u)
                        if let s = odds.spread[0] { bet("Winning margin", (Self.by(g.a.name, s), odds.spreadOdds[0]), (Self.by(g.b.name, -s), odds.spreadOdds[1]), u) }
                        if let t = odds.total { bet("Points by both teams", ("Over \(t.formatted(Self.plain))", odds.totalOdds[0]), ("Under \(t.formatted(Self.plain))", odds.totalOdds[1]), u) }
                    }
                }
                .frame(width: 310 * u).offset(x: 40 * u, y: 152 * u)
                list(odds, (detail?.playersA ?? []) + (detail?.playersB ?? []), u).frame(width: 840 * u, alignment: .leading).offset(x: 400 * u, y: 156 * u)
            }
        }
    }
    static let plain = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_GB"))
    /// -13.5 is "Rockets by 14 or more"; the other side of it is "Mavericks +13.5".
    static func by(_ name: String, _ spread: Double) -> String {
        spread < 0 ? "\(name) by \(Int((-spread).rounded(.down)) + 1) or more" : spread == 0 ? "\(name) to win" : "\(name) +\(spread.formatted(plain))"
    }
    private func price(_ x: Double?) -> String { x.map { $0.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_GB"))) } ?? "–" }
    private func bet(_ title: String, _ a: (String, Double?), _ b: (String, Double?), _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            Color.cream.opacity(0.25).frame(height: 1)
            Text(title).type(20 * u, .heavy).padding(.top, 8 * u)
            ForEach([a, b], id: \.0) { x in HStack { Text(x.0).type(17 * u, .semibold).lineLimit(1).minimumScaleFactor(0.7); Spacer(); Text(price(x.1)).type(20 * u, .heavy) }.accessibilityElement(children: .combine) }
        }
        .padding(.bottom, 16 * u)
    }
    @ViewBuilder private func list(_ odds: Live.Odds?, _ players: [Live.Player], _ u: CGFloat) -> some View {
        let rows = (odds?.props ?? []).filter { $0.lines[stat] != nil }.sorted { ($0.lines[stat]!.line, $1.name) > ($1.lines[stat]!.line, $0.name) }.prefix(12)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Self.stats, id: \.0) { id, name in
                    Button { withAnimation(still ? nil : .smooth(duration: 0.35)) { stat = id } } label: {
                        Text(name).type(16 * u, .heavy).padding(.horizontal, 18 * u).frame(height: 34 * u).foregroundStyle(id == stat ? Color.ink : .cream).background { if id == stat { Capsule().fill(Color.mustard).matchedGeometryEffect(id: "tab", in: tab) } }.contentShape(.rect)
                    }
                    .buttonStyle(Lively(tint: .cream)).accessibilityAddTraits(id == stat ? .isSelected : [])
                }
            }
            if rows.isEmpty {
                Text(odds == nil && store.liveBusy ? "Loading the odds…" : "No player lines for this right now").type(20 * u, .bold).padding(.top, 24 * u)
            } else {
                line(Text("").frame(width: 30 * u), Text("Player"), Text("So far, and the line to beat").frame(maxWidth: .infinity, alignment: .leading), "Over", "Under", u).font(.system(size: 14 * u, weight: .semibold)).frame(height: 32 * u).accessibilityHidden(true)
                ForEach(rows, id: \.key) { p in
                    let l = p.lines[stat]!, who = players.first { $0.key == p.key }, now = who.map { ["pts": $0.pts, "reb": $0.reb, "ast": $0.ast, "thr": $0.thr][stat]! } ?? 0
                    VStack(spacing: 0) {
                        Color.cream.opacity(0.25).frame(height: 1)
                        line(Badge(tri: p.tri, u: u), Text(p.name), bar(now, l.line, u), price(l.odds[0]), price(l.odds[1]), u).font(.system(size: 18 * u, weight: .semibold).monospacedDigit()).frame(height: 45 * u)
                    }
                    .rowHover(.cream)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(p.name), \(now) so far, line \(l.line.formatted(Self.plain)), over \(price(l.odds[0])), under \(price(l.odds[1]))")
                }
            }
        }
    }
    private func bar(_ now: Int, _ line: Double, _ u: CGFloat) -> some View {
        HStack(spacing: 10 * u) {
            Text("\(now)").type(18 * u, .black).frame(width: 30 * u, alignment: .trailing)
            ZStack(alignment: .leading) {
                Color.coal
                (Double(now) > line ? Color.mustard : .cream).scaleEffect(x: min(1, Double(now) / line), anchor: .leading)
            }
            .frame(height: 12 * u)
            Text(line.formatted(Self.plain)).frame(width: 46 * u, alignment: .leading)
        }
    }
    private func line(_ badge: some View, _ name: some View, _ middle: some View, _ over: String, _ under: String, _ u: CGFloat) -> some View {
        HStack(spacing: 14 * u) {
            badge
            name.minimumScaleFactor(0.7).frame(width: 190 * u, alignment: .leading)
            middle
            Text(over).fontWeight(.heavy).frame(width: 66 * u, alignment: .trailing)
            Text(under).fontWeight(.heavy).frame(width: 66 * u, alignment: .trailing)
        }
        .lineLimit(1)
    }
}
