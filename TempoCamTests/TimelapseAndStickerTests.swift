import AVFoundation
import UIKit
import XCTest
@testable import TempoCam

final class TimelapseAndStickerTests: XCTestCase {
    @MainActor
    func testStoryStickerRendersTransparent960x360PNG() throws {
        let config = StoryStickerConfig(
            pieceTitle: "Neon (Acoustic Intro)",
            dayNumber: 14,
            activeSeconds: 1694,
            streakDays: 6,
            includeWatermark: true
        )

        let image = StoryStickerRenderer.renderImage(config: config)
        XCTAssertEqual(image.size, StoryStickerRenderer.stickerSize)
        XCTAssertEqual(image.cgImage?.width, 960)
        XCTAssertEqual(image.cgImage?.height, 360)

        let url = try StoryStickerRenderer.writePNG(config: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 1024)
        // Verify PNG magic signature
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])

        try? FileManager.default.removeItem(at: url)
    }

    func testTimelapseOverlayExportProducesPlayable1080x1920MP4() async throws {
        let rawClip = await StudioCameraEngine.synthesizeSimulatorClip(
            isTimelapse: true,
            pieceTitle: "Nocturne Op. 9 No. 2",
            dayNumber: 7,
            bpm: 64,
            reportedDuration: 1200
        )

        guard case let .timelapse(path, _)? = rawClip else {
            XCTFail("Failed to synthesize simulator timelapse")
            return
        }

        let sourceURL = AppConstants.Storage.timelapsesDirectory.appendingPathComponent(path)
        let config = TimelapseExportConfig(
            sourceVideoURL: sourceURL,
            pieceTitle: "Nocturne Op. 9 No. 2",
            dayNumber: 7,
            activeSeconds: 1200,
            streakDays: 4,
            includeWatermark: false
        )

        let exportedURL = try await TimelapseOverlayExporter.exportWithHUD(config: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedURL.path))

        let asset = AVURLAsset(url: exportedURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let naturalSize = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(naturalSize, TimelapseOverlayExporter.renderSize)

        try? FileManager.default.removeItem(at: sourceURL)
        try? FileManager.default.removeItem(at: exportedURL)
    }
}
