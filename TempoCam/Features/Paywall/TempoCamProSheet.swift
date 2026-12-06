import SwiftUI

struct TempoCamProSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ProEntitlementManager.self) private var entitlement

    var reason: String?

    @State private var selectedPlan: ProPlanOption = .annual

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TempoTheme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.sm) {
                        Text("TempoCam Pro")
                            .font(TempoType.displayTitle)
                            .tracking(-0.4)
                            .foregroundStyle(TempoTheme.textPrimary)

                        Text(reason ?? "Unlimited repertoire tracking and clean, watermark-free Day 1 vs. Day N reels.")
                            .font(TempoType.body)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                    .padding(.top, 8)

                    // Restrained capability rows (bare SF Symbols, zero colored circles)
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                        featureRow(
                            symbol: "music.note.list",
                            title: "Unlimited pieces",
                            detail: "Track every song, riff, and vocal piece in parallel."
                        )
                        featureRow(
                            symbol: "film.stack",
                            title: "Watermark-free 9:16 reels",
                            detail: "Export crisp split-screen and stacked progress reels ready to post."
                        )
                        featureRow(
                            symbol: "tuningfork",
                            title: "Full intonation & session history",
                            detail: "Keep every take, Day 1 Ghost frame, and active-playing log locally."
                        )
                    }
                    .padding(TempoTheme.Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                            .fill(TempoTheme.surface)
                    )

                    // StoreKit 2 Plan Selector
                    VStack(spacing: 10) {
                        ForEach(ProPlanOption.allCases) { plan in
                            Button {
                                HapticsManager.tick()
                                selectedPlan = plan
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: selectedPlan == plan ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selectedPlan == plan ? TempoTheme.accent : TempoTheme.textTertiary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(plan.title)
                                                .font(TempoType.rowTitle)
                                                .foregroundStyle(TempoTheme.textPrimary)
                                            if plan == .annual {
                                                Text("7 days free")
                                                    .font(TempoType.micro)
                                                    .foregroundStyle(TempoTheme.inTune)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Capsule().fill(TempoTheme.inTune.opacity(0.14)))
                                            }
                                        }
                                        Text(plan.subtitle)
                                            .font(TempoType.caption)
                                            .foregroundStyle(TempoTheme.textSecondary)
                                    }

                                    Spacer()

                                    Text(entitlement.displayPrice(for: plan))
                                        .font(TempoType.metricCompact)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                }
                                .padding(TempoTheme.Spacing.md)
                                .background(
                                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                        .fill(TempoTheme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                .stroke(
                                                    selectedPlan == plan ? TempoTheme.accent : TempoTheme.divider,
                                                    lineWidth: selectedPlan == plan ? 1.5 : 0.75
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Primary StoreKit CTA
                    VStack(spacing: 10) {
                        Button {
                            Task {
                                let success = await entitlement.purchase(plan: selectedPlan)
                                if success {
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if entitlement.isPurchasing {
                                    ProgressView().tint(.white)
                                }
                                Text(selectedPlan == .annual ? "Start 7-Day Free Trial" : "Subscribe Monthly")
                                    .font(TempoType.rowTitle)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                    .fill(TempoTheme.accent)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(entitlement.isPurchasing)

                        if let msg = entitlement.statusMessage {
                            Text(msg)
                                .font(TempoType.caption)
                                .foregroundStyle(TempoTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }

                        Button("Restore Purchases") {
                            Task { await entitlement.restorePurchases() }
                        }
                        .font(TempoType.caption.weight(.medium))
                        .foregroundStyle(TempoTheme.textSecondary)
                        .padding(.top, 2)

                        Text("Payment is charged to your Apple Account at confirmation or end of the 7-day trial. Renews automatically unless cancelled at least 24 hours before renewal in Settings.")
                            .font(TempoType.micro)
                            .foregroundStyle(TempoTheme.textTertiary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, TempoTheme.Spacing.md)
                .padding(.bottom, TempoTheme.Spacing.xl)
            }
            .background(TempoTheme.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(TempoTheme.textPrimary)
                .frame(width: 24, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                Text(detail)
                    .font(TempoType.caption)
                    .foregroundStyle(TempoTheme.textSecondary)
            }
        }
    }
}
