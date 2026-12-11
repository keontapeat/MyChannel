//
//  DownloadsPlusPaywallView.swift
//  MyChannel
//
//  YouTube Downloads tab paywall — pixel-matched to YouTube Premium's
//  "Download videos to watch offline" empty state.
//

import SwiftUI

struct DownloadsPlusPaywallView: View {
    var onTryPlus: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            heroIcon
                .padding(.bottom, 24)

            Text("Download videos to watch offline")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .accessibilityAddTraits(.isHeader)

            Text("Get MyChannel Plus to download videos and watch them anywhere, anytime - even without internet.")
                .font(.system(size: 15))
                .foregroundColor(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
                .padding(.top, 10)

            VStack(alignment: .leading, spacing: 22) {
                featureRow(icon: "arrow.down.circle", title: "Download unlimited videos")
                featureRow(icon: "wifi.slash", title: "Watch without internet")
                featureRow(icon: "paperplane", title: "Ad-free viewing")
                featureRow(icon: nil, title: "HD quality downloads")
            }
            .padding(.top, 36)
            .padding(.horizontal, 40)
            .frame(maxWidth: 420, alignment: .leading)

            Button {
                HapticManager.shared.impact(style: .medium)
                onTryPlus()
            } label: {
                Text("Try Plus Free")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.white)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .accessibilityLabel("Try MyChannel Plus free")
            .accessibilityHint("Opens MyChannel Plus subscription")

            Text("Cancel anytime in Settings.")
                .font(.system(size: 13))
                .foregroundColor(Color.white.opacity(0.45))
                .padding(.top, 16)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var heroIcon: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: 80, height: 80)

            Image(systemName: "arrow.down")
                .font(.system(size: 32, weight: .semibold))
                .foregroundColor(.black)
        }
        .accessibilityHidden(true)
    }

    private func featureRow(icon: String?, title: String) -> some View {
        HStack(spacing: 16) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            } else {
                Color.clear
                    .frame(width: 28, height: 28)
            }

            Text(title)
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(.white)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}

#Preview {
    DownloadsPlusPaywallView(onTryPlus: {})
        .preferredColorScheme(.dark)
}
