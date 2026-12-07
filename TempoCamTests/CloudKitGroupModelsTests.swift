import XCTest
@testable import TempoCam

final class CloudKitGroupModelsTests: XCTestCase {
    func testInviteCodeGenerationAndNormalization() {
        let code = GroupInviteCode.generate()
        XCTAssertEqual(code.count, 6)
        XCTAssertTrue(GroupInviteCode.isValid(code))

        XCTAssertEqual(GroupInviteCode.normalize(" g7k-4m9 "), "G7K4M9")
        XCTAssertTrue(GroupInviteCode.isValid("g7k 4m9"))
        XCTAssertEqual(GroupInviteCode.formatted("G7K4M9"), "G7K 4M9")
        XCTAssertFalse(GroupInviteCode.isValid("ABC"))
        // Ambiguous characters (0, O, 1, I) are excluded
        XCTAssertFalse(GroupInviteCode.isValid("00OO11"))
    }

    func testMemberCheckInStreakProgression() {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 15))!
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let threeDaysAgo = cal.date(byAdding: .day, value: -3, to: today)!

        // Practiced yesterday -> increments streak
        XCTAssertEqual(
            GroupMemberDTO.nextStreak(
                currentStreak: 5,
                lastPracticedDay: GroupMemberDTO.dayStamp(for: yesterday),
                referenceDate: today,
                calendar: cal
            ),
            6
        )

        // Already practiced today -> keeps current streak
        XCTAssertEqual(
            GroupMemberDTO.nextStreak(
                currentStreak: 5,
                lastPracticedDay: GroupMemberDTO.dayStamp(for: today),
                referenceDate: today,
                calendar: cal
            ),
            5
        )

        // Missed a day -> resets to 1
        XCTAssertEqual(
            GroupMemberDTO.nextStreak(
                currentStreak: 5,
                lastPracticedDay: GroupMemberDTO.dayStamp(for: threeDaysAgo),
                referenceDate: today,
                calendar: cal
            ),
            1
        )
    }

    func testMemberInitialsFormatting() {
        let member = GroupMemberDTO(
            id: "1",
            groupID: "g1",
            memberID: "m1",
            displayName: "Maya Chen",
            lastPracticedDay: "",
            todayMinutes: 0,
            streakDays: 0,
            joinedAt: .now
        )
        XCTAssertEqual(member.initials, "MC")
    }
}
