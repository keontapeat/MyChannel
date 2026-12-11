//
//  OnboardingView.swift
//  MyChannel
//
//  Created by AI Assistant on 8/12/25.
//

import SwiftUI

// MARK: - OnboardingView
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var didCompleteOnboarding: Bool
    @State private var hasAppeared = false

    static let seenKey = "mychannel.welcomePosterSeen.v1"
    private static let posterName = "72F4FD19-6FD3-4536-A54A-B7D00FE2C58E"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            poster
                .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.96)
                .opacity(hasAppeared || reduceMotion ? 1 : 0)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard !reduceMotion else {
                hasAppeared = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                hasAppeared = true
            }
        }
    }

    private var poster: some View {
        Group {
            if let image = Self.posterImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityHidden(true)
                    .overlay { getStartedHitTarget }
            } else {
                fallbackPoster
            }
        }
    }

    /// The red Get Started pill is drawn in the artwork, low and centered.
    /// The tap target stays on that pill and is at least 52pt tall.
    private var getStartedHitTarget: some View {
        GeometryReader { geo in
            let height = max(52, geo.size.height * 0.16)
            Button(action: complete) {
                Color.clear
                    .frame(width: geo.size.width * 0.72, height: height)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .position(
                x: geo.size.width / 2,
                y: geo.size.height * 0.793
            )
            .accessibilityLabel("Get Started")
            .accessibilityHint("Opens MyChannel")
        }
    }

    private var fallbackPoster: some View {
        VStack(spacing: 20) {
            Text("Welcome to MyChannel")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            Text("WATCH  •  UPLOAD  •  STREAM  •  EARN")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Button(action: complete) {
                Text("Get Started")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 240)
                    .frame(height: 52)
                    .background(AppTheme.Colors.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Get Started")
        }
    }

    private static var posterImage: UIImage? {
        if let image = UIImage(named: posterName) { return image }
        let url = Bundle.main.url(forResource: posterName, withExtension: "PNG")
            ?? Bundle.main.url(forResource: posterName, withExtension: "png")
        return url.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    private func complete() {
        HapticManager.shared.impact(style: .medium)
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        UserDefaults.standard.set(true, forKey: "didCompleteOnboarding")
        didCompleteOnboarding = true
        dismiss()
    }
}

#Preview("Onboarding") {
    OnboardingView(didCompleteOnboarding: .constant(false))
        .preferredColorScheme(.dark)
}


