//
//  YouTubeDownloadsHeader.swift
//  MyChannel
//
//  Exact YouTube iOS Downloads chrome: circular back + clustered
//  Cast / Search / Settings / More capsule.
//

import SwiftUI

struct YouTubeDownloadsHeader: View {
    var onBack: () -> Void
    var onSearch: () -> Void
    var onSettings: () -> Void
    var searchActive: Bool
    var showCast: Bool = true
    @ViewBuilder var moreMenu: () -> AnyView

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .accessibilityLabel("Back")

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                if showCast {
                    AirPlayRoutePickerView()
                        .frame(width: 36, height: 36)
                        .accessibilityLabel("Cast")
                }

                headerButton(
                    systemName: searchActive ? "xmark" : "magnifyingglass",
                    label: searchActive ? "Close search" : "Search downloads",
                    action: onSearch
                )

                headerButton(
                    systemName: "gearshape",
                    label: "Download settings",
                    action: onSettings
                )

                moreMenu()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.12))
            )
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func headerButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
        }
        .accessibilityLabel(label)
    }
}

struct YouTubeDownloadSnackBar: View {
    let title: String
    var actionTitle: String = "See downloads"
    var onAction: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(.white)

            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)

            Spacer()

            Button(actionTitle) {
                HapticManager.shared.impact(style: .light)
                onAction()
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.white)
            .textCase(.uppercase)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(white: 0.16))
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(actionTitle)")
        .onTapGesture { onDismiss() }
    }
}

struct OfflineWatchBanner: View {
    var onOpenDownloads: (() -> Void)? = nil

    var body: some View {
        Button {
            onOpenDownloads?()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 14, weight: .semibold))
                Text("You're offline. Showing downloads")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                if onOpenDownloads != nil {
                    Text("View")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("You're offline. Showing downloads")
    }
}

#Preview {
    VStack {
        YouTubeDownloadsHeader(
            onBack: {},
            onSearch: {},
            onSettings: {},
            searchActive: false,
            moreMenu: {
                AnyView(
                    Image(systemName: "ellipsis")
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                )
            }
        )
        Spacer()
        YouTubeDownloadSnackBar(title: "Downloading video", onAction: {}, onDismiss: {})
    }
    .background(Color.black)
    .preferredColorScheme(.dark)
}
