import Accelerate
import Foundation

struct AudioGateOutput: Sendable, Equatable {
    let levelDB: Float
    let isPlayingActive: Bool
    let doubleClapDetected: Bool
}

/// Tracks active instrument/vocal playing via RMS energy gating with hold smoothing
/// and detects deliberate double-clap impulses for hands-free clean-take bookmarking.
struct ActivePlayingGate: Sendable {
    var thresholdDB: Float
    var holdDuration: TimeInterval

    private(set) var isPlayingActive: Bool = false
    private var lastAboveThresholdTime: TimeInterval = -1000

    // Double-clap state (two sharp high-crest impulses spaced 160ms...550ms apart)
    private var lastTransientTime: TimeInterval = -1000
    private var lastDoubleClapTime: TimeInterval = -1000
    private var previousRMS: Float = 0

    init(
        thresholdDB: Float = AppConstants.Audio.defaultGateThresholdDB,
        holdDuration: TimeInterval = AppConstants.Audio.gateHoldDuration
    ) {
        self.thresholdDB = thresholdDB
        self.holdDuration = holdDuration
    }

    mutating func process(samples: [Float], timestamp: TimeInterval) -> AudioGateOutput {
        guard !samples.isEmpty else {
            return AudioGateOutput(levelDB: -90, isPlayingActive: isPlayingActive, doubleClapDetected: false)
        }

        var rms: Float = 0
        var peak: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))

        let safeRMS = max(rms, 1e-6)
        let db = 20.0 * log10f(safeRMS)

        if db >= thresholdDB {
            lastAboveThresholdTime = timestamp
            isPlayingActive = true
        } else if (timestamp - lastAboveThresholdTime) > holdDuration {
            isPlayingActive = false
        }

        // Clap detection: sharp onset (crest factor >= 3.2, peak >= 0.28, steep rise over previous frame)
        let crestFactor = peak / safeRMS
        let isSharpTransient = peak >= 0.28 && crestFactor >= 3.0 && rms > max(0.03, previousRMS * 2.2)

        var doubleClap = false
        if isSharpTransient {
            let gap = timestamp - lastTransientTime
            let cooldown = timestamp - lastDoubleClapTime
            if gap >= 0.16 && gap <= 0.58 && cooldown >= 1.5 {
                doubleClap = true
                lastDoubleClapTime = timestamp
                lastTransientTime = -1000
            } else if gap > 0.12 {
                lastTransientTime = timestamp
            }
        }

        previousRMS = rms

        return AudioGateOutput(
            levelDB: max(-90, min(0, db)),
            isPlayingActive: isPlayingActive,
            doubleClapDetected: doubleClap
        )
    }

    mutating func reset() {
        isPlayingActive = false
        lastAboveThresholdTime = -1000
        lastTransientTime = -1000
        lastDoubleClapTime = -1000
        previousRMS = 0
    }
}
