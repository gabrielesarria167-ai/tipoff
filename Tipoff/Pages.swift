import SwiftUI

extension Color {
    static let cream = Color(red: 255 / 255, green: 243 / 255, blue: 218 / 255)
    static let mustard = Color(red: 247 / 255, green: 178 / 255, blue: 27 / 255)
    static let ink = Color(red: 21 / 255, green: 17 / 255, blue: 15 / 255)
    static let team = Color(red: 200 / 255, green: 16 / 255, blue: 46 / 255)
    static let sand = Color(red: 226 / 255, green: 211 / 255, blue: 178 / 255) // lines on cream
    static let oat = Color(red: 244 / 255, green: 228 / 255, blue: 192 / 255) // tiles on cream
    static let coal = Color(red: 42 / 255, green: 36 / 255, blue: 33 / 255) // empty days on black
}

extension EnvironmentValues {
    /// False until a screen is first opened; its entrance plays when this turns true.
    @Entry var shown = true
}

let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_GB"))

/// A stat that counts up to its value.
struct Count: View, Animatable {
    var value: Double
    let size: CGFloat, weight: Font.Weight
    var text: (Double) -> String = { $0.formatted(number) }
    nonisolated var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text(text(value)).type(size, weight) }
}

/// One screen, drawn on a 1280 by 800 sheet and scaled to the window. `u` is the size of one sheet unit.
struct Page<Content: View>: View {
    let wall: Color, text: Color
    var floor: Color?
    var moon: CGFloat? // centre, from the left
    var ring: Double?
    var bright = false // cream grows out from behind the moon until it covers the wall
    @ViewBuilder var content: (CGFloat) -> Content
    @Environment(\.shown) private var shown

    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width / 1280, g.size.height / 800)
            let dx = (g.size.width - 1280 * u) / 2, dy = (g.size.height - 800 * u) / 2
            ZStack(alignment: .topLeading) {
                wall
                let cover = bright ? 2 * hypot(g.size.width, g.size.height) : 0
                if let moon { Circle().fill(Color.cream).frame(width: cover, height: cover).position(x: dx + moon * u, y: dy + 372 * u).accessibilityHidden(true) }
                if let moon { sky(u).position(x: dx + moon * u, y: dy + 372 * u).accessibilityHidden(true) }
                if let floor { floor.offset(y: dy + 640 * u) }
                ZStack(alignment: .topLeading) { content(u) }
                    .frame(width: 1280 * u, height: 800 * u, alignment: .topLeading)
                    .offset(x: dx, y: dy)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .clipped()
        }
        .foregroundStyle(text)
    }
    private func sky(_ u: CGFloat) -> some View {
        ZStack {
            Circle().fill(wall == .mustard ? Color.cream : .mustard).frame(width: 500 * u).offset(y: shown ? 0 : 520 * u).animation(.timingCurve(0.16, 1, 0.3, 1, duration: 1), value: shown)
            if let ring {
                let line = StrokeStyle(lineWidth: 7 * u, lineCap: .round)
                Circle().stroke(Color.sand, style: line).opacity(shown ? 1 : 0).animation(.easeOut(duration: 0.5).delay(0.5), value: shown)
                Circle().trim(from: 0, to: shown ? ring : 0).stroke(Color.team, style: line).rotationEffect(.degrees(-90))
                    .opacity(ring > 0 ? 1 : 0).animation(.easeInOut(duration: 1.1).delay(0.45), value: shown)
            }
        }
        .frame(width: 536 * u, height: 536 * u)
    }
}

extension Text {
    func type(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Text {
        font(.system(size: size, weight: weight).monospacedDigit()).tracking(weight == .black ? size * -0.045 : weight == .heavy ? size * -0.015 : 0)
    }
}

/// A bold line with plain lines under it.
struct Note: View {
    let u: CGFloat, title: String, lines: [String]
    var edge = HorizontalAlignment.leading
    var body: some View {
        VStack(alignment: edge, spacing: 3 * u) {
            Text(title).type(36 * u, .heavy).lineLimit(1).minimumScaleFactor(0.6)
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).type(18 * u, .semibold) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct Cutout: View {
    @Environment(Store.self) private var store
    let slug: String, name: String, height: CGFloat
    var standing = true
    var body: some View {
        if let image = store.cutout(slug) {
            let shape = Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().frame(height: height).foregroundStyle(.black)
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(height: height).accessibilityLabel(name)
                .shadow(color: .black.opacity(standing ? 0 : 0.28), radius: height * 0.03, x: height * 0.03, y: height * 0.012)
                .background(alignment: .bottom) {
                    if standing {
                        ZStack(alignment: .bottom) {
                            // the whole player, flattened and slanted: the shadow falling back across the floor
                            shape.scaleEffect(x: 1, y: 0.17, anchor: .bottom).transformEffect(CGAffineTransform(a: 1, b: 0, c: 0.3, d: 1, tx: height * -0.3, ty: 0))
                                .blur(radius: height * 0.006).opacity(0.28).offset(y: -height * 0.012)
                            // the shoes, blurred and nudged down, so the shadow follows each sole
                            shape.frame(height: height * 0.045, alignment: .bottom).clipped()
                                .blur(radius: height * 0.007).opacity(0.7).offset(y: height * 0.011)
                        }
                        .accessibilityHidden(true)
                        // where a close-up becomes the whole player, the floor is reached last
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.35)), removal: .opacity.animation(.easeOut(duration: 0.1))))
                    }
                }
        }
    }
}

/// The team's logo, or its letters until assets/logos has a file named after it.
struct Logo: View {
    @Environment(Store.self) private var store
    let tri: String, size: CGFloat
    var color = Color.ink
    var edge = HorizontalAlignment.center
    var plain = false // one flat colour, for a logo that would vanish on its background
    var body: some View {
        if let image = store.logo(tri) {
            Image(nsImage: image).renderingMode(plain ? .template : .original).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size, alignment: Alignment(horizontal: edge, vertical: .center)).foregroundStyle(color).accessibilityLabel(tri)
        } else {
            Text(tri).type(size * 0.45, .black).foregroundStyle(color).fixedSize().frame(width: size, height: size, alignment: Alignment(horizontal: edge, vertical: .center))
        }
    }
}

struct TonightPage: View {
    @Environment(Store.self) private var store
    let data: Rockets
    var now = Date.now
    var body: some View {
        let live = store.playing
        Page(wall: .cream, text: .ink, floor: .team, moon: 640, ring: live?.progress ?? data.next.map { When.progress(to: $0.utc, now) }) { u in
            if let g = live {
                score(g.a, .team, .trailing, u).frame(width: 264 * u, alignment: .trailing).offset(x: 36 * u, y: 120 * u)
                score(g.b, .ink, .leading, u).frame(width: 264 * u, alignment: .leading).offset(x: 980 * u, y: 120 * u)
                Group {
                    Note(u: u, title: g.moment(now), lines: [g.margin, g.final ? data.next.map { "Next: \(data.team($0.opp)?.name ?? $0.city), \(When.text($0.utc, "EEE d MMM, HH:mm"))" } ?? "" : ""], edge: .trailing).frame(width: 426 * u, alignment: .trailing).offset(x: 52 * u, y: 668 * u)
                    Note(u: u, title: store.top?.0 ?? "", lines: [store.top?.1 ?? ""]).frame(width: 426 * u, alignment: .leading).offset(x: 802 * u, y: 668 * u)
                }
                .foregroundStyle(Color.cream)
            } else if let game = data.next {
                // both columns sit at the same distance from the player's centre line (640)
                side("HOU", .team, .trailing, u).frame(width: 264 * u, alignment: .trailing).offset(x: 36 * u, y: 120 * u)
                side(game.opp, .ink, .leading, u).frame(width: 264 * u, alignment: .leading).offset(x: 980 * u, y: 120 * u)
                Group {
                    Note(u: u, title: When.tipoff(game, now), lines: ["Your time. \(When.inHouston(game.utc))"], edge: .trailing).frame(width: 426 * u, alignment: .trailing).offset(x: 52 * u, y: 668 * u)
                    Note(u: u, title: When.countdown(to: game.utc, now), lines: ["\(game.arena), \(game.arenaCity)", game.tv.map { "On \($0) in the US" } ?? ""]).frame(width: 426 * u, alignment: .leading).offset(x: 802 * u, y: 668 * u)
                }
                .foregroundStyle(Color.cream)
            } else {
                Text("No games scheduled").type(60 * u, .black).offset(x: 54 * u, y: 60 * u)
            }
            Cutout(slug: store.starter.slug, name: store.starter.name, height: 690 * u).frame(width: 1280 * u).offset(y: 80 * u)
        }
    }
    private func score(_ s: Live.Side, _ color: Color, _ edge: HorizontalAlignment, _ u: CGFloat) -> some View {
        VStack(alignment: edge, spacing: 6 * u) {
            Logo(tri: s.tri, size: 140 * u, color: color, edge: edge)
            Text("\(s.score)").type(118 * u, .black).fixedSize().contentTransition(.numericText())
            Text(s.name).type(36 * u, .heavy).lineLimit(1).minimumScaleFactor(0.6)
        }
        .animation(.smooth, value: s.score).accessibilityElement(children: .ignore).accessibilityLabel("\(s.name) \(s.score)")
    }
    private func side(_ tri: String, _ color: Color, _ edge: HorizontalAlignment, _ u: CGFloat) -> some View {
        VStack(alignment: edge, spacing: 12 * u) {
            Logo(tri: tri, size: 210 * u, color: color, edge: edge)
            if let t = data.team(tri) {
                Note(u: u, title: t.name, lines: ["\(t.w)–\(t.l), \(When.ordinal(t.rank).lowercased()) in the \(t.conf)", When.streak(t.streak)], edge: edge)
            }
        }
    }
}

struct MatchupPage: View {
    let data: Rockets
    @Environment(\.shown) private var shown
    var body: some View {
        Page(wall: .ink, text: .cream, moon: 290) { u in
            if let us = data.matchup?.us, let them = data.matchup?.them {
                Cutout(slug: us.slug, name: us.name, height: 1330 * u, standing: false).offset(x: 80 * u, y: 70 * u)
                VStack(alignment: .leading, spacing: -28 * u) {
                    Text(last(us.name)).type(112 * u, .black)
                    Text("vs \(last(them.name))").type(112 * u, .black)
                }
                .lineLimit(1).minimumScaleFactor(0.5).frame(width: 640 * u, alignment: .leading).offset(x: 594 * u, y: 76 * u)
                VStack(spacing: 26 * u) {
                    bar("Points", us.pts, them.pts, u); bar("Rebounds", us.reb, them.reb, u); bar("Assists", us.ast, them.ast, u)
                    bar("Steals", us.stl, them.stl, u); bar("Three-point %", us.fg3, them.fg3, u)
                }
                .frame(width: 624 * u).offset(x: 600 * u, y: 346 * u)
            } else {
                Text("No matchup yet").type(60 * u, .black).offset(x: 54 * u, y: 60 * u)
            }
        }
    }
    private func bar(_ label: String, _ a: Double, _ b: Double, _ u: CGFloat) -> some View {
        VStack(spacing: 5 * u) {
            ZStack {
                HStack { Text(a, format: number).type(32 * u, .heavy).foregroundStyle(Color.mustard); Spacer(); Text(b, format: number).type(32 * u, .heavy) }
                Text(label).type(18 * u, .semibold)
            }
            HStack(spacing: 4 * u) {
                Color.mustard.frame(width: 620 * u * (shown && a + b > 0 ? a / (a + b) : 0.5))
                Color.cream
            }
            .frame(height: 14 * u).accessibilityHidden(true).animation(.easeInOut(duration: 0.7).delay(0.3), value: shown)
        }
        .accessibilityElement(children: .combine)
    }
}

func last(_ name: String) -> String { name.split(separator: " ", maxSplits: 1).last.map(String.init) ?? name }

struct PlayerPage: View {
    let wall: Color, text: Color, floor: Color
    var onRight = false
    let line: Rockets.Line?, title: String, note: String
    @Environment(\.shown) private var shown
    var body: some View {
        let man: CGFloat = onRight ? 985 : 290, x: CGFloat = onRight ? 56 : 600
        Page(wall: wall, text: text, floor: floor, moon: line == nil ? nil : man) { u in
            if let line {
                Cutout(slug: line.slug, name: line.name, height: 690 * u).frame(width: 580 * u).offset(x: (man - 290) * u, y: 80 * u)
                VStack(alignment: .leading, spacing: -38 * u) {
                    Text(line.name.split(separator: " ").first.map(String.init) ?? "").type(138 * u, .black)
                    Text(last(line.name)).type(138 * u, .black)
                }
                .lineLimit(1).minimumScaleFactor(0.5).frame(width: 650 * u, alignment: .leading).offset(x: (x - 8) * u, y: 80 * u)
                HStack(alignment: .top, spacing: 44 * u) { stat(line.pts, "points", 0, u); stat(line.reb, "rebounds", 1, u); stat(line.ast, "assists", 2, u) }
                    .offset(x: x * u, y: 400 * u)
                Note(u: u, title: title, lines: [note]).foregroundStyle(Color.cream).offset(x: x * u, y: 668 * u)
            } else {
                Text("No games played yet").type(60 * u, .black).offset(x: 54 * u, y: 60 * u)
            }
        }
    }
    private func stat(_ value: Double, _ label: String, _ place: Double, _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // the final number keeps the width, so nothing shifts while it counts
            Text(value, format: number).type(84 * u, .black).hidden()
                .overlay(alignment: .leading) { Count(value: shown ? value : 0, size: 84 * u, weight: .black).fixedSize().animation(.easeOut(duration: 0.6).delay(0.1 + place * 0.06), value: shown) }
            Text(label).type(18 * u, .semibold)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(value.formatted(number)) \(label)")
    }
}

struct SchedulePage: View {
    let data: Rockets
    var now = Date.now
    @State private var shift = 0
    @Environment(\.shown) private var shown

    var body: some View {
        let calendar = When.calendar
        let month = calendar.date(byAdding: .month, value: shift, to: calendar.dateInterval(of: .month, for: now)!.start)!
        let games = Dictionary(data.games.map { (calendar.startOfDay(for: $0.utc), $0) }, uniquingKeysWith: { a, _ in a })
        let days = When.grid(month), rows = (days.count + 6) / 7
        Page(wall: .ink, text: .cream) { u in
            HStack(spacing: 14 * u) {
                Text(When.text(month, "MMMM")).type(76 * u, .black)
                arrow("chevron.left", "Previous month", -1, data.games.first, month, u)
                arrow("chevron.right", "Next month", 1, data.games.last, month, u)
            }
            .offset(x: 50 * u, y: 40 * u)
            Text("Yellow is home, cream is away. Times are yours").type(15 * u, .semibold).frame(width: 464 * u, alignment: .trailing).offset(x: 760 * u, y: 92 * u)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8 * u), count: 7), spacing: 8 * u) {
                ForEach(0..<7, id: \.self) { i in
                    Text(When.text(calendar.date(byAdding: .day, value: i, to: calendar.dateInterval(of: .weekOfYear, for: now)!.start)!, "EEE"))
                        .type(14 * u, .bold).frame(maxWidth: .infinity, alignment: .leading).frame(height: 18 * u, alignment: .top)
                }
                // ids follow on from the weekday names, as a grid drops repeated ids
                ForEach(7..<days.count + 7, id: \.self) { i in
                    let day = days[i - 7]
                    cell(day, day.flatMap { games[$0] }, u).frame(height: (610 * u - 8 * u * CGFloat(rows)) / CGFloat(rows))
                        .scaleEffect(shown ? 1 : 0.92).opacity(shown ? 1 : 0.35).animation(.easeOut(duration: 0.32).delay(Double(i - 7) * 0.015), value: shown)
                }
            }
            .frame(width: 1168 * u).offset(x: 56 * u, y: 142 * u)
        }
    }
    private func arrow(_ symbol: String, _ label: String, _ step: Int, _ limit: Rockets.Game?, _ month: Date, _ u: CGFloat) -> some View {
        Button { shift += step } label: { Image(systemName: symbol).font(.system(size: 20 * u, weight: .bold)).frame(width: 36 * u, height: 36 * u).contentShape(.rect) }
            .buttonStyle(Lively(tint: .cream, grow: 1.1)).accessibilityLabel(label)
            .disabled(limit.map { Calendar.current.isDate($0.utc, equalTo: month, toGranularity: .month) } ?? true)
    }
    @ViewBuilder private func cell(_ day: Date?, _ game: Rockets.Game?, _ u: CGFloat) -> some View {
        if let day {
            let today = Calendar.current.isDate(day, inSameDayAs: now)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(When.text(day, "d") + (today ? ", today" : "")).type(14 * u, today ? .heavy : .semibold)
                    Spacer(minLength: 0)
                    if let game {
                        Text((game.home ? "Home" : "Away") + (game.final ? game.us > game.them ? ", won" : ", lost" : "")).type(14 * u, .semibold)
                        Text(game.final ? "\(game.us)–\(game.them)" : When.text(game.utc, "HH:mm")).type((game.final ? 18 : 20) * u, .heavy).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let game {
                    // the Suns' rays are the same yellow as a home day
                    Logo(tri: game.opp, size: 50 * u, color: game.home ? .ink : .team).shadow(color: game.home && game.opp == "PHX" ? .cream : .clear, radius: u).shadow(color: game.home && game.opp == "PHX" ? .cream : .clear, radius: u)
                }
            }
            .lineLimit(1).padding(.horizontal, 11 * u).padding(.vertical, 8 * u)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .foregroundStyle(game == nil ? Color.cream : .ink).background(game.map { $0.home ? Color.mustard : .cream } ?? .coal)
            .accessibilityElement(children: .combine)
        } else {
            Color.clear
        }
    }
}

struct StandingsPage: View {
    let data: Rockets
    @Environment(\.shown) private var shown
    var body: some View {
        let us = data.team("HOU"), teams = data.standings.filter { $0.conf == us?.conf }
        Page(wall: .cream, text: .ink) { u in
            Text("\(When.ordinal(us?.rank ?? 0)) in the \(us?.conf ?? "West")").type(76 * u, .black).offset(x: 50 * u, y: 40 * u)
            VStack(spacing: 0) {
                row(["", "", "Team", "Won", "Lost", "Games behind", "Streak", "Last 10"], nil, u).font(.system(size: 14 * u, weight: .semibold)).frame(height: 30 * u)
                ForEach(teams) { t in
                    let mine = t.tri == "HOU"
                    let cells = ["\(t.rank)", t.tri, "\(t.city) \(t.name)", "\(t.w)", "\(t.l)", t.gb == 0 ? "–" : t.gb.formatted(.number.locale(Locale(identifier: "en_GB"))), t.streak, t.l10.replacing("-", with: "–")]
                    // thick lines: below 6th start the play-in places, below 10th the season ends
                    (t.rank == 7 || t.rank == 11 ? Color.ink : .sand).frame(height: t.rank == 7 || t.rank == 11 ? 3 * u : 1)
                    row(cells, t.tri, u).frame(height: 39 * u)
                        .overlay {
                            if mine {
                                row(cells, t.tri, u, plain: true).frame(height: 39 * u).foregroundStyle(Color.cream).pill(.team)
                                    .mask(alignment: .leading) { Rectangle().padding(.horizontal, -12).scaleEffect(x: shown ? 1 : 0, anchor: .leading) }.animation(.easeInOut(duration: 0.6).delay(0.15), value: shown)
                            }
                        }
                        .rowHover(.ink)
                        .font(.system(size: 19 * u, weight: mine ? .heavy : .semibold).monospacedDigit())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(t.rank), \(t.city) \(t.name), won \(t.w), lost \(t.l), \(t.gb.formatted(.number.locale(Locale(identifier: "en_GB")))) games behind, \(When.streak(t.streak)), last ten \(t.l10)")
                }
            }
            .frame(width: 1168 * u).offset(x: 56 * u, y: 134 * u)
        }
    }
    private func row(_ c: [String], _ tri: String?, _ u: CGFloat, plain: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(c[0]).frame(width: 40 * u, alignment: .leading)
            Group { if let tri { Logo(tri: tri, size: 30 * u, color: plain ? .cream : .ink, plain: plain) } }.frame(width: 62 * u, alignment: .leading)
            Text(c[2]).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(3..<8, id: \.self) { i in Text(c[i]).frame(width: [0, 0, 0, 80, 80, 170, 110, 120][i] * u, alignment: .trailing) }
        }
        .lineLimit(1).padding(.horizontal, 12 * u)
    }
}
