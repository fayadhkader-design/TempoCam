import Foundation
import XCTest
@testable import TempoCam

final class MediaStorageManagerTests: XCTestCase {
    func testDirectorySizeAndStaleExportPruningAndClearing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TempoCamStorageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date.now
        let staleURL = tempDir.appendingPathComponent("old-export.mp4")
        let freshURL = tempDir.appendingPathComponent("fresh-export.mp4")

        try Data(repeating: 0xAA, count: 4096).write(to: staleURL)
        try Data(repeating: 0xBB, count: 2048).write(to: freshURL)

        let oldDate = now.addingTimeInterval(-36 * 3600) // 36 hours ago
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: staleURL.path)

        XCTAssertEqual(MediaStorageManager.directorySizeBytes(at: tempDir), 6144)

        let pruned = MediaStorageManager.pruneStaleExports(in: tempDir, olderThanHours: 24, referenceDate: now)
        XCTAssertEqual(pruned, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshURL.path))
        XCTAssertEqual(MediaStorageManager.directorySizeBytes(at: tempDir), 2048)

        let reclaimed = MediaStorageManager.clearExports(in: tempDir)
        XCTAssertEqual(reclaimed, 2048)
        XCTAssertEqual(MediaStorageManager.directorySizeBytes(at: tempDir), 0)
    }
}
