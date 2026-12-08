import AVFoundation
import Foundation
import Observation

/// Thread-safe DSP worker invoked from AVAudioEngine's real-time audio tap.
private final class AudioDSPBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var gate: ActivePlayingGate
    private let pitchDetector = PitchDetector()
    private var pitchEnabled: Bool = true
    private var lastPublishTime: TimeInterval = 0

    init(thresholdDB: Float = AppConstants.Audio.defaultGateThresholdDB) {
        self.gate = ActivePlayingGate(thresholdDB: thresholdDB)
    }

    func configure(thresholdDB: Float, pitchEnabled: Bool) {
        lock.lock()
        gate.thresholdDB = thresholdDB
        self.pitchEnabled = pitchEnabled
        lock.unlock()
    }

    func reset() {
        lock.lock()
        gate.reset()
        lastPublishTime = 0
        lock.unlock()
    }

    func analyze(
        samples: [Float],
        sampleRate: Double,
        timestamp: TimeInterval
    ) -> (gate: AudioGateOutput, pitch: PitchReading?, shouldPublish: Bool) {
        lock.lock()
        defer { lock.unlock() }

        let gateOut = gate.process(samples: samples, timestamp: timestamp)
        let shouldPublish = gateOut.doubleClapDetected || (timestamp - lastPublishTime) >= 0.075
        var pitch: PitchReading?
        if shouldPublish {
            lastPublishTime = timestamp
            if pitchEnabled && gateOut.isPlayingActive {
                pitch = pitchDetector.detect(samples: samples, sampleRate: sampleRate)
            }
        }
        return (gateOut, pitch, shouldPublish)
    }
}

@MainActor
@Observable
final class StudioAudioEngine {
    var isRunning = false
    var isPlayingActive = false
    var levelDB: Float = -60
    var currentPitch: PitchReading?
    var pitchHistory: [Double?] = Array(repeating: nil, count: 48)
    var inTuneSampleRatio: Double?

    // Pulse / Metronome
    var bpm: Int = AppConstants.Audio.defaultBPM
    var visualPulseActive: Bool = true
    var audibleClickEnabled: Bool = false
    var beatPulseIndex: Int = 0
    var isBeatFlashing: Bool = false

    // Callbacks
    var onDoubleClap: (() -> Void)?

    private var engine: AVAudioEngine?
    private var clickPlayer: AVAudioPlayerNode?
    private var clickBuffer: AVAudioPCMBuffer?
    private let dspBridge = AudioDSPBridge()
    private var beatTask: Task<Void, Never>?
    private var simulatorDemoTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var lastBackingTrackSafe: Bool = true
    var isAudioInterrupted: Bool = false

    private var totalVoicedSamples = 0
    private var inTuneSamples = 0
    private var audioStartTime: TimeInterval = 0

    var gateThresholdDB: Float = AppConstants.Audio.defaultGateThresholdDB {
        didSet {
            dspBridge.configure(thresholdDB: gateThresholdDB, pitchEnabled: pitchTrackingEnabled)
        }
    }

    var pitchTrackingEnabled: Bool = true {
        didSet {
            dspBridge.configure(thresholdDB: gateThresholdDB, pitchEnabled: pitchTrackingEnabled)
        }
    }

    func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func start(backingTrackSafe: Bool) async {
        guard !isRunning else { return }
        lastBackingTrackSafe = backingTrackSafe
        isAudioInterrupted = false

        resetSessionMetrics()

        #if targetEnvironment(simulator)
        isRunning = true
        startBeatPulseLoop()
        startSimulatorTelemetryLoop()
        return
        #else
        let granted = await requestMicrophonePermission()
        guard granted else { return }

        do {
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
            if backingTrackSafe {
                options.insert(.mixWithOthers)
            }
            try session.setCategory(.playAndRecord, mode: .measurement, options: options)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let audioEngine = AVAudioEngine()
            let inputNode = audioEngine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            let sampleRate = inputFormat.sampleRate > 0 ? inputFormat.sampleRate : 44_100

            // Optional wired-headphone click synthesizer
            let player = AVAudioPlayerNode()
            audioEngine.attach(player)
            let clickFmt = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            audioEngine.connect(player, to: audioEngine.mainMixerNode, format: clickFmt)
            self.clickPlayer = player
            self.clickBuffer = Self.makeClickBuffer(format: clickFmt)

            audioStartTime = CACurrentMediaTime()
            let bridge = self.dspBridge
            bridge.configure(thresholdDB: gateThresholdDB, pitchEnabled: pitchTrackingEnabled)

            inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
                guard let channelData = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }

                let samples = Array(UnsafeBufferPointer(start: channelData, count: count))
                let now = CACurrentMediaTime()
                let result = bridge.analyze(samples: samples, sampleRate: sampleRate, timestamp: now)
                guard result.shouldPublish else { return }

                Task { @MainActor [weak self] in
                    self?.applyAnalysis(gate: result.gate, pitch: result.pitch)
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            player.play()

            self.engine = audioEngine
            self.isRunning = true
            registerSessionObservers()
            startBeatPulseLoop()
        } catch {
            self.isRunning = false
        }
        #endif
    }

    func stop() {
        removeSessionObservers()
        beatTask?.cancel()
        beatTask = nil
        simulatorDemoTask?.cancel()
        simulatorDemoTask = nil

        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            clickPlayer?.stop()
            engine.stop()
        }
        engine = nil
        clickPlayer = nil
        isRunning = false
        isPlayingActive = false
        isBeatFlashing = false
        isAudioInterrupted = false
    }

    private func registerSessionObservers() {
        removeSessionObservers()
        let center = NotificationCenter.default

        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                self?.handleAudioInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw)
            }
        }

        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioRouteChange(reasonRaw: reasonRaw)
            }
        }
    }

    private func removeSessionObservers() {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
            self.routeChangeObserver = nil
        }
    }

    private func handleAudioInterruption(typeRaw: UInt?, optionsRaw: UInt) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            isAudioInterrupted = true
            isPlayingActive = false
            engine?.pause()
        case .ended:
            isAudioInterrupted = false
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            if options.contains(.shouldResume) || isRunning {
                recoverAudioEngineIfNeeded()
            }
        @unknown default:
            break
        }
    }

    private func handleAudioRouteChange(reasonRaw: UInt?) {
        guard let reasonRaw, let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable {
            recoverAudioEngineIfNeeded()
        }
    }

    private func recoverAudioEngineIfNeeded() {
        guard isRunning, let engine else { return }
        let session = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
        if lastBackingTrackSafe {
            options.insert(.mixWithOthers)
        }
        try? session.setCategory(.playAndRecord, mode: .measurement, options: options)
        try? session.setActive(true, options: .notifyOthersOnDeactivation)
        if !engine.isRunning {
            try? engine.start()
            clickPlayer?.play()
        }
    }

    func resetSessionMetrics() {
        dspBridge.reset()
        totalVoicedSamples = 0
        inTuneSamples = 0
        inTuneSampleRatio = nil
        currentPitch = nil
        pitchHistory = Array(repeating: nil, count: 48)
    }

    private func applyAnalysis(gate: AudioGateOutput, pitch: PitchReading?) {
        levelDB = gate.levelDB
        isPlayingActive = gate.isPlayingActive
        currentPitch = pitch

        pitchHistory.append(pitch?.centsOffset)
        if pitchHistory.count > 48 {
            pitchHistory.removeFirst(pitchHistory.count - 48)
        }

        if let pitch {
            totalVoicedSamples += 1
            if pitch.isInTune {
                inTuneSamples += 1
            }
            inTuneSampleRatio = Double(inTuneSamples) / Double(totalVoicedSamples)
        }

        if gate.doubleClapDetected {
            onDoubleClap?()
        }
    }

    private func startBeatPulseLoop() {
        beatTask?.cancel()
        beatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let currentBPM = max(AppConstants.Audio.minBPM, min(AppConstants.Audio.maxBPM, self.bpm))
                let intervalNs = UInt64((60.0 / Double(currentBPM)) * 1_000_000_000)

                if self.visualPulseActive || self.audibleClickEnabled {
                    self.beatPulseIndex = (self.beatPulseIndex + 1) % 4
                    self.isBeatFlashing = true
                    if self.audibleClickEnabled, let player = self.clickPlayer, let buf = self.clickBuffer {
                        player.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
                    }
                    try? await Task.sleep(nanoseconds: 90_000_000)
                    self.isBeatFlashing = false
                }

                let remaining = intervalNs > 90_000_000 ? intervalNs - 90_000_000 : intervalNs
                try? await Task.sleep(nanoseconds: remaining)
            }
        }
    }

    private func startSimulatorTelemetryLoop() {
        simulatorDemoTask?.cancel()
        simulatorDemoTask = Task { [weak self] in
            var phase = 0.0
            while !Task.isCancelled {
                guard let self else { break }
                phase += 0.18
                let cents = sin(phase) * 9.0 + cos(phase * 0.45) * 4.5
                let freq = 220.0 * pow(2.0, cents / 1200.0)
                let reading = PitchDetector.reading(forFrequency: freq, confidence: 0.94)
                let gate = AudioGateOutput(levelDB: -22, isPlayingActive: true, doubleClapDetected: false)
                self.applyAnalysis(gate: gate, pitch: self.pitchTrackingEnabled ? reading : nil)
                try? await Task.sleep(nanoseconds: 90_000_000)
            }
        }
    }

    private static func makeClickBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frameCount: AVAudioFrameCount = 882 // ~20ms crisp woodblock click
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
        buffer.frameLength = frameCount
        guard let samples = buffer.floatChannelData?[0] else { return nil }
        for i in 0..<Int(frameCount) {
            let t = Double(i) / format.sampleRate
            let env = exp(-t * 180.0)
            samples[i] = Float(sin(2.0 * .pi * 1250.0 * t) * env * 0.45)
        }
        return buffer
    }
}
