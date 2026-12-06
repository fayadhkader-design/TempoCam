import AVFoundation
import Foundation
import Photos
import QuartzCore
import UIKit

struct SplitReelConfig: Sendable {
    let pieceTitle: String
    let instrumentName: String
    let layout: ReelLayoutStyle
    let firstClipURL: URL
    let firstDayNumber: Int
    let firstBPM: Int
    let latestClipURL: URL
    let latestDayNumber: Int
    let latestBPM: Int
    let totalActiveHoursText: String
    let includeWatermark: Bool
}

enum SplitReelExportError: LocalizedError {
    case missingVideoTrack
    case exportSessionUnavailable
    case exportFailed(String)
    case photoLibraryDenied

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "One of the selected takes does not contain a readable video track."
        case .exportSessionUnavailable:
            return "Unable to initialize the video exporter on this device."
        case .exportFailed(let detail):
            return "Reel export failed: \(detail)"
        case .photoLibraryDenied:
            return "Allow Photos access in Settings to save reels to your library."
        }
    }
}

enum SplitReelExporter {
    static let renderSize = CGSize(width: 1080, height: 1920)

    /// Computes normalized aspect-fill transforms for placing two video tracks inside a 1080x1920 9:16 frame.
    static func slotRects(for layout: ReelLayoutStyle, canvasSize: CGSize = renderSize) -> (first: CGRect, latest: CGRect) {
        switch layout {
        case .sideBySide:
            let halfW = canvasSize.width / 2.0
            return (
                CGRect(x: 0, y: 0, width: halfW, height: canvasSize.height),
                CGRect(x: halfW, y: 0, width: halfW, height: canvasSize.height)
            )
        case .topBottom:
            let halfH = canvasSize.height / 2.0
            return (
                CGRect(x: 0, y: 0, width: canvasSize.width, height: halfH),
                CGRect(x: 0, y: halfH, width: canvasSize.width, height: halfH)
            )
        }
    }

    static func aspectFillTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        targetRect: CGRect
    ) -> CGAffineTransform {
        let transformedBounds = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let orientedSize = CGSize(width: abs(transformedBounds.width), height: abs(transformedBounds.height))
        guard orientedSize.width > 0, orientedSize.height > 0 else { return .identity }

        let scaleX = targetRect.width / orientedSize.width
        let scaleY = targetRect.height / orientedSize.height
        let scale = max(scaleX, scaleY)

        let scaledW = orientedSize.width * scale
        let scaledH = orientedSize.height * scale
        let tx = targetRect.minX + (targetRect.width - scaledW) / 2.0
        let ty = targetRect.minY + (targetRect.height - scaledH) / 2.0

        // Normalize preferredTransform origin to (0,0), scale, then translate into target slot
        let normalizeOrigin = CGAffineTransform(translationX: -transformedBounds.minX, y: -transformedBounds.minY)
        return preferredTransform
            .concatenating(normalizeOrigin)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: tx, y: ty))
    }

    /// Renders a 9:16 vertical Day 1 vs. Day N split-screen MP4 reel on-device with burnt-in Studio HUD.
    static func exportReel(config: SplitReelConfig) async throws -> URL {
        let firstAsset = AVURLAsset(url: config.firstClipURL)
        let latestAsset = AVURLAsset(url: config.latestClipURL)

        let firstVideoTracks = try await firstAsset.loadTracks(withMediaType: .video)
        let latestVideoTracks = try await latestAsset.loadTracks(withMediaType: .video)
        guard let firstVideo = firstVideoTracks.first, let latestVideo = latestVideoTracks.first else {
            throw SplitReelExportError.missingVideoTrack
        }

        let firstDuration = try await firstAsset.load(.duration)
        let latestDuration = try await latestAsset.load(.duration)
        let maxDuration = CMTime(seconds: 20.0, preferredTimescale: 600)
        let targetDuration = CMTimeMinimum(CMTimeMinimum(firstDuration, latestDuration), maxDuration)
        let timeRange = CMTimeRange(start: .zero, duration: max(targetDuration, CMTime(seconds: 1, preferredTimescale: 600)))

        let composition = AVMutableComposition()
        guard let compVideoA = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compVideoB = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw SplitReelExportError.missingVideoTrack
        }

        try compVideoA.insertTimeRange(timeRange, of: firstVideo, at: .zero)
        try compVideoB.insertTimeRange(timeRange, of: latestVideo, at: .zero)

        // Sequential audio handoff: first half plays Day 1 audio, second half plays Day N audio
        let halfDuration = CMTimeMultiplyByFloat64(timeRange.duration, multiplier: 0.5)
        if let audioA = try? await firstAsset.loadTracks(withMediaType: .audio).first,
           let compAudioA = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? compAudioA.insertTimeRange(CMTimeRange(start: .zero, duration: halfDuration), of: audioA, at: .zero)
        }
        if let audioB = try? await latestAsset.loadTracks(withMediaType: .audio).first,
           let compAudioB = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let secondRange = CMTimeRange(start: .zero, duration: CMTimeSubtract(timeRange.duration, halfDuration))
            try? compAudioB.insertTimeRange(secondRange, of: audioB, at: halfDuration)
        }

        let sizeA = try await firstVideo.load(.naturalSize)
        let prefA = try await firstVideo.load(.preferredTransform)
        let sizeB = try await latestVideo.load(.naturalSize)
        let prefB = try await latestVideo.load(.preferredTransform)

        let slots = slotRects(for: config.layout, canvasSize: renderSize)

        let layerA = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoA)
        layerA.setTransform(aspectFillTransform(naturalSize: sizeA, preferredTransform: prefA, targetRect: slots.first), at: .zero)
        layerA.setCropRectangle(slots.first, at: .zero)

        let layerB = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoB)
        layerB.setTransform(aspectFillTransform(naturalSize: sizeB, preferredTransform: prefB, targetRect: slots.latest), at: .zero)
        layerB.setCropRectangle(slots.latest, at: .zero)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = timeRange
        instruction.layerInstructions = [layerB, layerA]

        let videoComp = AVMutableVideoComposition()
        videoComp.renderSize = renderSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 30)
        videoComp.instructions = [instruction]

        // Burn-in editorial HUD via CoreAnimationTool
        let parentLayer = CALayer()
        let videoLayer = CALayer()
        parentLayer.frame = CGRect(origin: .zero, size: renderSize)
        videoLayer.frame = CGRect(origin: .zero, size: renderSize)
        parentLayer.addSublayer(videoLayer)

        let overlayLayer = buildOverlayLayer(config: config)
        parentLayer.addSublayer(overlayLayer)
        videoComp.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        let outURL = AppConstants.Storage.exportsDirectory.appendingPathComponent("reel-\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: outURL.path) {
            try? FileManager.default.removeItem(at: outURL)
        }

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw SplitReelExportError.exportSessionUnavailable
        }
        exportSession.videoComposition = videoComp

        do {
            try await exportSession.export(to: outURL, as: .mp4)
            return outURL
        } catch {
            throw SplitReelExportError.exportFailed(error.localizedDescription)
        }
    }

    static func saveToPhotoLibrary(videoURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SplitReelExportError.photoLibraryDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)
        }
    }

    private static func buildOverlayLayer(config: SplitReelConfig) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: renderSize)
        container.isGeometryFlipped = true

        // Crisp hairline split divider
        let divider = CALayer()
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.28).cgColor
        switch config.layout {
        case .sideBySide:
            divider.frame = CGRect(x: renderSize.width / 2 - 1, y: 0, width: 2, height: renderSize.height)
        case .topBottom:
            divider.frame = CGRect(x: 0, y: renderSize.height / 2 - 1, width: renderSize.width, height: 2)
        }
        container.addSublayer(divider)

        // Subtle dark gradient backdrop at top for clean legibility
        let topScrim = CAGradientLayer()
        topScrim.frame = CGRect(x: 0, y: 0, width: renderSize.width, height: 340)
        topScrim.colors = [
            UIColor.black.withAlphaComponent(0.68).cgColor,
            UIColor.clear.cgColor,
        ]
        container.addSublayer(topScrim)

        let bottomScrim = CAGradientLayer()
        bottomScrim.frame = CGRect(x: 0, y: renderSize.height - 320, width: renderSize.width, height: 320)
        bottomScrim.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.72).cgColor,
        ]
        container.addSublayer(bottomScrim)

        // Piece title header
        let titleLayer = makeTextLayer(
            text: config.pieceTitle,
            fontSize: 44,
            weight: .semibold,
            color: UIColor(white: 0.96, alpha: 1),
            alignment: .center,
            frame: CGRect(x: 64, y: 120, width: renderSize.width - 128, height: 58)
        )
        container.addSublayer(titleLayer)

        let subtitle = "Day \(config.firstDayNumber) (\(config.firstBPM) BPM) → Day \(config.latestDayNumber) (\(config.latestBPM) BPM)  ·  \(config.totalActiveHoursText) active"
        let subLayer = makeTextLayer(
            text: subtitle,
            fontSize: 27,
            weight: .medium,
            color: UIColor(white: 0.82, alpha: 1),
            alignment: .center,
            frame: CGRect(x: 64, y: 184, width: renderSize.width - 128, height: 40)
        )
        container.addSublayer(subLayer)

        // Day pill labels for each slot
        let firstLabel = "Day \(config.firstDayNumber) · \(config.firstBPM) BPM"
        let latestLabel = "Day \(config.latestDayNumber) · \(config.latestBPM) BPM"

        switch config.layout {
        case .sideBySide:
            container.addSublayer(makePillBadge(text: firstLabel, x: 42, y: renderSize.height - 210, width: 310))
            container.addSublayer(makePillBadge(text: latestLabel, x: renderSize.width / 2 + 42, y: renderSize.height - 210, width: 320))
        case .topBottom:
            container.addSublayer(makePillBadge(text: firstLabel, x: 48, y: renderSize.height / 2 - 96, width: 310))
            container.addSublayer(makePillBadge(text: latestLabel, x: 48, y: renderSize.height - 210, width: 320))
        }

        if config.includeWatermark {
            let wm = makeTextLayer(
                text: "TempoCam",
                fontSize: 26,
                weight: .semibold,
                color: UIColor.white.withAlphaComponent(0.74),
                alignment: .right,
                frame: CGRect(x: renderSize.width - 280, y: renderSize.height - 104, width: 220, height: 38)
            )
            container.addSublayer(wm)
        }

        return container
    }

    private static func makePillBadge(text: String, x: CGFloat, y: CGFloat, width: CGFloat) -> CALayer {
        let pill = CALayer()
        pill.frame = CGRect(x: x, y: y, width: width, height: 56)
        pill.backgroundColor = UIColor.black.withAlphaComponent(0.58).cgColor
        pill.cornerRadius = 28

        let label = makeTextLayer(
            text: text,
            fontSize: 26,
            weight: .semibold,
            color: UIColor(white: 0.96, alpha: 1),
            alignment: .center,
            frame: CGRect(x: 12, y: 12, width: width - 24, height: 34)
        )
        pill.addSublayer(label)
        return pill
    }

    private static func makeTextLayer(
        text: String,
        fontSize: CGFloat,
        weight: UIFont.Weight,
        color: UIColor,
        alignment: CATextLayerAlignmentMode,
        frame: CGRect
    ) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = text
        layer.font = UIFont.systemFont(ofSize: fontSize, weight: weight)
        layer.fontSize = fontSize
        layer.foregroundColor = color.cgColor
        layer.alignmentMode = alignment
        layer.contentsScale = 2.0
        layer.frame = frame
        return layer
    }
}
