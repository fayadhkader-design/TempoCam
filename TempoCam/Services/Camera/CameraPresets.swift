import CoreGraphics
import Foundation

enum TimelapseSpeedPreset: String, CaseIterable, Identifiable, Sendable {
    case fast10x = "10x"
    case standard15x = "15x"
    case hyper30x = "30x"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fast10x: return "10×"
        case .standard15x: return "15×"
        case .hyper30x: return "30×"
        }
    }

    var multiplier: Double {
        switch self {
        case .fast10x: return 10.0
        case .standard15x: return 15.0
        case .hyper30x: return 30.0
        }
    }

    /// Wall-clock interval between captured timelapse frames at `AppConstants.Capture.timelapseOutputFPS` (15 fps).
    var frameIntervalSeconds: TimeInterval {
        multiplier / Double(AppConstants.Capture.timelapseOutputFPS)
    }

    static func fromStored(_ raw: String) -> TimelapseSpeedPreset {
        TimelapseSpeedPreset(rawValue: raw) ?? .standard15x
    }
}

enum CameraLensOption: String, CaseIterable, Identifiable, Sendable {
    case ultraWide = "0.5x"
    case wide = "1x"
    case tele = "2x"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ultraWide: return ".5×"
        case .wide: return "1×"
        case .tele: return "2×"
        }
    }

    var relativeMultiplier: CGFloat {
        switch self {
        case .ultraWide: return 0.5
        case .wide: return 1.0
        case .tele: return 2.0
        }
    }

    static func availableOptions(supportsUltraWide: Bool) -> [CameraLensOption] {
        supportsUltraWide ? [.ultraWide, .wide, .tele] : [.wide, .tele]
    }

    /// Computes the exact `AVCaptureDevice.videoZoomFactor` accounting for Apple virtual multi-camera switch-over baselines.
    func deviceZoomFactor(wideBaseline: CGFloat, minZoom: CGFloat, maxZoom: CGFloat) -> CGFloat {
        let safeBaseline = max(1.0, wideBaseline)
        let target = safeBaseline * relativeMultiplier
        return min(max(target, minZoom), max(minZoom, maxZoom))
    }
}
