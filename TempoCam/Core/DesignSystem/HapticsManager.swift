import UIKit

@MainActor
enum HapticsManager {
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func tick() {
        selectionGenerator.selectionChanged()
    }

    static func tap() {
        lightImpact.impactOccurred()
    }

    static func shutterStart() {
        mediumImpact.impactOccurred(intensity: 0.9)
    }

    static func shutterStop() {
        rigidImpact.impactOccurred(intensity: 0.75)
    }

    static func clapMarked() {
        notificationGenerator.notificationOccurred(.success)
    }

    static func warning() {
        notificationGenerator.notificationOccurred(.warning)
    }
}
