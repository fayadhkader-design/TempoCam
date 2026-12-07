import AVFoundation
import XCTest
@testable import TempoCam

final class MontageReelExporterTests: XCTestCase {
    func testPlannedDurationRespectsClipLimitAndSliceBounds() {
        XCTAssertEqual(MontageReelExporter.plannedDuration(clipCount: 0), 0, accuracy: 0.001)
        XCTAssertEqual(MontageReelExporter.plannedDuration(clipCount: 5, secondsPerClip: 2.2), 11.0, accuracy: 0.001)
        // Capped at maxClips (15)
        XCTAssertEqual(MontageReelExporter.plannedDuration(clipCount: 30, secondsPerClip: 2.0), 30.0, accuracy: 0.001)
        // Clamped slice length (1.0...4.0)
        XCTAssertEqual(MontageReelExporter.plannedDuration(clipCount: 3, secondsPerClip: 0.2), 3.0, accuracy: 0.001)
        XCTAssertEqual(MontageReelExporter.plannedDuration(clipCount: 3, secondsPerClip: 9.0), 12.0, accuracy: 0.001)
    }

    func testEndToEndMontageExportProducesMultiClip1080x1920MP4() async throws {
        let clipA = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: "Golden Hour",
            dayNumber: 1,
            bpm: 78,
            reportedDuration: 3
        )
        let clipB = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: false,
            pieceTitle: "Golden Hour",
            dayNumber: 10,
            bpm: 94,
            reportedDuration: 3
        )

        guard case let .cleanTake(pathA, _)? = clipA,
              case let .cleanTake(pathB, _)? = clipB else {
            XCTFail("Failed to synthesize test clips")
            return
        }

        let urlA = AppConstants.Storage.takesDirectory.appendingPathComponent(pathA)
        let urlB = AppConstants.Storage.takesDirectory.appendingPathComponent(pathB)

        let config = MontageReelConfig(
            pieceTitle: "Golden Hour",
            segments: [
                MontageSegmentInput(clipURL: urlA, dayNumber: 1, bpm: 78),
                MontageSegmentInput(clipURL: urlB, dayNumber: 10, bpm: 94),
            ],
            secondsPerClip: 1.5,
            totalActiveHoursText: "2.1h",
            includeWatermark: true
        )

        let exportedURL = try await MontageReelExporter.exportMontage(config: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))

        let asset = AVURLAsset(url: exportedURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let renderSize = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(renderSize, MontageReelExporter.renderSize)

        let duration = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(duration, 2.0)

        try? FileManager.default.removeItem(at: urlA)
        try? FileManager.default.removeItem(at: urlB)
        try? FileManager.default.removeItem(at: exportedURL)
    }
}
