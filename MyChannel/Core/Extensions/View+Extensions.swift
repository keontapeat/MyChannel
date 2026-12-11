//
//  View+Extensions.swift
//  MyChannel
//
//  Created by AI Assistant on 7/9/25.
//

import SwiftUI

extension View {
    /// Crops a thumbnail into a fixed slot. Call this on the image container, after
    /// `.resizable().scaledToFill()`, and before badges. A portrait photo must never
    /// expand the card.
    /// Reserves two title lines so a short title cannot shrink the card and
    /// shift the thumbnail in a horizontal row.
    func videoTitleSlot(width: CGFloat, height: CGFloat = 36) -> some View {
        self
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .frame(width: width, height: height, alignment: .topLeading)
    }

    func thumbnailCrop(width: CGFloat, height: CGFloat, cornerRadius: CGFloat = 12) -> some View {
        self
            // Overscan so a 1px encoder bar or a subpixel gap cannot show as a
            // black edge on a light thumbnail.
            .frame(width: width + 6, height: height + 6)
            .frame(width: width, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Same edge crop as `thumbnailCrop` when the slot size comes from the parent.
    /// Profile list rows are much smaller than Home cards, so a bar Home already
    /// hides still shows until this overscan is applied.
    func thumbnailOverscan() -> some View {
        GeometryReader { geo in
            self
                .frame(width: geo.size.width + 8, height: geo.size.height + 8)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
        .clipped()
    }

    /// Applies a subtle press animation
    func pressAnimation() -> some View {
        self
            .scaleEffect(1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: UUID())
    }
    
    /// Safely applies presentationBackgroundInteraction for iOS 16.4+
    @ViewBuilder
    func safePresentationBackgroundInteraction() -> some View {
        if #available(iOS 16.4, *) {
            self.presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.6)))
        } else {
            self
        }
    }
}

// MARK: - Profile Scroll Offset Preference Key
struct ProfileScrollOffsetPreferenceKey: PreferenceKey {
    typealias Value = CGFloat
    static var defaultValue: CGFloat = 0
    
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Safe View Wrapper
struct SafeViewWrapper<Content: View, Fallback: View>: View {
    let content: () -> Content
    let fallback: () -> Fallback
    
    @State private var hasError = false
    
    init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.content = content
        self.fallback = fallback
    }
    
    var body: some View {
        Group {
            if hasError {
                fallback()
                    .onAppear {
                        print("⚠️ SafeViewWrapper: Fallback view displayed")
                    }
            } else {
                content()
                    .onAppear {
                        hasError = false
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ViewError"))) { _ in
            hasError = true
        }
    }
}

// MARK: - Profile Retry Button Style
struct ProfileRetryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(
                Capsule()
                    .fill(AppTheme.Colors.primary)
                    .shadow(color: AppTheme.Colors.primary.opacity(0.3), radius: 8, x: 0, y: 4)
            )
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Notification Names Extension
extension Notification.Name {
    static let flicksResetToFirst = Notification.Name("FlicksResetToFirst")
    /// Post when user leaves Flicks tab so in-feed players pause (stops audio when switching tabs).
    static let pauseFlicksPlayback = Notification.Name("PauseFlicksPlayback")
    static let homeScrollToTop = Notification.Name("HomeScrollToTop")
    static let searchClearAndReset = Notification.Name("SearchClearAndReset")
    static let updateProfileData = Notification.Name("updateProfileData")
    static let profileSettingsChanged = Notification.Name("profileSettingsChanged")
}