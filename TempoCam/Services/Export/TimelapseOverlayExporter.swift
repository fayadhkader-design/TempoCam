import AVFoundation
import CoreImage
import Foundation
import UIKit

struct TimelapseExportConfig: Sendable {
    let sourceVideoURL: URL
    let pieceTitle: String
    let dayNumber: Int
    let activeSeconds: TimeInterval
    let streakDays: Int
    let includeWatermark: Bool
}

private final class SingleVideoHUDInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing: Bool = false
    let containsTweening: Bool = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    let trackID: CMPersistentTrackID
    let preferredTransform: CGAffineTransform
    let renderSize: CGSize
    let overlayImage: CIImage?

    init(
        timeRange: CMTimeRange,
        trackID: CMPersistentTrackID,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize,
        overlayImage: CIImage?
    ) {
        self.timeRange = timeRange
        self.trackID = trackID
        self.preferredTransform = preferredTransform
        self.renderSize = renderSize
        self.overlayImage = overlayImage
        self.requiredSourceTrackIDs = [NSNumber(value: trackID)]
        super.init()
    }
}

/// Crash-proof CoreImage compositor burning a minimal Latent-style studio clock & title HUD onto a timelapse.
final class TimelapseHUDVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let renderQueue = DispatchQueue(label: "com.fayadhkader.tempocam.timelapsehud", qos: .userInitiated)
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
            guard let instruction = request.videoCompositionInstruction as? SingleVideoHUDInstruction,
                  let outputBuffer = request.renderContext.newPixelBuffer() else {
                request.finish(with: SplitReelExportError.exportFailed("Invalid timelapse compositor instruction"))
                return
            }

            let canvasRect = CGRect(origin: .zero, size: instruction.renderSize)
            var composite = CIImage(color: CIColor.black).cropped(to: canvasRect)

            if let srcBuf = request.sourceFrame(byTrackID: instruction.trackID) {
                var img = CIImage(cvPixelBuffer: srcBuf)
                if instruction.preferredTransform != .identity {
                    let angle = atan2(instruction.preferredTransform.b, instruction.preferredTransform.a)
                    if abs(angle) > 0.01 {
                        img = img.transformed(by: CGAffineTransform(rotationAngle: -angle))
                    }
                }
                let ext = img.extent
                img = img.transformed(by: CGAffineTransform(translationX: -ext.minX, y: -ext.minY))
                let scale = max(canvasRect.width / max(1, img.extent.width), canvasRect.height / max(1, img.extent.height))
                let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let tx = (canvasRect.width - scaled.extent.width) / 2.0
                let ty = (canvasRect.height - scaled.extent.height) / 2.0
                composite = scaled.transformed(by: CGAffineTransform(translationX: tx, y: ty))
                    .cropped(to: canvasRect)
                    .composited(over: composite)
            }

            if let overlay = instruction.overlayImage {
                composite = overlay.composited(over: composite)
            }

            self.ciContext.render(composite, to: outputBuffer, bounds: canvasRect, colorSpace: CGColorSpaceCreateDeviceRGB())
            request.finish(withComposedVideoFrame: outputBuffer)
        }
    }
}

enum TimelapseOverlayExporter {
    static let renderSize = CGSize(width: 1080, height: 1920)

    static func exportWithHUD(config: TimelapseExportConfig) async throws -> URL {
        let asset = AVURLAsset(url: config.sourceVideoURL)
        guard let srcVideo = try await asset.loadTracks(withMediaType: .video).first else {
            throw SplitReelExportError.missingVideoTrack
        }

        let assetDuration = try await asset.load(.duration)
        let trackRange = try await srcVideo.load(.timeRange)
        let clampedDuration = CMTimeMinimum(assetDuration, trackRange.duration)
        let srcRange = CMTimeRange(start: trackRange.start, duration: clampedDuration)

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else {
            throw SplitReelExportError.missingVideoTrack
        }
        try compVideo.insertTimeRange(srcRange, of: srcVideo, at: .zero)

        if let srcAudio = try? await asset.loadTracks(withMediaType: .audio).first,
           let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? compAudio.insertTimeRange(srcRange, of: srcAudio, at: .zero)
        }

        let prefTransform = try await srcVideo.load(.preferredTransform)
        let overlayCI = await renderOverlay(config: config)

        let instruction = SingleVideoHUDInstruction(
            timeRange: compVideo.timeRange,
            trackID: compVideo.trackID,
            preferredTransform: prefTransform,
            renderSize: renderSize,
            overlayImage: overlayCI
        )

        let videoComp = AVMutableVideoComposition()
        videoComp.customVideoCompositorClass = TimelapseHUDVideoCompositor.self
        videoComp.renderSize = renderSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 30)
        videoComp.instructions = [instruction]

        let outURL = AppConstants.Storage.exportsDirectory.appendingPathComponent("timelapse-hud-\(UUID().uuidString).mp4")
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

    @MainActor
    private static func renderOverlay(config: TimelapseExportConfig) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()

            // Quiet bottom gradient scrim for effortless text legibility
            if let botGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.76).cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(
                    botGrad,
                    start: CGPoint(x: 0, y: renderSize.height - 420),
                    end: CGPoint(x: 0, y: renderSize.height),
                    options: []
                )
            }

            // Top-left minimal Latent-style active time pill
            let clockText = PracticeStatsCalculator.formatClock(config.activeSeconds)
            let pillRect = CGRect(x: 56, y: 112, width: 280, height: 64)
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: 32)
            cg.setFillColor(UIColor.black.withAlphaComponent(0.56).cgColor)
            cg.addPath(pillPath.cgPath)
            cg.fillPath()

            // Studio Vermilion REC tally dot
            cg.setFillColor(UIColor(red: 0.941, green: 0.322, blue: 0.243, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: pillRect.minX + 24, y: pillRect.midY - 8, width: 16, height: 16))

            let clockAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 32, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
            ]
            NSString(string: clockText).draw(
                in: CGRect(x: pillRect.minX + 54, y: pillRect.minY + 13, width: 210, height: 40),
                withAttributes: clockAttrs
            )

            // Bottom editorial caption (Piece title + Day + Streak)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
            ]
            NSString(string: config.pieceTitle).draw(
                in: CGRect(x: 56, y: renderSize.height - 224, width: renderSize.width - 112, height: 54),
                withAttributes: titleAttrs
            )

            var metaParts = ["Day \(config.dayNumber)", "\(PracticeStatsCalculator.formatDurationShort(config.activeSeconds)) practiced"]
            if config.streakDays > 0 {
                metaParts.append("\(config.streakDays)-day streak")
            }
            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 28, weight: .medium),
                .foregroundColor: UIColor(white: 0.80, alpha: 1),
            ]
            NSString(string: metaParts.joined(separator: "  ·  ")).draw(
                in: CGRect(x: 56, y: renderSize.height - 162, width: renderSize.width - 320, height: 38),
                withAttributes: metaAttrs
            )

            if config.includeWatermark {
                let right = NSMutableParagraphStyle()
                right.alignment = .right
                let wmAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.76),
                    .paragraphStyle: right,
                ]
                NSString(string: "TempoCam").draw(
                    in: CGRect(x: renderSize.width - 286, y: renderSize.height - 162, width: 230, height: 38),
                    withAttributes: wmAttrs
                )
            }
        }

        guard let cgImage = img.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
    }
}
