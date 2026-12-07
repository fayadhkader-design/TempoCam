import AVFoundation
import CoreImage
import Foundation
import UIKit

struct MontageSegmentInput: Sendable {
    let clipURL: URL
    let dayNumber: Int
    let bpm: Int
}

struct MontageReelConfig: Sendable {
    let pieceTitle: String
    let segments: [MontageSegmentInput]
    let secondsPerClip: Double
    let totalActiveHoursText: String
    let includeWatermark: Bool

    init(
        pieceTitle: String,
        segments: [MontageSegmentInput],
        secondsPerClip: Double = 2.2,
        totalActiveHoursText: String,
        includeWatermark: Bool
    ) {
        self.pieceTitle = pieceTitle
        self.segments = segments
        self.secondsPerClip = max(1.0, min(4.0, secondsPerClip))
        self.totalActiveHoursText = totalActiveHoursText
        self.includeWatermark = includeWatermark
    }
}

private final class MontageSegmentInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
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

/// CoreImage compositor rendering sequential multi-day cuts with live per-segment Day/BPM HUD progression.
final class MontageVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let renderQueue = DispatchQueue(label: "com.fayadhkader.tempocam.montagecompositor", qos: .userInitiated)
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
            guard let instruction = request.videoCompositionInstruction as? MontageSegmentInstruction,
                  let outputBuffer = request.renderContext.newPixelBuffer() else {
                request.finish(with: SplitReelExportError.exportFailed("Invalid montage instruction"))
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
                composite = scaled
                    .transformed(by: CGAffineTransform(translationX: tx, y: ty))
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

enum MontageReelExporter {
    static let renderSize = CGSize(width: 1080, height: 1920)
    static let maxClips = 15

    static func plannedDuration(clipCount: Int, secondsPerClip: Double = 2.2) -> TimeInterval {
        Double(min(max(0, clipCount), maxClips)) * max(1.0, min(4.0, secondsPerClip))
    }

    /// Stitches up to 15 chronological takes into a vertical 9:16 progression montage MP4.
    static func exportMontage(config: MontageReelConfig) async throws -> URL {
        let usable = Array(config.segments.prefix(maxClips))
        guard usable.count >= 2 else {
            throw SplitReelExportError.missingVideoTrack
        }

        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else {
            throw SplitReelExportError.missingVideoTrack
        }
        var compAudio: AVMutableCompositionTrack?

        var cursor: CMTime = .zero
        var instructions: [MontageSegmentInstruction] = []

        for (index, segment) in usable.enumerated() {
            let asset = AVURLAsset(url: segment.clipURL)
            guard let srcVideo = try await asset.loadTracks(withMediaType: .video).first else {
                continue
            }

            let assetDur = try await asset.load(.duration)
            let trackRange = try await srcVideo.load(.timeRange)
            let fullDur = CMTimeMinimum(assetDur, trackRange.duration)
            let desired = CMTime(seconds: config.secondsPerClip, preferredTimescale: 600)
            let sliceDur = CMTimeMinimum(fullDur, desired)
            guard sliceDur.seconds > 0.25 else { continue }

            // Capture middle-to-start highlight slice cleanly within track bounds
            let maxStart = CMTimeSubtract(fullDur, sliceDur)
            let offsetSeconds = maxStart.seconds > 0.4 ? min(0.8, maxStart.seconds / 2.0) : 0.0
            let startOffset = CMTimeAdd(trackRange.start, CMTime(seconds: offsetSeconds, preferredTimescale: 600))
            let srcRange = CMTimeRange(start: startOffset, duration: sliceDur)

            let segStart = cursor
            try compVideo.insertTimeRange(srcRange, of: srcVideo, at: segStart)
            let segEnd = compVideo.timeRange.end
            let actualDur = CMTimeSubtract(segEnd, segStart)
            guard actualDur.seconds > 0.05 else { continue }

            if let srcAudio = try? await asset.loadTracks(withMediaType: .audio).first {
                if compAudio == nil {
                    compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)
                }
                try? compAudio?.insertTimeRange(srcRange, of: srcAudio, at: segStart)
            }

            let prefTransform = try await srcVideo.load(.preferredTransform)
            let overlay = await renderSegmentHUD(
                pieceTitle: config.pieceTitle,
                dayNumber: segment.dayNumber,
                bpm: segment.bpm,
                stepIndex: index,
                totalSteps: usable.count,
                totalActiveHoursText: config.totalActiveHoursText,
                includeWatermark: config.includeWatermark
            )

            let instr = MontageSegmentInstruction(
                timeRange: CMTimeRange(start: segStart, duration: actualDur),
                trackID: compVideo.trackID,
                preferredTransform: prefTransform,
                renderSize: renderSize,
                overlayImage: overlay
            )
            instructions.append(instr)
            cursor = segEnd
        }

        guard !instructions.isEmpty else {
            throw SplitReelExportError.missingVideoTrack
        }

        let videoComp = AVMutableVideoComposition()
        videoComp.customVideoCompositorClass = MontageVideoCompositor.self
        videoComp.renderSize = renderSize
        videoComp.frameDuration = CMTime(value: 1, timescale: 30)
        videoComp.instructions = instructions

        let outURL = AppConstants.Storage.exportsDirectory.appendingPathComponent("montage-\(UUID().uuidString).mp4")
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
    private static func renderSegmentHUD(
        pieceTitle: String,
        dayNumber: Int,
        bpm: Int,
        stepIndex: Int,
        totalSteps: Int,
        totalActiveHoursText: String,
        includeWatermark: Bool
    ) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()

            // Top & bottom quiet scrims
            if let topGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.black.withAlphaComponent(0.72).cgColor, UIColor.clear.cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(topGrad, start: .zero, end: CGPoint(x: 0, y: 320), options: [])
            }
            if let botGrad = CGGradient(
                colorsSpace: cs,
                colors: [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.76).cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawLinearGradient(
                    botGrad,
                    start: CGPoint(x: 0, y: renderSize.height - 340),
                    end: CGPoint(x: 0, y: renderSize.height),
                    options: []
                )
            }

            // Minimal segmented progress bar along top (like clean cinema chapters)
            let padX: CGFloat = 56
            let gap: CGFloat = 8
            let barW = (renderSize.width - padX * 2 - gap * CGFloat(max(0, totalSteps - 1))) / CGFloat(max(1, totalSteps))
            for i in 0..<totalSteps {
                let x = padX + CGFloat(i) * (barW + gap)
                let rect = CGRect(x: x, y: 88, width: barW, height: 6)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 3)
                if i <= stepIndex {
                    cg.setFillColor(UIColor(red: 0.941, green: 0.322, blue: 0.243, alpha: 0.96).cgColor)
                } else {
                    cg.setFillColor(UIColor.white.withAlphaComponent(0.28).cgColor)
                }
                cg.addPath(path.cgPath)
                cg.fillPath()
            }

            // Large bold Day stamp top-left
            let dayPill = CGRect(x: 56, y: 124, width: 292, height: 64)
            let pillPath = UIBezierPath(roundedRect: dayPill, cornerRadius: 32)
            cg.setFillColor(UIColor.black.withAlphaComponent(0.60).cgColor)
            cg.addPath(pillPath.cgPath)
            cg.fillPath()

            let dayAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
            ]
            NSString(string: "Day \(dayNumber) · \(bpm) BPM").draw(
                in: CGRect(x: dayPill.minX + 26, y: dayPill.minY + 14, width: 250, height: 38),
                withAttributes: dayAttrs
            )

            // Bottom piece title & active hours
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
            ]
            NSString(string: pieceTitle).draw(
                in: CGRect(x: 56, y: renderSize.height - 216, width: renderSize.width - 112, height: 54),
                withAttributes: titleAttrs
            )

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 27, weight: .medium),
                .foregroundColor: UIColor(white: 0.80, alpha: 1),
            ]
            NSString(string: "\(totalActiveHoursText) practiced  ·  \(totalSteps) clips").draw(
                in: CGRect(x: 56, y: renderSize.height - 156, width: renderSize.width - 320, height: 38),
                withAttributes: subAttrs
            )

            if includeWatermark {
                let right = NSMutableParagraphStyle()
                right.alignment = .right
                let wmAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 27, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.76),
                    .paragraphStyle: right,
                ]
                NSString(string: "TempoCam").draw(
                    in: CGRect(x: renderSize.width - 286, y: renderSize.height - 156, width: 230, height: 38),
                    withAttributes: wmAttrs
                )
            }
        }

        guard let cgImage = img.cgImage else { return nil }
        return CIImage(cgImage: cgImage)
    }
}
