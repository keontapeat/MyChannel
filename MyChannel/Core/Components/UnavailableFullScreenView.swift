//
//  UnavailableFullScreenView.swift
//  MyChannel
//
//  Fallback destination for modal routes whose feature is gated off.
//  Presenting `EmptyView()` from a `sheet`/`fullScreenCover` builder still pushes a
//  blank screen on top of the app, and `onAppear` never fires on `EmptyView`, so the
//  user is stranded with no way back. Use this instead so there is always visible
//  content and a working dismiss control.
//

import SwiftUI

struct UnavailableFullScreenView: View {
    let title: String
    let message: String
    var systemImage: String = "clock.badge.questionmark"
    let onClose: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            AppTheme.Colors.background.ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.system(size: 48, weight: .regular))
                    .foregroundColor(AppTheme.Colors.textTertiary)

                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(.system(size: 15))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    HapticManager.shared.impact(style: .light)
                    close()
                } label: {
                    Text("Go Back")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.background)
                        .frame(maxWidth: 240)
                        .frame(height: 48)
                        .background(Capsule().fill(AppTheme.Colors.textPrimary))
                }
                .padding(.top, 8)
                .accessibilityLabel("Go back")
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .padding(.leading, 8)
            .accessibilityLabel("Close")
        }
        .accessibilityElement(children: .contain)
    }

    private func close() {
        onClose()
        dismiss()
    }
}

#Preview {
    UnavailableFullScreenView(
        title: "Live TV is unavailable",
        message: "This channel is not available in the current version of MyChannel.",
        onClose: {}
    )
}
