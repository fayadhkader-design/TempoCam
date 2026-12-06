import SwiftUI

struct PitchTracePoint: Identifiable, Sendable {
    let id = UUID()
    let cents: Double? // nil when unvoiced / silent
}

struct PitchTapeView: View {
    let noteName: String?
    let cents: Double
    let isInTune: Bool
    let history: [Double?]

    private var statusColor: Color {
        guard noteName != nil else { return TempoTheme.viewfinderMuted }
        if isInTune { return TempoTheme.viewfinderInTune }
        return abs(cents) <= 25 ? TempoTheme.viewfinderCaution : TempoTheme.viewfinderRec
    }

    private var formattedCents: String {
        guard noteName != nil else { return "—" }
        let rounded = Int(cents.rounded())
        if rounded == 0 { return "0¢" }
        return rounded > 0 ? "+\(rounded)¢" : "\(rounded)¢"
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)

                    Text(noteName ?? "Listening")
                        .font(TempoType.hudReadout)
                        .foregroundStyle(TempoTheme.viewfinderInk)
                }

                Spacer()

                Text(formattedCents)
                    .font(TempoType.hudReadout)
                    .foregroundStyle(statusColor)
            }

            Canvas { context, size in
                let midY = size.height / 2

                // ±25c guide lines
                for ratio in [0.25, 0.75] {
                    var guide = Path()
                    let y = size.height * ratio
                    guide.move(to: CGPoint(x: 0, y: y))
                    guide.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(guide, with: .color(TempoTheme.viewfinderInk.opacity(0.10)), lineWidth: 0.75)
                }

                // Center 0-cent target rail
                var centerRail = Path()
                centerRail.move(to: CGPoint(x: 0, y: midY))
                centerRail.addLine(to: CGPoint(x: size.width, y: midY))
                context.stroke(
                    centerRail,
                    with: .color(isInTune ? TempoTheme.viewfinderInTune.opacity(0.7) : TempoTheme.viewfinderInk.opacity(0.24)),
                    lineWidth: isInTune ? 1.5 : 1.0
                )

                // Continuous scrolling pitch ribbon (-50c to +50c)
                guard history.count >= 2 else { return }
                let stepX = size.width / CGFloat(max(1, history.count - 1))

                var currentPath = Path()
                var hasStarted = false

                for (index, maybeCents) in history.enumerated() {
                    guard let c = maybeCents else {
                        if hasStarted {
                            context.stroke(
                                currentPath,
                                with: .color(TempoTheme.viewfinderInk.opacity(0.85)),
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                            )
                            currentPath = Path()
                            hasStarted = false
                        }
                        continue
                    }

                    let clamped = min(50.0, max(-50.0, c))
                    let normalized = CGFloat(-clamped / 50.0) // sharp above center, flat below
                    let x = CGFloat(index) * stepX
                    let y = midY + normalized * (size.height * 0.42)
                    let point = CGPoint(x: x, y: y)

                    if !hasStarted {
                        currentPath.move(to: point)
                        hasStarted = true
                    } else {
                        currentPath.addLine(to: point)
                    }
                }

                if hasStarted {
                    context.stroke(
                        currentPath,
                        with: .color(statusColor),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                    )
                }

                // Live playhead dot on the right edge
                if let latest = history.last, let c = latest {
                    let clamped = min(50.0, max(-50.0, c))
                    let y = midY + CGFloat(-clamped / 50.0) * (size.height * 0.42)
                    let dotRect = CGRect(x: size.width - 5, y: y - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: dotRect), with: .color(statusColor))
                }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                .fill(TempoTheme.viewfinderBlack.opacity(0.62))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live pitch meter")
        .accessibilityValue(noteName.map { "\($0), \(formattedCents)" } ?? "Listening")
    }
}
