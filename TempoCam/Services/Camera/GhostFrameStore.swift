import AVFoundation
import Foundation
import UIKit

enum GhostFrameStore {
    /// Extracts a clean upright reference frame from a recorded take and persists it as JPEG.
    static func extractAndSaveGhost(from videoURL: URL, pieceID: UUID) async -> String? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)

        let captureTime = CMTime(seconds: 0.5, preferredTimescale: 600)
        do {
            let result = try await generator.image(at: captureTime)
            let uiImage = UIImage(cgImage: result.image)
            guard let data = uiImage.jpegData(compressionQuality: 0.72) else { return nil }
            let filename = "ghost-\(pieceID.uuidString).jpg"
            let url = AppConstants.Storage.ghostsDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    /// Generates a crisp 9:16 thumbnail image for take rows and reel cards.
    static func extractThumbnail(from videoURL: URL, takeID: UUID) async -> String? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 854)

        let captureTime = CMTime(seconds: 0.4, preferredTimescale: 600)
        do {
            let result = try await generator.image(at: captureTime)
            let uiImage = UIImage(cgImage: result.image)
            guard let data = uiImage.jpegData(compressionQuality: 0.78) else { return nil }
            let filename = "thumb-\(takeID.uuidString).jpg"
            let url = AppConstants.Storage.takesDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    static func loadImage(at url: URL?) -> UIImage? {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
