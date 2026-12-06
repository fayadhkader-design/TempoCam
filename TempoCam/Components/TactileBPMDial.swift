import SwiftUI

struct TactileBPMDial: View {
    @Binding var bpm: Int
    var range: ClosedRange<Int> = AppConstants.Audio.minBPM...AppConstants.Audio.maxBPM
    var darkSurface: Bool = false

    @State private var dragStartBPM: Int?

    private var inkPrimary: Color {
        darkSurface ? TempoTheme.viewfinderInk : TempoTheme.textPrimary
    }

    private var inkMuted: Color {
        darkSurface ? TempoTheme.viewfinderMuted : TempoTheme.textTertiary
    }

    private var accentColor: Color {
        darkSurface ? TempoTheme.viewfinderRec : TempoTheme.accent
    }

    var body: some View {
        VStack(spacing: TempoTheme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: TempoTheme.Spacing.sm) {
                Button {
                    adjust(by: -1)
                } label: {
                    Image(systemName: "minus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(inkPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Decrease tempo")

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(bpm)")
                        .font(TempoType.clockHero)
                        .foregroundStyle(inkPrimary)
                        .contentTransition(.numericText(value: Double(bpm)))
                        .animation(.snappy(duration: 0.14), value: bpm)

                    Text("BPM")
                        .font(TempoType.caption)
                        .foregroundStyle(inkMuted)
                }

                Spacer()

                Button {
                    adjust(by: 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(inkPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increase tempo")
            }

            GeometryReader { geo in
                let width = geo.size.width
                let centerX = width / 2
                let pixelsPerBPM: CGFloat = 10

                ZStack {
                    Canvas { context, size in
                        let visibleSpan = Int((size.width / pixelsPerBPM) / 2) + 4
                        let minTick = max(range.lowerBound, bpm - visibleSpan)
                        let maxTick = min(range.upperBound, bpm + visibleSpan)

                        for tick in minTick...maxTick {
                            let delta = CGFloat(tick - bpm)
                            let x = centerX + delta * pixelsPerBPM
                            let isMajor = tick % 10 == 0
                            let isMid = tick % 5 == 0
                            let height: CGFloat = isMajor ? 22 : (isMid ? 14 : 9)
                            let distanceRatio = min(1.0, abs(x - centerX) / max(1, centerX))
                            let alpha = max(0.08, (isMajor ? 0.65 : 0.32) * (1.0 - distanceRatio * 0.85))

                            var path = Path()
                            path.move(to: CGPoint(x: x, y: size.height - height))
                            path.addLine(to: CGPoint(x: x, y: size.height))
                            context.stroke(
                                path,
                                with: .color(inkPrimary.opacity(alpha)),
                                lineWidth: isMajor ? 1.5 : 1.0
                            )
                        }
                    }

                    // Center etched needle
                    Rectangle()
                        .fill(accentColor)
                        .frame(width: 2, height: 28)
                        .position(x: centerX, y: 18)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if dragStartBPM == nil {
                                dragStartBPM = bpm
                            }
                            let start = dragStartBPM ?? bpm
                            let stepDelta = Int((-value.translation.width / pixelsPerBPM).rounded())
                            let next = min(range.upperBound, max(range.lowerBound, start + stepDelta))
                            if next != bpm {
                                bpm = next
                                HapticsManager.tick()
                            }
                        }
                        .onEnded { _ in
                            dragStartBPM = nil
                        }
                )
            }
            .frame(height: 36)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tempo")
        .accessibilityValue("\(bpm) beats per minute")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(by: 2)
            case .decrement: adjust(by: -2)
            @unknown default: break
            }
        }
    }

    private func adjust(by delta: Int) {
        let next = min(range.upperBound, max(range.lowerBound, bpm + delta))
        guard next != bpm else { return }
        bpm = next
        HapticsManager.tick()
    }
}
