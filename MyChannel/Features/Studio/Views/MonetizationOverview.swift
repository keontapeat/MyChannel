import SwiftUI
import AVKit
import Combine

// MARK: - Monetization Overview
struct MonetizationOverviewView: View {
    @EnvironmentObject private var appState: AppState
    @State private var ledger: NuclearEarnings?
    @State private var breakdown: CreatorRevenueBreakdown?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                HStack(spacing: 16) {
                    RevenueCard(
                        title: "Total Revenue",
                        amount: ledger?.totalEarnings ?? 0,
                        change: 0,
                        icon: "dollarsign.circle.fill",
                        color: .green,
                        showChange: false
                    )

                    RevenueCard(
                        title: "This Month",
                        amount: ledger?.thisMonthEarnings ?? 0,
                        change: 0,
                        icon: "calendar.circle.fill",
                        color: .blue,
                        showChange: false
                    )
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Revenue Sources")
                        .font(.headline)
                        .padding(.horizontal)

                    sourceRow("Ads", amount: breakdown?.adRevenue ?? 0, icon: "play.rectangle.fill", color: .red)
                    sourceRow("Memberships", amount: breakdown?.membershipRevenue ?? 0, icon: "person.badge.plus.fill", color: .blue)
                    sourceRow("Super Chat", amount: breakdown?.tipRevenue ?? 0, icon: "heart.fill", color: .pink)
                    sourceRow("Merchandise", amount: breakdown?.merchandiseRevenue ?? 0, icon: "bag.fill", color: .orange)
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Set up earning")
                        .font(.headline)
                    Text("Use the Ads, Memberships, Merchandise, and Super Chat tabs to turn each source on. Amounts here come from your creator ledger.")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
            .padding()
        }
        .task { await loadLedger() }
    }

    private func sourceRow(_ title: String, amount: Double, icon: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(title)
            Spacer()
            Text("$\(String(format: "%.2f", amount))")
                .fontWeight(.semibold)
        }
        .padding(.horizontal)
    }

    private func loadLedger() async {
        guard let creatorId = appState.currentUser?.id, !creatorId.isEmpty else { return }
        let loaded = await NuclearAdMonetizationService.shared.getCreatorEarnings(creatorId: creatorId)
        let earnings = try? await CreatorEconomyService.shared.getCreatorEarnings(for: creatorId)
        await MainActor.run {
            ledger = loaded
            breakdown = earnings?.revenueBreakdown
        }
    }
}

