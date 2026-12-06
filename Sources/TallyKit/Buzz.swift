import Foundation
@preconcurrency import UserNotifications

/// THE READY BUZZ WHEN THE APP IS NOT ON SCREEN (his ask, 2026-10-11). The
/// battery buzzes the phone as it reaches the target, but only while the app is
/// open; in a pocket nothing ran. Now a local notification is scheduled for the
/// moment the battery will get there (`readyAt`), replaced whenever the rest,
/// the weight or the target changes, and withdrawn when a set starts or the day
/// ends. One id, so there is only ever one waiting.
///
/// Asked for permission the first time a rest is scheduled. Shown only when
/// the app is in the background: in front, the battery's own buzz says it.
extension Store {
    nonisolated static let buzzID = "tally.ready"
    /// He said "not now" in the tour: never ask on our own. Info > guide asks.
    nonisolated static let buzzDeclinedKey = "buzz.declined"

    /// ASK FOR THE BUZZ, from the tour or the guide. Clears a "not now".
    public static func askForBuzz(_ done: @escaping @Sendable (Bool) -> Void = { _ in }) {
        UserDefaults.standard.set(false, forKey: buzzDeclinedKey)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            done(granted)
        }
    }

    public static func declineBuzz() {
        UserDefaults.standard.set(true, forKey: buzzDeclinedKey)
    }

    static func buzz(at date: Date?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [buzzID])
        guard let date, date.timeIntervalSinceNow > 1,
              !UserDefaults.standard.bool(forKey: buzzDeclinedKey) else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Ready"
            content.body = "The battery is at your target."
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            center.add(UNNotificationRequest(identifier: buzzID, content: content, trigger: trigger))
        }
    }
}
