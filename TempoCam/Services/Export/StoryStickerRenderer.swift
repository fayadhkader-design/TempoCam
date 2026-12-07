import Foundation
import UIKit

struct StoryStickerConfig: Sendable {
    let pieceTitle: String
    let dayNumber: Int
    let activeSeconds: TimeInterval
    let streakDays: Int
    let includeWatermark: Bool
}

/// Renders a crisp transparent-background PNG sticker (Latent-style) ready to paste onto Instagram Stories or TikTok.
enum StoryStickerRenderer {
    static let stickerSize = CGSize(width: 960, height: 360)

    @MainActor
    static func renderImage(config: StoryStickerConfig) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: stickerSize, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext

            // Matte obsidian translucent card with subtle hairline border
            let cardRect = CGRect(x: 24, y: 24, width: stickerSize.width - 48, height: stickerSize.height - 48)
            let path = UIBezierPath(roundedRect: cardRect, cornerRadius: 46)
            cg.setFillColor(UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 0.88).cgColor)
            cg.addPath(path.cgPath)
            cg.fillPath()

            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
            cg.setLineWidth(2)
            cg.addPath(path.cgPath)
            cg.strokePath()

            // Studio Vermilion tally dot
            cg.setFillColor(UIColor(red: 0.941, green: 0.322, blue: 0.243, alpha: 1.0).cgColor)
            cg.fillEllipse(in: CGRect(x: cardRect.minX + 48, y: cardRect.minY + 56, width: 22, height: 22))

            // Hero practiced duration
            let durationText = PracticeStatsCalculator.formatClock(config.activeSeconds)
            let durationAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 78, weight: .semibold),
                .foregroundColor: UIColor(white: 0.96, alpha: 1),
            ]
            NSString(string: durationText).draw(
                in: CGRect(x: cardRect.minX + 88, y: cardRect.minY + 24, width: 460, height: 92),
                withAttributes: durationAttrs
            )

            // Right-aligned streak badge
            if config.streakDays > 0 {
                let right = NSMutableParagraphStyle()
                right.alignment = .right
                let streakAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .semibold),
                    .foregroundColor: UIColor(red: 0.941, green: 0.322, blue: 0.243, alpha: 1.0),
                    .paragraphStyle: right,
                ]
                NSString(string: "\(config.streakDays)-day streak").draw(
                    in: CGRect(x: cardRect.maxX - 300, y: cardRect.minY + 50, width: 252, height: 42),
                    withAttributes: streakAttrs
                )
            }

            // Hairline divider
            cg.setFillColor(UIColor.white.withAlphaComponent(0.12).cgColor)
            cg.fill(CGRect(x: cardRect.minX + 48, y: cardRect.minY + 150, width: cardRect.width - 96, height: 1.5))

            // Piece title + Day
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 38, weight: .semibold),
                .foregroundColor: UIColor(white: 0.95, alpha: 1),
            ]
            NSString(string: config.pieceTitle).draw(
                in: CGRect(x: cardRect.minX + 48, y: cardRect.minY + 178, width: cardRect.width - 280, height: 48),
                withAttributes: titleAttrs
            )

            let dayAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 28, weight: .medium),
                .foregroundColor: UIColor(white: 0.72, alpha: 1),
            ]
            NSString(string: "Day \(config.dayNumber)").draw(
                in: CGRect(x: cardRect.minX + 48, y: cardRect.minY + 232, width: 300, height: 38),
                withAttributes: dayAttrs
            )

            if config.includeWatermark {
                let right = NSMutableParagraphStyle()
                right.alignment = .right
                let brandAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.68),
                    .paragraphStyle: right,
                ]
                NSString(string: "TempoCam").draw(
                    in: CGRect(x: cardRect.maxX - 248, y: cardRect.minY + 232, width: 200, height: 38),
                    withAttributes: brandAttrs
                )
            }
        }
    }

    @MainActor
    static func writePNG(config: StoryStickerConfig) throws -> URL {
        let image = renderImage(config: config)
        guard let data = image.pngData() else {
            throw SplitReelExportError.exportFailed("Unable to encode sticker PNG.")
        }
        let url = AppConstants.Storage.exportsDirectory.appendingPathComponent("sticker-\(UUID().uuidString).png")
        try data.write(to: url, options: .atomic)
        return url
    }
}
