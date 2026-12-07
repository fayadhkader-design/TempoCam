import Foundation
import XCTest
@testable import TempoCam

final class WidgetSnapshotStoreTests: XCTestCase {
    func testNormalizedLevelsPadsClampsAndTruncates() {
        let padded = TempoWidgetSnapshot.normalizedLevels([-2, 1, 9], count: 6)
        XCTAssertEqual(padded, [0, 0, 0, 0, 1, 4])

        let truncated = TempoWidgetSnapshot.normalizedLevels([1, 2, 3, 4, 0, 2], count: 4)
        XCTAssertEqual(truncated, [3, 4, 0, 2])
    }

    func testFormattedTotalDurationFormatting() {
        let shortSnap = TempoWidgetSnapshot(
            currentStreakDays: 1,
            totalActiveMinutes: 45,
            activeMinutesToday: 45,
            activePieceTitle: "Neon",
            activePieceDay: 1,
            heatmapLevels: [2]
        )
        XCTAssertEqual(shortSnap.formattedTotalDuration, "45m")

        let mediumSnap = TempoWidgetSnapshot(
            currentStreakDays: 4,
            totalActiveMinutes: 90,
            activeMinutesToday: 20,
            activePieceTitle: "Neon",
            activePieceDay: 4,
            heatmapLevels: [1, 2, 3, 2]
        )
        XCTAssertEqual(mediumSnap.formattedTotalDuration, "1.5h")

        let longSnap = TempoWidgetSnapshot(
            currentStreakDays: 30,
            totalActiveMinutes: 720,
            activeMinutesToday: 30,
            activePieceTitle: "Neon",
            activePieceDay: 30,
            heatmapLevels: [4]
        )
        XCTAssertEqual(longSnap.formattedTotalDuration, "12h")
    }

    func testSaveAndLoadRoundTrip() throws {
        let suiteName = "com.fayadhkader.tempocam.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fixedDate = Date(timeIntervalSince1970: 1_765_000_000)
        let original = TempoWidgetSnapshot(
            currentStreakDays: 7,
            totalActiveMinutes: 210,
            activeMinutesToday: 28,
            activePieceTitle: "River Flows in You",
            activePieceDay: 12,
            heatmapLevels: [0, 1, 2, 3, 4, 2, 3],
            updatedAt: fixedDate
        )

        WidgetSnapshotStore.save(original, defaults: defaults, reloadTimelines: false)
        let loaded = WidgetSnapshotStore.load(defaults: defaults)

        XCTAssertEqual(loaded, original)
        XCTAssertEqual(loaded?.heatmapLevels.count, TempoWidgetConstants.totalHeatmapDays)
        XCTAssertEqual(loaded?.trailingLevels(days: 7), [0, 1, 2, 3, 4, 2, 3])
    }
}
