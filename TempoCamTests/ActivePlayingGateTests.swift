import XCTest
@testable import TempoCam

final class ActivePlayingGateTests: XCTestCase {
    func testGateActivatesOnSignalAndHoldsBeforePausing() {
        var gate = ActivePlayingGate(thresholdDB: -36, holdDuration: 1.5)
        let quiet = [Float](repeating: 0.0005, count: 1024)
        let playing = [Float](repeating: 0.12, count: 1024)

        let t0 = gate.process(samples: quiet, timestamp: 0.0)
        XCTAssertFalse(t0.isPlayingActive)

        let t1 = gate.process(samples: playing, timestamp: 1.0)
        XCTAssertTrue(t1.isPlayingActive)

        // Within hold window -> stays active
        let t2 = gate.process(samples: quiet, timestamp: 2.0)
        XCTAssertTrue(t2.isPlayingActive)

        // Past hold window -> pauses automatically
        let t3 = gate.process(samples: quiet, timestamp: 3.0)
        XCTAssertFalse(t3.isPlayingActive)
    }

    func testDetectsDeliberateDoubleClapImpulse() {
        var gate = ActivePlayingGate(thresholdDB: -38, holdDuration: 1.5)
        let quiet = [Float](repeating: 0.001, count: 1024)

        // Build high-crest impulse frame (single sharp spike + short decay)
        var clap = [Float](repeating: 0.002, count: 1024)
        for i in 0..<24 {
            clap[i] = 0.75 * exp(-Float(i) / 6.0)
        }

        _ = gate.process(samples: quiet, timestamp: 0.0)
        let first = gate.process(samples: clap, timestamp: 1.0)
        XCTAssertFalse(first.doubleClapDetected)

        _ = gate.process(samples: quiet, timestamp: 1.15)
        let second = gate.process(samples: clap, timestamp: 1.32)
        XCTAssertTrue(second.doubleClapDetected)

        // Cooldown prevents immediate re-trigger
        _ = gate.process(samples: quiet, timestamp: 1.45)
        let third = gate.process(samples: clap, timestamp: 1.65)
        XCTAssertFalse(third.doubleClapDetected)
    }
}
