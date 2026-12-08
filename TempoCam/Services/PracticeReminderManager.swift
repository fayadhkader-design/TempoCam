import Foundation
import UserNotifications

/// Local-only smart daily practice reminder that skips today automatically once a session is logged.
enum PracticeReminderManager {
    static let reminderPrefix = "com.fayadhkader.tempocam.daily-reminder."
    static let scheduledWindowDays = 7
    static let defaultHour = 20 // 8:00 PM
    static let defaultMinute = 0

    static var allNotificationIDs: [String] {
        (0..<scheduledWindowDays).map { "\(reminderPrefix)\($0)" }
    }

    /// Computes the next reminder date, advancing to tomorrow if the user already practiced today or the time passed.
    static func nextReminderDate(
        hour: Int,
        minute: Int,
        practicedToday: Bool,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Date {
        let clampedHour = min(max(0, hour), 23)
        let clampedMinute = min(max(0, minute), 59)

        var comps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        comps.hour = clampedHour
        comps.minute = clampedMinute
        comps.second = 0

        let todayTarget = calendar.date(from: comps) ?? referenceDate
        if practicedToday || todayTarget <= referenceDate {
            return calendar.date(byAdding: .day, value: 1, to: todayTarget) ?? todayTarget.addingTimeInterval(86_400)
        }
        return todayTarget
    }

    static func reminderBody(streakDays: Int, activePieceTitle: String?) -> String {
        let cleanTitle = activePieceTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if streakDays >= 2 {
            if !cleanTitle.isEmpty {
                return "Keep your \(streakDays)-day streak going on \(cleanTitle)."
            }
            return "Keep your \(streakDays)-day practice streak going."
        }
        if !cleanTitle.isEmpty {
            return "Ready for a quick run-through on \(cleanTitle)?"
        }
        return "Ready for a quick practice session?"
    }

    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: allNotificationIDs)
    }

    /// Schedules a rolling 7-day window starting from `nextReminderDate` so practiced days are skipped cleanly.
    static func syncReminderSchedule(
        enabled: Bool,
        hour: Int,
        minute: Int,
        practicedToday: Bool,
        streakDays: Int,
        activePieceTitle: String?,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allNotificationIDs)
        guard enabled else { return }

        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional else { return }

        let firstDate = nextReminderDate(
            hour: hour,
            minute: minute,
            practicedToday: practicedToday,
            referenceDate: referenceDate,
            calendar: calendar
        )

        for offset in 0..<scheduledWindowDays {
            guard let fireDate = calendar.date(byAdding: .day, value: offset, to: firstDate) else { continue }
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)

            let content = UNMutableNotificationContent()
            content.title = "TempoCam"
            content.body = reminderBody(streakDays: streakDays, activePieceTitle: activePieceTitle)
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(
                identifier: "\(reminderPrefix)\(offset)",
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
    }
}
