import Foundation
import XCTest
@testable import TempoCam

final class PracticeReminderTests: XCTestCase {
    func testNextReminderDateFiresTodayBeforeCutoffWhenNotPracticed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 14, minute: 30))!
        let next = PracticeReminderManager.nextReminderDate(
            hour: 20,
            minute: 0,
            practicedToday: false,
            referenceDate: now,
            calendar: calendar
        )
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        XCTAssertEqual(comps.day, 7)
        XCTAssertEqual(comps.hour, 20)
        XCTAssertEqual(comps.minute, 0)
    }

    func testNextReminderDateSkipsTodayWhenAlreadyPracticed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10, minute: 0))!
        let next = PracticeReminderManager.nextReminderDate(
            hour: 20,
            minute: 15,
            practicedToday: true,
            referenceDate: now,
            calendar: calendar
        )
        let comps = calendar.dateComponents([.day, .hour, .minute], from: next)
        XCTAssertEqual(comps.day, 8)
        XCTAssertEqual(comps.hour, 20)
        XCTAssertEqual(comps.minute, 15)
    }

    func testNextReminderDateAdvancesToTomorrowAfterCutoff() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 21, minute: 5))!
        let next = PracticeReminderManager.nextReminderDate(
            hour: 20,
            minute: 0,
            practicedToday: false,
            referenceDate: now,
            calendar: calendar
        )
        let comps = calendar.dateComponents([.day, .hour, .minute], from: next)
        XCTAssertEqual(comps.day, 8)
        XCTAssertEqual(comps.hour, 20)
        XCTAssertEqual(comps.minute, 0)
    }

    func testReminderCopyVariants() {
        XCTAssertEqual(
            PracticeReminderManager.reminderBody(streakDays: 5, activePieceTitle: "Neon"),
            "Keep your 5-day streak going on Neon."
        )
        XCTAssertEqual(
            PracticeReminderManager.reminderBody(streakDays: 3, activePieceTitle: nil),
            "Keep your 3-day practice streak going."
        )
        XCTAssertEqual(
            PracticeReminderManager.reminderBody(streakDays: 1, activePieceTitle: "Vienna"),
            "Ready for a quick run-through on Vienna?"
        )
        XCTAssertEqual(
            PracticeReminderManager.reminderBody(streakDays: 0, activePieceTitle: "  "),
            "Ready for a quick practice session?"
        )
    }
}
