import AVFoundation
import XCTest
@testable import TempoCam

final class SplitReelExporterTests: XCTestCase {
    func testSideBySideAndStackedSlotGeometry() {
        let side = SplitReelExporter.slotRects(for: .sideBySide)
        XCTAssertEqual(side.first, CGRect(x: 0, y: 0, width: 540, height: 1920))
        XCTAssertEqual(side.latest, CGRect(x: 540, y: 0, width: 540, height: 1920))

        let stacked = SplitReelExporter.slotRects(for: .topBottom)
        XCTAssertEqual(stacked.first, CGRect(x: 0, y: 0, width: 1080, height: 960))
        XCTAssertEqual(stacked.latest, CGRect(x: 0, y: 960, width: 1080, height: 960))
    }

    func testEndToEndSplitReelExportProducesPlayableMP4() async throws {
        let clipA = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: "Test Piece",
            dayNumber: 1,
            bpm: 74,
            reportedDuration: 4
        )
        let clipB = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: "Test Piece",
            dayNumber: 14,
            bpm: 108,
            reportedDuration: 4
        )

        guard case let .cleanTake(pathA, _)? = clipA,
              case let .cleanTake(pathB, _)? = clipB else {
            XCTFail("Failed to synthesize test clips")
            return
        }

        let urlA = AppConstants.Storage.takesDirectory.appendingPathComponent(pathA)
        let urlB = AppConstants.Storage.takesDirectory.appendingPathComponent(pathB)

        let config = SplitReelConfig(
            pieceTitle: "Neon (Acoustic Intro)",
            instrumentName: "Guitar",
            layout: .sideBySide,
            firstClipURL: urlA,
            firstDayNumber: 1,
            firstBPM: 74,
            latestClipURL: urlB,
            latestDayNumber: 14,
            latestBPM: 108,
            totalActiveHoursText: "4.2h",
            includeWatermark: true
        )

        let exportedURL = try await SplitReelExporter.exportReel(config: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))

        let asset = AVURLAsset(url: exportedURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let renderSize = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(renderSize, CGSize(width: 1080, height: 1920))

        try? FileManager.default.removeItem(at: urlA)
        try? FileManager.default.removeItem(at: urlB)
        try? FileManager.default.removeItem(at: exportedURL)
    }
}
