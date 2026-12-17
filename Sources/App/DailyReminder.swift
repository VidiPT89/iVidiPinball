import Foundation
import UserNotifications

/// A local notification about the board of the day. Nothing leaves the
/// device: the system shows it from a list this hands over.
struct DailyReminder: Equatable {

    /// How many days are handed over at a time. Every visit to the app starts
    /// the list again, so someone who has stopped playing is left alone.
    static let days = 14
    private static let prefix = "daily-reminder-"

    var isEnabled: Bool
    /// Minutes after midnight.
    var minutes: Int
    var solvedToday: Bool
    var title: String
    var body: String

    /// When to remind, skipping today if its board is solved or the hour has
    /// gone by.
    func dates(from now: Date, calendar: Calendar = .current) -> [DateComponents] {
        guard isEnabled else { return [] }
        let midnight = calendar.startOfDay(for: now)
        return (0..<Self.days).compactMap { offset in
            if offset == 0, solvedToday { return nil }
            guard let day = calendar.date(byAdding: .day, value: offset, to: midnight),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60,
                                           second: 0, of: day),
                  time > now
            else { return nil }
            return calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        }
    }

    func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(
            withIdentifiers: (0..<Self.days).map { "\(Self.prefix)\($0)" })
        for (index, date) in dates(from: Date()).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(
                identifier: "\(Self.prefix)\(index)", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)))
        }
    }

    /// Whether the player has turned the app's notifications off in the
    /// system settings, which the app is never told about.
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

extension AppSettings {
    var dailyReminder: DailyReminder {
        DailyReminder(isEnabled: reminderEnabled, minutes: reminderMinutes,
                      solvedToday: puzzleRecord(PuzzleDay().id) != nil,
                      title: t("reminder.title"), body: t("reminder.body"))
    }
}
