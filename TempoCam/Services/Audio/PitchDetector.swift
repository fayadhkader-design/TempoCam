import Accelerate
import Foundation

struct PitchReading: Sendable, Equatable {
    let frequencyHz: Double
    let midiNote: Int
    let noteName: String
    let centsOffset: Double
    let confidence: Float

    var isInTune: Bool {
        abs(centsOffset) <= AppConstants.Audio.inTuneCentsTolerance
    }
}

/// Pure, allocation-light YIN monophonic pitch detector (65 Hz – 1,100 Hz)
/// built on Accelerate/vDSP for real-time vocal, guitar, violin, and wind intonation tracking.
struct PitchDetector: Sendable {
    let minFrequency: Double
    let maxFrequency: Double
    let yinThreshold: Float
    let minRMS: Float

    private static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    init(
        minFrequency: Double = 65.0,
        maxFrequency: Double = 1100.0,
        yinThreshold: Float = 0.16,
        minRMS: Float = 0.008
    ) {
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
        self.yinThreshold = yinThreshold
        self.minRMS = minRMS
    }

    func detect(samples: [Float], sampleRate: Double) -> PitchReading? {
        let n = samples.count
        guard n >= 512, sampleRate >= 8000 else { return nil }

        // Fast RMS gate via vDSP
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(n))
        guard rms >= minRMS else { return nil }

        let halfN = n / 2
        let minTau = max(2, Int(sampleRate / maxFrequency))
        let maxTau = min(halfN - 1, Int(sampleRate / minFrequency))
        guard minTau < maxTau else { return nil }

        // Step 1: Difference function d(tau)
        var diff = [Float](repeating: 0, count: maxTau + 1)
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            var temp = [Float](repeating: 0, count: halfN)
            for tau in minTau...maxTau {
                vDSP_vsub(base.advanced(by: tau), 1, base, 1, &temp, 1, vDSP_Length(halfN))
                var energy: Float = 0
                vDSP_dotpr(temp, 1, temp, 1, &energy, vDSP_Length(halfN))
                diff[tau] = energy
            }
        }

        // Step 2: Cumulative mean normalized difference d'(tau)
        var cmnd = [Float](repeating: 1.0, count: maxTau + 1)
        var runningSum: Float = 0
        for tau in 1...maxTau {
            runningSum += diff[tau]
            if runningSum > 1e-9 && tau >= minTau {
                cmnd[tau] = diff[tau] * Float(tau) / runningSum
            }
        }

        // Step 3: Absolute threshold search for first local minimum
        var tauEstimate: Int?
        var tau = minTau
        while tau <= maxTau {
            if cmnd[tau] < yinThreshold {
                while tau + 1 <= maxTau && cmnd[tau + 1] < cmnd[tau] {
                    tau += 1
                }
                tauEstimate = tau
                break
            }
            tau += 1
        }

        // Fallback to global minimum if clear periodic peak exists
        let bestTau: Int
        if let found = tauEstimate {
            bestTau = found
        } else {
            var minVal: Float = 1.0
            var minIdx = -1
            for t in minTau...maxTau where cmnd[t] < minVal {
                minVal = cmnd[t]
                minIdx = t
            }
            guard minIdx > 0, minVal < 0.25 else { return nil }
            bestTau = minIdx
        }

        let confidence = max(0, min(1, 1.0 - cmnd[bestTau]))
        guard confidence >= AppConstants.Audio.pitchConfidenceThreshold else { return nil }

        // Step 4: Parabolic interpolation around bestTau
        let refinedTau: Double
        if bestTau > minTau && bestTau < maxTau {
            let s0 = Double(cmnd[bestTau - 1])
            let s1 = Double(cmnd[bestTau])
            let s2 = Double(cmnd[bestTau + 1])
            let denom = 2.0 * (2.0 * s1 - s2 - s0)
            if abs(denom) > 1e-9 {
                let shift = max(-1.0, min(1.0, (s2 - s0) / denom))
                refinedTau = Double(bestTau) + shift
            } else {
                refinedTau = Double(bestTau)
            }
        } else {
            refinedTau = Double(bestTau)
        }

        let frequency = sampleRate / refinedTau
        guard frequency >= minFrequency && frequency <= maxFrequency else { return nil }

        return Self.reading(forFrequency: frequency, confidence: confidence)
    }

    static func reading(forFrequency frequency: Double, confidence: Float = 1.0) -> PitchReading {
        let exactMidi = 69.0 + 12.0 * log2(frequency / 440.0)
        let nearestMidi = Int(exactMidi.rounded())
        let cents = (exactMidi - Double(nearestMidi)) * 100.0
        let pitchClass = ((nearestMidi % 12) + 12) % 12
        let octave = (nearestMidi / 12) - 1
        let name = "\(noteNames[pitchClass])\(octave)"

        return PitchReading(
            frequencyHz: frequency,
            midiNote: nearestMidi,
            noteName: name,
            centsOffset: cents,
            confidence: confidence
        )
    }
}
