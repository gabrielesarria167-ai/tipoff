import SwiftUI
import UserNotifications

/// The card under the menu bar text.
struct MenuCard: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let live = store.stale ? nil : store.playing, next = store.data?.next, now = store.tick
        VStack(spacing: 0) {
            if live != nil || next != nil {
                HStack {
                    Logo(tri: "HOU", size: 48)
                    Text(live.map { "\($0.a.score)–\($0.b.score)" } ?? When.text(next!.utc, "HH:mm")).type(34, .black).fixedSize().frame(maxWidth: .infinity)
                    Logo(tri: live?.b.tri ?? next!.opp, size: 48)
                }
                .padding(.horizontal, 18).frame(height: 84)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(live?.moment(now) ?? next.map { When.countdown(to: $0.utc, now) } ?? "No games scheduled").type(17, .heavy)
                Text(live.map { store.top.map { [$0.0, $0.1.components(separatedBy: ", ")[0]].filter { !$0.isEmpty }.joined(separator: ", ") } ?? $0.margin } ?? next.map { "\($0.arena), \($0.arenaCity)" } ?? "").type(13, .semibold)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 12)
            .foregroundStyle(Color.cream).background(Color.team)
            HStack {
                Button("Open Tipoff") { openWindow(id: "main"); NSApp.activate() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .padding(12)
        }
        .frame(width: 300).foregroundStyle(Color.ink).background(Color.cream).environment(\.colorScheme, .light)
    }
}

/// A heads-up at 20:00 for a game later that night, and one 30 minutes before every game.
enum Reminder {
    struct Plan: Equatable { let id: String, at: Date, title: String, body: String, silent: Bool }

    static func plan(_ games: [Rockets.Game], _ name: (String) -> String, _ now: Date, _ zone: TimeZone = .current) -> [Plan] {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        return games.filter { !$0.final && $0.utc > now }.prefix(10).flatMap { game -> [Plan] in
            let time = When.text(game.utc, "HH:mm", zone), them = name(game.opp)
            // a game before 08:00 belongs to the evening before
            let evening = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: game.utc.addingTimeInterval(-8 * 3600))!
            let soon = game.utc.addingTimeInterval(-1800), hour = calendar.component(.hour, from: soon)
            return [
                evening < soon ? Plan(id: game.id + "-evening", at: evening, title: "Rockets play the \(them) tonight", body: "Tip-off at \(time) your time", silent: false) : nil,
                Plan(id: game.id + "-soon", at: soon, title: "Rockets and \(them) tip off in 30 min", body: "\(game.arena), \(game.arenaCity). \(time) your time", silent: hour >= 23 || hour < 8),
            ].compactMap { $0 }.filter { $0.at > now }
        }
    }

    /// macOS allows an app a limited number of reminders, can go on counting old ones, and drops the one added first when
    /// there are too many. So nothing is added again without need, and the soonest goes last.
    static func schedule(_ plans: [Plan]) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        let waiting = await center.pendingNotificationRequests()
        let old = Set(waiting.map(\.identifier)).subtracting(plans.map(\.id))
        if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: Array(old)) }
        let unchanged = { (p: Plan) in
            waiting.contains { $0.identifier == p.id && $0.content.title == p.title && $0.content.body == p.body && ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() == p.at }
        }
        for p in plans.sorted(by: { $0.at > $1.at }).drop(while: unchanged) {
            let c = UNMutableNotificationContent(); c.title = p.title; c.body = p.body; c.sound = p.silent ? nil : .default
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}

/// Shows reminders even while Tipoff is the app in front.
final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { UNUserNotificationCenter.current().delegate = self }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}
