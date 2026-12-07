import AVFoundation
import CoreImage
import Foundation
import Photos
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

/// Custom AVVideoCompositionInstruction carrying track IDs, orientation transforms, layout, and cached HUD image.
private final class SplitReelInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing: Bool = false
    let containsTweening: Bool = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    let firstTrackID: CMPersistentTrackID
    let latestTrackID: CMPersistentTrackID
    let firstPreferredTransform: CGAffineTransform
    let latestPreferredTransform: CGAffineTransform
    let layout: ReelLayoutStyle
    let renderSize: CGSize
    let overlayImage: CIImage?

    init(
        timeRange: CMTimeRange,
        firstTrackID: CMPersistentTrackID,
        latestTrackID: CMPersistentTrackID,
        firstPreferredTransform: CGAffineTransform,
        latestPreferredTransform: CGAffineTransform,
        layout: ReelLayoutStyle,
        renderSize: CGSize,
        overlayImage: CIImage?
    ) {
        self.timeRange = timeRange
        self.firstTrackID = firstTrackID
        self.latestTrackID = latestTrackID
        self.firstPreferredTransform = firstPreferredTransform
        self.latestPreferredTransform = latestPreferredTransform
        self.layout = layout
        self.renderSize = renderSize
        self.overlayImage = overlayImage
        self.requiredSourceTrackIDs = [NSNumber(value: firstTrackID), NSNumber(value: latestTrackID)]
        super.init()
    }
}

/// Crash-proof CoreImage compositor rendering side-by-side or stacked video frames plus pre-rendered Studio HUD.
final class SplitReelVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let renderQueue = DispatchQueue(label: "com.fayadhkader.tempocam.reelcompositor", qos: .userInitiated)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA]]
    }

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        renderQueue.async { [weak self] in
            guard let self else {
                request.finishCancelledRequest()
                return
            }
            guard let instruction = request.videoCompositionInstruction as? SplitReelInstruction,
                  let outputBuffer = request.renderContext.newPixelBuffer() else {
                request.finish(with: SplitReelExportError.exportFailed("Invalid compositor instruction"))
                return
            }

            let canvasRect = CGRect(origin: .zero, size: instruction.renderSize)
            var composite = CIImage(color: CIColor.black).cropped(to: canvasRect)

            let uiSlots = SplitReelExporter.slotRects(for: instruction.layout, canvasSize: instruction.renderSize)
            // CoreImage uses bottom-left origin; flip top/bottom Y slots cleanly
            let ciFirstSlot = Self.flipRectY(uiSlots.first, canvasHeight: instruction.renderSize.height)
            let ciLatestSlot = Self.flipRectY(uiSlots.latest, canvasHeight: instruction.renderSize.height)

            if let bufA = request.sourceFrame(byTrackID: instruction.firstTrackID) {
                let fittedA = Self.fitBuffer(
                    bufA,
                    preferredTransform: instruction.firstPreferredTransform,
                    into: ciFirstSlot
                )
                composite = fittedA.composited(over: composite)
            }

            if let bufB = request.sourceFrame(byTrackID: instruction.latestTrackID) {
                let fittedB = Self.fitBuffer(
                    bufB,
                    preferredTransform: instruction.latestPreferredTransform,
                    into: ciLatestSlot
                )
                composite = fittedB.composited(over: composite)
            }

            if let overlay = instruction.overlayImage {
                composite = overlay.composited(over: composite)
            }

            self.ciContext.render(composite, to: outputBuffer, bounds: canvasRect, colorSpace: CGColorSpaceCreateDeviceRGB())
            request.finish(withComposedVideoFrame: outputBuffer)
        }
    }

    private static func flipRectY(_ rect: CGRect, canvasHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: canvasHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private static func fitBuffer(
        _ pixelBuffer: CVPixelBuffer,
        preferredTransform: CGAffineTransform,
        into targetSlot: CGRect
    ) -> CIImage {
        var image = CIImage(cvPixelBuffer: pixelBuffer)

        // Apply orientation if rotated (convert UIKit preferredTransform into CI space cleanly)
        if preferredTransform != .identity {
            let angle = atan2(preferredTransform.b, preferredTransform.a)
            if abs(angle) > 0.01 {
                image = image.transformed(by: CGAffineTransform(rotationAngle: -angle))
            }
        }

        // Normalize origin to (0, 0)
        let ext = image.extent
        image = image.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))

        let srcW = max(1, image.extent.width)
        let srcH = max(1, image.extent.height)
        let scale = max(targetSlot.width / srcW, targetSlot.height / srcH)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let tx = targetSlot.minX + (targetSlot.width - scaled.extent.width) / 2.0
        let ty = targetSlot.minY + (targetSlot.height - scaled.extent.height) / 2.0
        return scaled
            .transformed(by: CGAffineTransform(translationX: tx, y: ty))
            .cropped(to: targetSlot)
    }
}

enum SplitReelExporter {
    static let renderSize = CGSize(width: 1080, height: 1920)

    /// Computes normalized top-left-origin slot rectangles inside a 1080x1920 9:16 frame.
    static func slotRects(for layout: ReelLayoutStyle, canvasSize: CGSize = renderSize) -> (first: CGRect, latest: CGRect) {
        switch layout {
        case .sideBySide, .montage:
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
        let minDur = CMTimeMinimum(firstDuration, latestDuration)
        let targetDuration = CMTimeMinimum(minDur, maxDuration)
        let timeRange = CMTimeRange(start: .zero, duration: max(targetDuration, CMTime(seconds: 1, preferredTimescale: 600)))

        let composition = AVMutableComposition()
        guard let compVideoA = composition.addMutableTrack(withMediaType: .video, preferredTrackID: 1),
              let compVideoB = composition.addMutableTrack(withMediaType: .video, preferredTrackID: 2) else {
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

        let prefA = try await firstVideo.load(.preferredTransform)
        let prefB = try await latestVideo.load(.preferredTransform)
        let overlayCIImage = await renderOverlayImage(config: config)

        let instruction = SplitReelInstruction(
            timeRange: timeRange,
            firstTrackID: compVideoA.trackID,
            latestTrackID: compVideoB.trackID,
            firstPreferredTransform: prefA,
            latestPreferredTransform: prefB,
            layout: config.layout,
            renderSize: renderSize,
            overlayImage: overlayCIImage
        )

        let videoComp = AVMutableVideoComposition()
        videoComp.customVideoCompositorClass = SplitReelVideoCompositor.self
        videoComp.renderSize = renderSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 30)
        videoComp.instructions = [instruction]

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

    @MainActor
    private static func renderOverlayImage(config: SplitReelConfig) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let uiImage = renderer.image { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()

            // Top & bottom subtle editorial legibility scrims
            if let topGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.black.withAlphaComponent(0.72).cgColor, UIColor.clear.cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(topGrad, start: .zero, end: CGPoint(x: 0, y: 340), options: [])
            }

            if let botGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.76).cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(
                    botGrad,
                    start: CGPoint(x: 0, y: renderSize.height - 320),
                    end: CGPoint(x: 0, y: renderSize.height),
                    options: []
                )
            }

            // Crisp 2px split divider
            cg.setFillColor(UIColor.white.withAlphaComponent(0.28).cgColor)
            switch config.layout {
            case .sideBySide, .montage:
                cg.fill(CGRect(x: renderSize.width / 2 - 1, y: 0, width: 2, height: renderSize.height))
            case .topBottom:
                cg.fill(CGRect(x: 0, y: renderSize.height / 2 - 1, width: renderSize.width, height: 2))
            }

            // Piece title & Day 1 -> Day N telemetry
            let centerStyle = NSMutableParagraphStyle()
            centerStyle.alignment = .center

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
                .paragraphStyle: centerStyle,
            ]
            NSString(string: config.pieceTitle).draw(
                in: CGRect(x: 64, y: 112, width: renderSize.width - 128, height: 60),
                withAttributes: titleAttrs
            )

            let subText = "Day \(config.firstDayNumber) (\(config.firstBPM) BPM) → Day \(config.latestDayNumber) (\(config.latestBPM) BPM)  ·  \(config.totalActiveHoursText) active"
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 27, weight: .medium),
                .foregroundColor: UIColor(white: 0.82, alpha: 1),
                .paragraphStyle: centerStyle,
            ]
            NSString(string: subText).draw(
                in: CGRect(x: 56, y: 176, width: renderSize.width - 112, height: 42),
                withAttributes: subAttrs
            )

            // Day badges per pane
            let firstLabel = "Day \(config.firstDayNumber) · \(config.firstBPM) BPM"
            let latestLabel = "Day \(config.latestDayNumber) · \(config.latestBPM) BPM"
            switch config.layout {
            case .sideBySide, .montage:
                drawPill(text: firstLabel, rect: CGRect(x: 42, y: renderSize.height - 210, width: 310, height: 56), in: cg)
                drawPill(text: latestLabel, rect: CGRect(x: renderSize.width / 2 + 42, y: renderSize.height - 210, width: 326, height: 56), in: cg)
            case .topBottom:
                drawPill(text: firstLabel, rect: CGRect(x: 48, y: renderSize.height / 2 - 96, width: 310, height: 56), in: cg)
                drawPill(text: latestLabel, rect: CGRect(x: 48, y: renderSize.height - 210, width: 326, height: 56), in: cg)
            }

            if config.includeWatermark {
                let rightStyle = NSMutableParagraphStyle()
                rightStyle.alignment = .right
                let wmAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.76),
                    .paragraphStyle: rightStyle,
                ]
                NSString(string: "TempoCam").draw(
                    in: CGRect(x: renderSize.width - 290, y: renderSize.height - 104, width: 230, height: 38),
                    withAttributes: wmAttrs
                )
            }
        }

        guard let cgImage = uiImage.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
    }

    @MainActor
    private static func drawPill(text: String, rect: CGRect, in cg: CGContext) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
        cg.setFillColor(UIColor.black.withAlphaComponent(0.62).cgColor)
        cg.addPath(path.cgPath)
        cg.fillPath()

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 25, weight: .semibold),
            .foregroundColor: UIColor(white: 0.96, alpha: 1),
            .paragraphStyle: style,
        ]
        NSString(string: text).draw(
            in: CGRect(x: rect.minX + 12, y: rect.minY + 13, width: rect.width - 24, height: 32),
            withAttributes: attrs
        )
    }
}
