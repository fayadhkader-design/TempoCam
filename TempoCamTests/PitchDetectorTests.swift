import XCTest
@testable import TempoCam

final class PitchDetectorTests: XCTestCase {
    private func sineWave(frequency: Double, sampleRate: Double = 44_100, count: Int = 2048, amplitude: Float = 0.5) -> [Float] {
        (0..<count).map { i in
            amplitude * Float(sin(2.0 * .pi * frequency * Double(i) / sampleRate))
        }
    }

    func testDetectsConcertA440Accurately() {
        let detector = PitchDetector()
        let samples = sineWave(frequency: 440.0)
        let reading = detector.detect(samples: samples, sampleRate: 44_100)

        XCTAssertNotNil(reading)
        XCTAssertEqual(reading?.noteName, "A4")
        XCTAssertEqual(reading?.midiNote, 69)
        XCTAssertTrue(abs((reading?.centsOffset ?? 99)) < 5.0)
        XCTAssertEqual(reading?.isInTune, true)
    }

    func testDetectsMiddleC261Hz() {
        let detector = PitchDetector()
        let samples = sineWave(frequency: 261.6256)
        let reading = detector.detect(samples: samples, sampleRate: 44_100)

        XCTAssertNotNil(reading)
        XCTAssertEqual(reading?.noteName, "C4")
        XCTAssertEqual(reading?.midiNote, 60)
        XCTAssertTrue(abs((reading?.centsOffset ?? 99)) < 6.0)
    }

    func testDetectsSharpIntonationOffset() {
        let detector = PitchDetector()
        // A4 + 25 cents = 440 * 2^(25/1200) ≈ 446.40 Hz
        let sharpA4 = 440.0 * pow(2.0, 25.0 / 1200.0)
        let reading = detector.detect(samples: sineWave(frequency: sharpA4), sampleRate: 44_100)

        XCTAssertNotNil(reading)
        XCTAssertEqual(reading?.noteName, "A4")
        XCTAssertGreaterThan(reading?.centsOffset ?? 0, 18.0)
        XCTAssertEqual(reading?.isInTune, false)
    }

    func testRejectsSilence() {
        let detector = PitchDetector()
        let silence = [Float](repeating: 0, count: 2048)
        XCTAssertNil(detector.detect(samples: silence, sampleRate: 44_100))
    }
}
