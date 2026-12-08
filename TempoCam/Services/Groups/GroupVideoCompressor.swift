import AVFoundation
import Foundation

/// Compresses shared group clips into fast-uploading, network-optimized MP4s before CloudKit CKAsset upload.
enum GroupVideoCompressor {
    static let passthroughByteThreshold: Int64 = 2_500_000 // ~2.5 MB
    static let maxUploadDurationSeconds: Double = 60.0

    struct Result: Sendable {
        let uploadURL: URL
        let isTemporaryFile: Bool
    }

    static func fileSizeBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    static func compressForUpload(sourceURL: URL) async -> Result {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            return Result(uploadURL: sourceURL, isTemporaryFile: false)
        }

        let sourceSize = fileSizeBytes(at: sourceURL)
        let asset = AVURLAsset(url: sourceURL)
        let duration = (try? await asset.load(.duration)) ?? .zero

        // Skip re-encoding if clip is already compact and under duration cap
        if sourceSize > 0 && sourceSize <= passthroughByteThreshold && duration.seconds <= maxUploadDurationSeconds {
            return Result(uploadURL: sourceURL, isTemporaryFile: false)
        }

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            return Result(uploadURL: sourceURL, isTemporaryFile: false)
        }

        let tempURL = AppConstants.Storage.exportsDirectory
            .appendingPathComponent("group-upload-\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: tempURL.path) {
            try? FileManager.default.removeItem(at: tempURL)
        }

        exportSession.shouldOptimizeForNetworkUse = true
        if duration.seconds > maxUploadDurationSeconds {
            let capped = CMTime(seconds: maxUploadDurationSeconds, preferredTimescale: 600)
            exportSession.timeRange = CMTimeRange(start: .zero, duration: capped)
        }

        do {
            try await exportSession.export(to: tempURL, as: .mp4)
            let compressedSize = fileSizeBytes(at: tempURL)
            if compressedSize > 0 && (sourceSize == 0 || compressedSize < sourceSize) {
                return Result(uploadURL: tempURL, isTemporaryFile: true)
            }
            try? FileManager.default.removeItem(at: tempURL)
            return Result(uploadURL: sourceURL, isTemporaryFile: false)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return Result(uploadURL: sourceURL, isTemporaryFile: false)
        }
    }
}
