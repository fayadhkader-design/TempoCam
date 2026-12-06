import SwiftUI
import UIKit

enum TempoTheme {
    // MARK: - Adaptive Library Surfaces (Light: Sheet Paper, Dark: Control Room)
    static let canvas = adaptive(light: 0xF7F5F0, dark: 0x0D0D0E)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x171719)
    static let surfaceElevated = adaptive(light: 0xEDEAE2, dark: 0x222226)
    static let divider = adaptive(light: 0xE3DFD6, dark: 0x27272B)

    // MARK: - Studio Accents
    /// Studio Vermilion — analog REC tally & primary interactive tint
    static let accent = adaptive(light: 0xD63D2A, dark: 0xF0523E)
    /// Tuned Spruce — active-playing audio gate lock & within ±12c intonation lock
    static let inTune = adaptive(light: 0x247353, dark: 0x45B285)
    /// Warm Brass — idle audio gate & gentle pitch drift cue
    static let caution = adaptive(light: 0xB87A1F, dark: 0xE3A94B)

    // MARK: - Adaptive Ink
    static let textPrimary = adaptive(light: 0x141413, dark: 0xF4F3EF)
    static let textSecondary = adaptive(light: 0x5A5852, dark: 0xA2A098)
    static let textTertiary = adaptive(light: 0x7A776F, dark: 0x7D7B74)

    // MARK: - Camera Darkroom Fixed Tokens (Always OLED Pitch-Black)
    static let viewfinderBlack = Color(red: 0, green: 0, blue: 0)
    static let viewfinderChrome = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let viewfinderInk = Color(red: 0.96, green: 0.95, blue: 0.93)
    static let viewfinderMuted = Color(red: 0.68, green: 0.67, blue: 0.64)
    static let viewfinderRec = Color(red: 0.941, green: 0.322, blue: 0.243)
    static let viewfinderInTune = Color(red: 0.271, green: 0.698, blue: 0.522)
    static let viewfinderCaution = Color(red: 0.890, green: 0.663, blue: 0.294)

    // MARK: - Heatmap Ramp (Studio Vermilion density steps)
    static func heatmapCell(level: Int) -> Color {
        switch level {
        case 0: return surfaceElevated
        case 1: return accent.opacity(0.24)
        case 2: return accent.opacity(0.48)
        case 3: return accent.opacity(0.74)
        default: return accent
        }
    }

    // MARK: - Systemic Spatial Scale
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 14
        static let lg: CGFloat = 18
        static let pill: CGFloat = 999
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? uiColor(hex: dark) : uiColor(hex: light)
        })
    }

    private static func uiColor(hex: UInt32) -> UIColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
