import SwiftUI

enum TempoType {
    /// Editorial top-level titles (SF Pro Display Semibold, tight negative tracking)
    static let displayTitle = Font.system(.largeTitle, design: .default, weight: .semibold)
    static let sectionTitle = Font.system(.title3, design: .default, weight: .semibold)
    static let rowTitle = Font.system(.body, design: .default, weight: .medium)
    static let body = Font.system(.body, design: .default, weight: .regular)
    static let secondary = Font.system(.subheadline, design: .default, weight: .regular)
    static let caption = Font.system(.footnote, design: .default, weight: .regular)
    static let micro = Font.system(.caption2, design: .default, weight: .medium)

    /// Live telemetry clocks, BPM, cents, and active percentages (never used in text inputs)
    static let clockHero = Font.system(.title, design: .default, weight: .semibold).monospacedDigit()
    static let metricValue = Font.system(.title3, design: .default, weight: .semibold).monospacedDigit()
    static let metricCompact = Font.system(.subheadline, design: .default, weight: .medium).monospacedDigit()
    static let hudReadout = Font.system(.footnote, design: .default, weight: .semibold).monospacedDigit()
}
