import AVFoundation
import CoreImage
import Foundation
import Observation
import UIKit

enum CameraCaptureResult: Sendable {
    case timelapse(relativePath: String, durationSeconds: TimeInterval)
    case cleanTake(relativePath: String, durationSeconds: TimeInterval)
}

/// Thread-safe capture coordinator owning AVFoundation session and AVAssetWriter on a dedicated serial queue.
private final class CapturePipeline: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.fayadhkader.tempocam.camera", qos: .userInitiated)

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var currentPosition: AVCaptureDevice.Position = .front

    // Active AVAssetWriter state
    private var writer: AVAssetWriter?
    private var writerVideoInput: AVAssetWriterInput?
    private var writerAudioInput: AVAssetWriterInput?
    private var isWriting = false
    private var isTimelapseMode = false
    private var outputURL: URL?
    private var outputRelativePath: String?
    private var sessionStarted = false
    private var startSourceTime: CMTime = .zero
    private var lastTimelapseWallTime: TimeInterval = 0
    private var timelapseFrameIndex: Int64 = 0
    private var recordingWallStart: TimeInterval = 0

    func configureAndStart(position: AVCaptureDevice.Position, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.currentPosition = position
            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                  let vInput = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(vInput) else {
                self.session.commitConfiguration()
                completion(false)
                return
            }

            self.session.addInput(vInput)
            self.videoInput = vInput

            if let mic = AVCaptureDevice.default(for: .audio),
               let aInput = try? AVCaptureDeviceInput(device: mic),
               self.session.canAddInput(aInput) {
                self.session.addInput(aInput)
                self.audioInput = aInput
            }

            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.setSampleBufferDelegate(self, queue: self.queue)
            if self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }
            if let connection = self.videoOutput.connection(with: .video) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
                if position == .front && connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = true
                }
            }

            self.audioOutput.setSampleBufferDelegate(self, queue: self.queue)
            if self.session.canAddOutput(self.audioOutput) {
                self.session.addOutput(self.audioOutput)
            }

            self.session.commitConfiguration()
            self.session.startRunning()
            completion(true)
        }
    }

    func flipCamera() {
        queue.async { [weak self] in
            guard let self, !self.isWriting else { return }
            let next: AVCaptureDevice.Position = self.currentPosition == .front ? .back : .front
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: next),
                  let newInput = try? AVCaptureDeviceInput(device: device) else { return }

            self.session.beginConfiguration()
            if let old = self.videoInput {
                self.session.removeInput(old)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.currentPosition = next
            }
            if let connection = self.videoOutput.connection(with: .video) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = (next == .front)
                }
            }
            self.session.commitConfiguration()
        }
    }

    func stopSession() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func startRecording(isTimelapse: Bool) {
        queue.async { [weak self] in
            guard let self, !self.isWriting else { return }

            let filename = (isTimelapse ? "tl-" : "take-") + UUID().uuidString + ".mp4"
            let dir = isTimelapse ? AppConstants.Storage.timelapsesDirectory : AppConstants.Storage.takesDirectory
            let url = dir.appendingPathComponent(filename)

            guard let assetWriter = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 720,
                AVVideoHeightKey: 1280,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: isTimelapse ? 2_200_000 : 3_800_000,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                ],
            ]

            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vIn.expectsMediaDataInRealTime = true
            guard assetWriter.canAdd(vIn) else { return }
            assetWriter.add(vIn)

            var aIn: AVAssetWriterInput?
            if !isTimelapse {
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: 1,
                    AVSampleRateKey: 44_100,
                    AVEncoderBitRateKey: 128_000,
                ]
                let candidate = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                candidate.expectsMediaDataInRealTime = true
                if assetWriter.canAdd(candidate) {
                    assetWriter.add(candidate)
                    aIn = candidate
                }
            }

            assetWriter.startWriting()
            self.writer = assetWriter
            self.writerVideoInput = vIn
            self.writerAudioInput = aIn
            self.outputURL = url
            self.outputRelativePath = filename
            self.isTimelapseMode = isTimelapse
            self.sessionStarted = false
            self.timelapseFrameIndex = 0
            self.lastTimelapseWallTime = 0
            self.recordingWallStart = CACurrentMediaTime()
            self.isWriting = true
        }
    }

    func stopRecording(completion: @escaping @Sendable (CameraCaptureResult?) -> Void) {
        queue.async { [weak self] in
            guard let self, self.isWriting, let writer = self.writer else {
                completion(nil)
                return
            }

            self.isWriting = false
            let relPath = self.outputRelativePath ?? ""
            let isTL = self.isTimelapseMode
            let elapsed = max(1, CACurrentMediaTime() - self.recordingWallStart)

            self.writerVideoInput?.markAsFinished()
            self.writerAudioInput?.markAsFinished()

            if self.sessionStarted {
                writer.finishWriting {
                    if writer.status == .completed {
                        completion(isTL
                            ? .timelapse(relativePath: relPath, durationSeconds: elapsed)
                            : .cleanTake(relativePath: relPath, durationSeconds: elapsed))
                    } else {
                        completion(nil)
                    }
                }
            } else {
                writer.cancelWriting()
                completion(nil)
            }

            self.writer = nil
            self.writerVideoInput = nil
            self.writerAudioInput = nil
            self.sessionStarted = false
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isWriting, let writer, writer.status == .writing else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        if output === videoOutput {
            guard let vIn = writerVideoInput, vIn.isReadyForMoreMediaData else { return }

            if isTimelapseMode {
                let wallNow = CACurrentMediaTime()
                guard wallNow - lastTimelapseWallTime >= AppConstants.Capture.timelapseFrameIntervalSeconds else {
                    return
                }
                lastTimelapseWallTime = wallNow

                let syntheticPTS = CMTime(
                    value: timelapseFrameIndex,
                    timescale: AppConstants.Capture.timelapseOutputFPS
                )
                if !sessionStarted {
                    writer.startSession(atSourceTime: .zero)
                    sessionStarted = true
                }
                if let retimed = Self.retime(sampleBuffer: sampleBuffer, to: syntheticPTS) {
                    vIn.append(retimed)
                    timelapseFrameIndex += 1
                }
            } else {
                if !sessionStarted {
                    startSourceTime = pts
                    writer.startSession(atSourceTime: pts)
                    sessionStarted = true
                }
                vIn.append(sampleBuffer)
            }
        } else if output === audioOutput, !isTimelapseMode {
            guard sessionStarted, let aIn = writerAudioInput, aIn.isReadyForMoreMediaData else { return }
            aIn.append(sampleBuffer)
        }
    }

    private static func retime(sampleBuffer: CMSampleBuffer, to newPTS: CMTime) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: AppConstants.Capture.timelapseOutputFPS),
            presentationTimeStamp: newPTS,
            decodeTimeStamp: .invalid
        )
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &copy
        )
        return copy
    }
}

@MainActor
@Observable
final class StudioCameraEngine {
    var isAuthorized = false
    var isSessionReady = false
    var isRecording = false
    var isSimulatorFallback = false
    var usingFrontCamera = true
    var activeRecordingDuration: TimeInterval = 0

    private let pipeline = CapturePipeline()
    private var simulatorRecordStart: Date?

    var captureSession: AVCaptureSession {
        pipeline.session
    }

    func prepare() async {
        #if targetEnvironment(simulator)
        isSimulatorFallback = true
        isAuthorized = true
        isSessionReady = true
        return
        #else
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let granted: Bool
        switch status {
        case .authorized:
            granted = true
        case .notDetermined:
            granted = await AVCaptureDevice.requestAccess(for: .video)
        default:
            granted = false
        }

        isAuthorized = granted
        guard granted else { return }

        let position: AVCaptureDevice.Position = usingFrontCamera ? .front : .back
        let ready = await withCheckedContinuation { continuation in
            pipeline.configureAndStart(position: position) { ok in
                continuation.resume(returning: ok)
            }
        }
        isSessionReady = ready
        #endif
    }

    func flipCamera() {
        guard !isRecording else { return }
        usingFrontCamera.toggle()
        HapticsManager.tap()
        if !isSimulatorFallback {
            pipeline.flipCamera()
        }
    }

    func startRecording(mode: StudioCaptureMode) {
        guard !isRecording else { return }
        isRecording = true
        activeRecordingDuration = 0
        HapticsManager.shutterStart()

        if isSimulatorFallback {
            simulatorRecordStart = .now
        } else {
            pipeline.startRecording(isTimelapse: mode == .timelapse)
        }
    }

    func stopRecording(mode: StudioCaptureMode, pieceTitle: String, dayNumber: Int, bpm: Int) async -> CameraCaptureResult? {
        guard isRecording else { return nil }
        isRecording = false
        HapticsManager.shutterStop()

        if isSimulatorFallback {
            let elapsed = max(3.0, Date.now.timeIntervalSince(simulatorRecordStart ?? .now))
            simulatorRecordStart = nil
            return await Self.synthesizeSimulatorClip(
                isTimelapse: mode == .timelapse,
                pieceTitle: pieceTitle,
                dayNumber: dayNumber,
                bpm: bpm,
                reportedDuration: elapsed
            )
        }

        return await withCheckedContinuation { continuation in
            pipeline.stopRecording { result in
                continuation.resume(returning: result)
            }
        }
    }

    func teardown() {
        if !isSimulatorFallback {
            pipeline.stopSession()
        }
        isSessionReady = false
    }

    /// Generates a genuine H.264 MP4 clip on iOS Simulator so reel composition and preview work end-to-end.
    static func synthesizeSimulatorClip(
        isTimelapse: Bool,
        pieceTitle: String,
        dayNumber: Int,
        bpm: Int,
        reportedDuration: TimeInterval
    ) async -> CameraCaptureResult? {
        await Task.detached(priority: .userInitiated) {
            let filename = (isTimelapse ? "tl-" : "take-") + UUID().uuidString + ".mp4"
            let dir = isTimelapse ? AppConstants.Storage.timelapsesDirectory : AppConstants.Storage.takesDirectory
            let url = dir.appendingPathComponent(filename)

            let width = 540
            let height = 960
            let fps: Int32 = 15
            let frameCount = 30 // 2 seconds crisp test clip

            guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                ]
            )

            guard writer.canAdd(input) else { return nil }
            writer.add(input)
            writer.startWriting()
            writer.startSession(atSourceTime: .zero)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let hueShift = CGFloat((dayNumber * 37) % 100) / 100.0

            for frame in 0..<frameCount {
                while !input.isReadyForMoreMediaData {
                    try? await Task.sleep(nanoseconds: 5_000_000)
                }
                var pixelBuffer: CVPixelBuffer?
                CVPixelBufferCreate(
                    kCFAllocatorDefault,
                    width,
                    height,
                    kCVPixelFormatType_32BGRA,
                    nil,
                    &pixelBuffer
                )
                guard let pb = pixelBuffer else { continue }
                CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb),
                   let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                   ) {
                    // Matte darkroom gradient with subtle moving beat bar
                    let top = CGColor(red: 0.08 + hueShift * 0.08, green: 0.08, blue: 0.10, alpha: 1)
                    let bottom = CGColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1)
                    if let grad = CGGradient(colorsSpace: colorSpace, colors: [top, bottom] as CFArray, locations: [0, 1]) {
                        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: height), end: .zero, options: [])
                    }
                    let progress = CGFloat(frame) / CGFloat(frameCount)
                    ctx.setStrokeColor(CGColor(red: 0.94, green: 0.32, blue: 0.24, alpha: 0.85))
                    ctx.setLineWidth(4)
                    let radius: CGFloat = 64 + sin(progress * .pi * 4) * 14
                    ctx.addArc(center: CGPoint(x: width / 2, y: height / 2), radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                    ctx.strokePath()
                }
                CVPixelBufferUnlockBaseAddress(pb, [])

                let pts = CMTime(value: CMTimeValue(frame), timescale: fps)
                adaptor.append(pb, withPresentationTime: pts)
            }

            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { return nil }
            return isTimelapse
                ? .timelapse(relativePath: filename, durationSeconds: reportedDuration)
                : .cleanTake(relativePath: filename, durationSeconds: reportedDuration)
        }.value
    }
}
