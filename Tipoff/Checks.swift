#if DEBUG
import SwiftUI
import UserNotifications

/// Tipoff --reminders prints what macOS allows and which reminders are waiting. Tipoff --check runs the self-checks; Tipoff --pictures <folder> [time] saves every screen as a PNG, as if it were that time. All then quit.
@MainActor enum Checks {
    static func runIfAsked() {
        let args = CommandLine.arguments
        if args.contains("--check") { check(); print("checks passed"); exit(0) }
        if args.contains("--reminders") {
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { s in
                print("permission", ["not asked yet", "denied", "allowed", "provisional"][min(3, s.authorizationStatus.rawValue)])
                center.getPendingNotificationRequests { all in
                    for r in all.sorted(by: { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .now < ($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .now }).prefix(5) { print((r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate().map { When.text($0, "EEE d MMM HH:mm") } ?? "-", r.content.title, "|", r.content.body, "| sound", r.content.sound != nil) }
                    print("waiting", all.count); exit(0)
                }
            }
            dispatchMain()
        }
        if let i = args.firstIndex(of: "--pictures"), args.count > i + 1 { pictures(URL(fileURLWithPath: args[i + 1]), args.count > i + 2 ? try! Date(args[i + 2], strategy: .iso8601) : .now); exit(0) }
    }

    static func check() {
        let rome = TimeZone(identifier: "Europe/Rome")!, date = { (s: String) in try! Date(s, strategy: .iso8601) }
        func game(_ utc: String, _ day: String) -> Rockets.Game {
            .init(id: "1", utc: date(utc), day: day, home: true, opp: "DAL", city: "Dallas", status: 1, us: 0, them: 0, arena: "", arenaCity: "", tv: nil)
        }
        let late = game("2027-01-02T01:30:00Z", "2027-01-01"), noon = date("2027-01-01T12:00:00Z")
        precondition(When.tipoff(late, noon, rome) == "Tip-off at 02:30 tonight")
        precondition(When.tipoff(late, date("2026-12-31T12:00:00Z"), rome) == "Tip-off Sat 2 Jan, 02:30")
        precondition(When.tipoff(game("2027-01-01T14:00:00Z", "2027-01-01"), noon, rome) == "Tip-off at 15:00 today")
        precondition(When.countdown(to: late.utc, noon) == "Starts in 13 h 30 min")
        precondition(When.countdown(to: noon, late.utc) == "Under way")
        precondition(When.progress(to: late.utc, late.utc.addingTimeInterval(-6 * 3600)) == 0.75 && When.progress(to: late.utc, late.utc.addingTimeInterval(-90000)) == 0 && When.progress(to: noon, late.utc) == 1)
        precondition(When.streak("L3") == "Lost last 3" && When.streak("W1") == "Won last game")
        var monday = Calendar(identifier: .gregorian); monday.timeZone = rome; monday.firstWeekday = 2
        let january = When.grid(noon, monday)
        precondition(january.prefix { $0 == nil }.count == 4 && january.count == 35)
        precondition(last("Jabari Smith Jr.") == "Smith Jr.")
        precondition(Store.turn(after: 4, without: nil) == 0 && Store.turn(after: 1, without: Store.starters[2].slug) == 3 && Store.turn(after: 3, without: Store.starters[4].slug) == 0)
        let release = { Updater.Release(tag_name: $0, assets: []) }
        precondition(release("v0.10").newer(than: "0.9") && release("v1.0").newer(than: "0.10") && !release("v0.2").newer(than: "0.2") && !release("v0.1").newer(than: "0.2"))

        func live(_ status: Int, _ period: Int, _ clock: Int, _ a: Int = 78, _ b: Int = 71) -> Live.Game {
            .init(id: "1", utc: late.utc, status: status, postponed: false, period: period, clock: clock, a: .init(tri: "HOU", city: "Houston", name: "Rockets", score: a), b: .init(tri: "DAL", city: "Dallas", name: "Mavericks", score: b))
        }
        precondition(live(2, 3, 252).moment(noon) == "3rd quarter, 4:12 left" && live(2, 3, 252).short(noon) == "Q3 4:12" && live(2, 3, 252).margin == "Rockets lead by 7")
        precondition(live(2, 2, 0).moment(noon) == "Half-time" && live(2, 1, 0).moment(noon) == "End of 1st quarter" && live(2, 5, 120).moment(noon) == "Overtime, 2:00 left" && live(2, 6, 9).short(noon) == "2OT 0:09")
        precondition(live(3, 5, 0, 99, 100).moment(noon) == "Final, after overtime" && live(3, 4, 0, 99, 100).margin == "Mavericks won by 1" && live(1, 0, 0).moment(late.utc) == "About to start")
        precondition(live(2, 1, 720).progress == 0 && live(2, 2, 0).progress == 0.5 && live(2, 5, 0).progress == 1 && live(3, 4, 0).progress == 1)
        precondition(OddsPage.by("Rockets", -13.5) == "Rockets by 14 or more" && OddsPage.by("Rockets", -13) == "Rockets by 14 or more" && OddsPage.by("Mavericks", 13.5) == "Mavericks +13.5")
        precondition(When.left(to: late.utc, late.utc.addingTimeInterval(-244 * 60)) == "4h 04m" && When.left(to: late.utc, late.utc.addingTimeInterval(-90)) == "2m")

        let plan = Reminder.plan([late, game("2027-01-02T20:00:00Z", "2027-01-02"), game("2027-01-03T14:00:00Z", "2027-01-03")], { _ in "Mavericks" }, noon, rome)
        precondition(plan.map(\.at) == ["2027-01-01T19:00:00Z", "2027-01-02T01:00:00Z", "2027-01-02T19:00:00Z", "2027-01-02T19:30:00Z", "2027-01-03T13:30:00Z"].map(date))
        precondition(plan.map(\.silent) == [false, true, false, false, false] && plan[0].title == "Rockets play the Mavericks tonight" && plan[0].body == "Tip-off at 02:30 your time")
    }

    static func pictures(_ folder: URL, _ now: Date) {
        let store = Store()
        guard store.data != nil else { print("no data"); exit(1) }
        for stop in Stop.allCases {
            let r = ImageRenderer(content: MainView(stop, frozen: now).frame(width: 1280, height: 800).environment(store).environment(Updater())); r.scale = 2
            guard let image = r.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { print("failed", stop); exit(1) }
            try! png.write(to: folder.appending(path: "\(stop).png"))
        }
        for (stop, width) in [(Stop.game, 1280.0), (.odds, 1000)] { // with a new version waiting, also in the smallest window
            let r = ImageRenderer(content: MainView(stop, frozen: now).frame(width: width, height: width * 0.625).environment(store).environment(Updater(.init(tag_name: "v0.3", assets: [])))); r.scale = 2
            try! NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "update-\(stop).png"))
        }
        for (name, slug) in [("player", "alperen-sengun"), ("player-number", "julian-phillips")] {
            store.reading = store.data?.roster?.first { $0.slug == slug }?.id
            let r = ImageRenderer(content: MainView(.roster, frozen: now).frame(width: 1280, height: 800).environment(store).environment(Updater())); r.scale = 2
            try! NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
        }
        let card = ImageRenderer(content: MenuCard().environment(store)); card.scale = 2
        try! NSBitmapImageRep(cgImage: card.cgImage!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "card.png"))
        print("saved", Stop.allCases.count + 1, "menu bar:", store.menu)
    }
}
#endif
