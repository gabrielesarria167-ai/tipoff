import SwiftUI

/// Every player in a column. The one under the pointer fills the rest of the screen; a click opens their own page.
struct RosterPage: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    let data: Rockets
    @State private var at: Int?
    var body: some View {
        if let p = data.roster?.first(where: { $0.id == store.reading }) {
            RosterPlayer(p: p)
        } else {
            column
        }
    }
    private var column: some View {
        Page(wall: .team, text: .cream, moon: 250) { u in
            if let players = data.roster, let p = players.first(where: { $0.id == at }) ?? players.first {
                ZStack { Portrait(p: p, u: u).id(p.id).transition(.opacity) }.frame(width: 512 * u, height: 1400 * u, alignment: .top).clipped().animation(still ? nil : .easeOut(duration: 0.18), value: p.id)
                VStack(alignment: .leading, spacing: 10 * u) {
                    Text(p.name).type(80 * u, .black).lineLimit(1).minimumScaleFactor(0.5).frame(height: 84 * u)
                    HStack(alignment: .firstTextBaseline, spacing: 40 * u) {
                        ForEach([0, 2, 1], id: \.self) { i in
                            HStack(alignment: .firstTextBaseline, spacing: 8 * u) { Text(Stat.all[i].text(p.season?[i])).type(56 * u, .black); Text(Stat.all[i].name).type(18 * u, .semibold) }
                        }
                    }
                }
                .frame(width: 712 * u, alignment: .leading).offset(x: 536 * u, y: 20 * u).accessibilityHidden(true)
                // wider than the sheet, so that it reaches the edge of a wide window
                let height = min(34, 560 / CGFloat(players.count + 1))
                VStack(alignment: .leading, spacing: 0) {
                    cells(nil, ["", "Player", "Position", "Games", "Points", "Assists", "Rebounds"], u).type(13 * u, .semibold).frame(height: height * u).accessibilityHidden(true)
                    ForEach(players) { q in
                        Button { withAnimation(still ? nil : .easeOut(duration: 0.2)) { store.reading = q.id } } label: {
                            cells(q.slug, [q.num, q.name, q.pos, "\(q.games)"] + [0, 2, 1].map { Stat.all[$0].text(q.season?[$0]) }, u)
                                .type(17 * u, q.id == p.id ? .heavy : .semibold).frame(height: height * u).frame(width: 2400 * u, alignment: .leading)
                                .foregroundStyle(q.id == p.id ? Color.ink : .cream).background(q.id == p.id ? Color.mustard : .clear).contentShape(.rect)
                        }
                        .buttonStyle(.plain).onHover { if $0 { at = q.id } }
                        .accessibilityLabel("\(q.name), number \(q.num), \(q.pos), \(Stat.all[0].text(q.season?[0])) points")
                    }
                }
                .frame(width: 2400 * u, alignment: .leading).padding(.top, 4 * u).frame(height: 900 * u, alignment: .top).background(Color.ink).offset(x: 512 * u, y: 206 * u)
            } else {
                Text(store.loading ? "Loading the roster…" : "No roster yet").type(60 * u, .black).offset(x: 54 * u, y: 60 * u)
            }
        }
    }
    private func cells(_ slug: String?, _ c: [String], _ u: CGFloat) -> CellRow { CellRow(slug: slug, c: c, u: u) }
}

/// One line of the column.
private struct CellRow: View {
    let slug: String?, c: [String], u: CGFloat
    func type(_ size: CGFloat, _ weight: Font.Weight) -> some View { font(.system(size: size, weight: weight).monospacedDigit()) }
    var body: some View {
        HStack(spacing: 0) {
            Text(c[0]).fontWeight(.black).frame(width: 38 * u, alignment: .leading)
            ZStack { Color.clear.frame(height: 0); if let slug { Head(slug: slug, size: 27 * u).frame(maxWidth: .infinity, alignment: .leading) } }.frame(width: 37 * u, alignment: .leading)
            Text(c[1]).padding(.trailing, 8 * u).frame(width: 176 * u, alignment: .leading)
            Text(c[2]).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(3..<7, id: \.self) { Text(c[$0]).frame(width: [0, 0, 0, 50, 66, 70, 88][$0] * u, alignment: .trailing) }
        }
        .lineLimit(1).minimumScaleFactor(0.85).frame(width: 688 * u).padding(.horizontal, 24 * u)
    }
}

/// A headshot in a circle. Every picture in assets/heads is an NBA.com headshot, 1040 by 760 with the head in the middle.
private struct Head: View {
    @Environment(Store.self) private var store
    let slug: String, size: CGFloat
    var body: some View {
        Circle().fill(Color.cream).frame(width: size, height: size).overlay(alignment: .top) {
            if let image = store.head(slug) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: size * 1.95).offset(y: size * 0.05)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.6)).foregroundStyle(Color.ink).frame(height: size)
            }
        }
        .clipShape(Circle()).accessibilityHidden(true)
    }
}

/// The player close up, or the jersey number until assets/players has a picture.
private struct Portrait: View {
    @Environment(Store.self) private var store
    let p: Rockets.Player, u: CGFloat
    var body: some View {
        if let size = store.cutout(p.slug)?.size {
            let height = min(1330, 520 * size.height / size.width)
            Cutout(slug: p.slug, name: p.name, height: height * u, standing: false).frame(width: 500 * u).padding(.top, 56 * u)
        } else {
            Jersey(p: p, u: u)
        }
    }
}
private struct Jersey: View {
    let p: Rockets.Player, u: CGFloat
    var body: some View { Text(p.num).type(280 * u, .black).foregroundStyle(Color.ink).fixedSize().frame(width: 500 * u, height: 744 * u).accessibilityHidden(true) }
}

/// The ten stats, in the order data/fetch.py writes them.
struct Stat {
    let name: String, short: String
    static let all = [Stat(name: "points", short: "Pts"), .init(name: "rebounds", short: "Reb"), .init(name: "assists", short: "Ast"), .init(name: "steals", short: "Stl"), .init(name: "blocks", short: "Blk"),
                      .init(name: "minutes", short: "Min"), .init(name: "field goal %", short: "FG%"), .init(name: "three-point %", short: "3P%"), .init(name: "true shooting %", short: "TS%"), .init(name: "plus/minus", short: "+/−")]
    var signed: Bool { short == "+/−" }
    func text(_ v: Double?) -> String { v.map { signed ? $0.formatted(number.sign(strategy: .always(includingZero: false))).replacing("-", with: "−") : $0.formatted(number) } ?? "–" }
    /// One game: whole numbers, except for the percentages.
    func game(_ v: Double?) -> String {
        guard let v else { return "–" }
        let n = Int(v.rounded())
        return short.hasSuffix("%") ? "\(n)%" : signed && n > 0 ? "+\(n)" : "\(n)".replacing("-", with: "−")
    }
}

/// A player's own page: ten stats, the last 3, 5 and 10 games, and the last ten against the average for the stat that is chosen.
private struct RosterPlayer: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    let p: Rockets.Player
    @State private var i = 0
    var body: some View {
        Page(wall: .cream, text: .ink, moon: 250) { u in
            if store.cutout(p.slug) != nil { Cutout(slug: p.slug, name: p.name, height: 690 * u).frame(width: 500 * u).offset(y: 80 * u) } else { Jersey(p: p, u: u) }
            Button { withAnimation(still ? nil : .easeOut(duration: 0.2)) { store.reading = nil } } label: {
                Label("Roster", systemImage: "chevron.left").labelStyle(.titleAndIcon).font(.system(size: 16 * u, weight: .heavy)).padding(.horizontal, 12 * u).frame(height: 34 * u).contentShape(.rect)
            }
            .buttonStyle(Lively(tint: .ink)).offset(x: 44 * u, y: 10 * u)
            VStack(alignment: .leading, spacing: 0) {
                Text(p.name).type(68 * u, .black).lineLimit(1).minimumScaleFactor(0.5).frame(height: 72 * u)
                Text(about).type(16 * u, .semibold).padding(.bottom, 14 * u)
                if let season = p.season {
                    tiles(season, u).padding(.bottom, 14 * u)
                    table(season, u).padding(.bottom, 20 * u)
                    chart(season[i], u)
                } else {
                    Text("No games yet this season").type(36 * u, .heavy).padding(.top, 30 * u)
                }
            }
            .frame(width: 712 * u, alignment: .leading).offset(x: 512 * u, y: 10 * u)
        }
    }
    private var about: String {
        ["Number \(p.num)", p.pos.lowercased(), p.height, "\(p.age) years old", p.seasons == 0 ? "first season" : "\(When.ordinal(p.seasons + 1).lowercased()) season", "\(p.games) game\(p.games == 1 ? "" : "s") played"].joined(separator: ", ")
    }
    private func tiles(_ season: [Double?], _ u: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6 * u), count: 5), spacing: 6 * u) {
            ForEach(Stat.all.indices, id: \.self) { s in
                Button { withAnimation(still ? nil : .smooth(duration: 0.35)) { i = s } } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Stat.all[s].text(season[s])).type(40 * u, .black).frame(height: 42 * u)
                        Text(Stat.all[s].name).type(14 * u, .semibold)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12 * u).frame(height: 72 * u)
                    .foregroundStyle(s == i ? Color.cream : .ink).background(s == i ? Color.ink : .oat).contentShape(.rect)
                }
                .buttonStyle(Lively(grow: 1.03)).accessibilityElement(children: .combine).accessibilityAddTraits(s == i ? .isSelected : []).accessibilityHint("Shows the last ten games")
            }
        }
    }
    private func table(_ season: [Double?], _ u: CGFloat) -> some View {
        let rows = [(3, p.spans[0]), (5, p.spans[1]), (10, p.spans[2])].map { ("Last \($0.0) games", $0.1) } + [("Season", season)]
        return VStack(spacing: 0) {
            line("Average over", Stat.all.map(\.short), 14, u).frame(height: 26 * u)
            ForEach(rows, id: \.0) { name, values in
                (name == "Season" ? Color.ink : .sand).frame(height: name == "Season" ? 3 * u : 1)
                line(name, Stat.all.indices.map { Stat.all[$0].text(values?[$0]) }, 16, u).frame(height: 29 * u).rowHover(.ink).accessibilityElement(children: .combine)
            }
        }
    }
    private func line(_ name: String, _ cells: [String], _ size: CGFloat, _ u: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(cells.indices, id: \.self) { Text(cells[$0]).fontWeight($0 == i ? .black : .semibold).frame(width: 58 * u, alignment: .trailing) }
        }
        .font(.system(size: size * u, weight: .semibold).monospacedDigit()).lineLimit(1)
    }

    /// Each bar starts at the season's average: up is over it, down is under it.
    @ViewBuilder private func chart(_ average: Double?, _ u: CGFloat) -> some View {
        let stat = Stat.all[i], games = Array(p.log.reversed()), played = games.compactMap { $0.v[i] }
        if let average, !played.isEmpty {
            let over = played.filter { $0 > average }.count
            let top = max(0, played.max()! - average), low = max(0, average - played.min()!), scale = top + low > 0 ? 180 / (top + low) : 0
            let base = 20 + (top + low > 0 ? top * scale : 90)
            HStack(alignment: .firstTextBaseline) {
                Text("\(stat.name.prefix(1).uppercased() + stat.name.dropFirst()): over \(stat.text(average)) in \(over) of \(played.count == 1 ? "1 game" : "the last \(played.count)")").type(24 * u, .heavy)
                Spacer()
                Text("Red is over, black is under").type(14 * u, .semibold)
            }
            .lineLimit(1).padding(.bottom, 8 * u)
            HStack(alignment: .top, spacing: 0) {
                ForEach(games) { g in
                    let v = g.v[i], d = (v ?? average) - average, height = abs(d) * scale * u
                    VStack(spacing: 4 * u) {
                        ZStack(alignment: .top) {
                            Color.clear
                            (d >= 0 ? Color.team : .ink).frame(width: 46 * u, height: height).offset(y: base * u - (d > 0 ? height : 0))
                            Text(stat.game(v)).type(15 * u, .heavy).frame(height: 18 * u).offset(y: base * u + (d >= 0 ? -height - 20 * u : height + 2 * u))
                        }
                        .frame(height: 222 * u)
                        Logo(tri: g.opp, size: 26 * u)
                        Text(When.short(g.day)).type(12 * u, .semibold)
                    }
                    .frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(When.short(g.day)) \(g.home ? "against" : "at") \(g.opp): \(stat.game(v)) \(stat.name), \(v == nil ? "no attempts" : d > 0 ? "over" : d < 0 ? "under" : "on") the average")
                }
            }
            .overlay(alignment: .top) { Color.ink.frame(height: 2 * u).offset(y: (base - 1) * u) }
        } else {
            Text("No attempts yet this season").type(24 * u, .heavy)
        }
    }
}
