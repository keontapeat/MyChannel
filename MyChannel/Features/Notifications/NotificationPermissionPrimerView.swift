import SwiftUI
import UserNotifications

/// Guideline 4.5.4 — shown BEFORE the system notification permission dialog.
/// Gives the user full context about what kinds of notifications they will receive
/// so they can make an informed choice when the OS-level dialog appears.
struct NotificationPermissionPrimerView: View {
    @Environment(\.dismiss) private var dismiss

    /// Called when the user taps "Turn on Notifications" → triggers the OS dialog.
    var onEnable: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Handle bar
            Capsule()
                .fill(Color(.systemGray4))
                .frame(width: 40, height: 4)
                .padding(.top, 12)

            ScrollView {
                VStack(spacing: 28) {
                    // Icon
                    ZStack {
                        Circle()
                            .fill(AppTheme.Colors.primary.opacity(0.12))
                            .frame(width: 90, height: 90)
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(AppTheme.Colors.primary)
                    }
                    .padding(.top, 32)

                    // Headline
                    VStack(spacing: 8) {
                        Text("Stay in the loop")
                            .font(.system(size: 26, weight: .bold))
                            .multilineTextAlignment(.center)
                        Text("Enable notifications to get alerts that matter — and nothing that doesn't.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    // Feature list
                    VStack(alignment: .leading, spacing: 16) {
                        PrimerRow(
                            icon: "play.rectangle.fill",
                            color: .red,
                            title: "New uploads",
                            detail: "Notified when creators you follow post a video"
                        )
                        PrimerRow(
                            icon: "antenna.radiowaves.left.and.right",
                            color: .orange,
                            title: "Live streams",
                            detail: "Know the moment your favourites go live"
                        )
                        PrimerRow(
                            icon: "bubble.left.and.bubble.right.fill",
                            color: AppTheme.Colors.primary,
                            title: "Comments & replies",
                            detail: "See when someone responds to your activity"
                        )
                        PrimerRow(
                            icon: "person.badge.plus.fill",
                            color: .green,
                            title: "New subscribers",
                            detail: "Celebrate every new person who follows you"
                        )
                    }
                    .padding(.horizontal, 24)

                    // CTA
                    VStack(spacing: 12) {
                        Button {
                            Task { await onEnable() }
                        } label: {
                            Text("Turn on Notifications")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(AppTheme.Colors.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .padding(.horizontal, 24)

                        Button("Maybe Later") {
                            dismiss()
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 40)
                }
            }
        }
        .background(Color(.systemBackground))
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }
}

// MARK: - Supporting row

private struct PrimerRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(color.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
    }
}

#Preview {
    NotificationPermissionPrimerView {
        // preview no-op
    }
}
