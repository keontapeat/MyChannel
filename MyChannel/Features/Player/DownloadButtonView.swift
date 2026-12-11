//
//  DownloadButtonView.swift
//  MyChannel
//
//  YouTube-style download action pill: Download / % / Downloaded / Expired / Paused.
//

import SwiftUI

struct DownloadButtonView: View {
    let video: Video
    let action: () -> Void

    @StateObject private var offlineService = OfflineDownloadService.shared

    @State private var isPressed: Bool = false
    @State private var pulseScale: CGFloat = 1.0

    private var downloadRecord: OfflineDownload? {
        offlineService.downloads.first { $0.videoId == video.id }
    }

    private var downloadState: DownloadState {
        if let download = downloadRecord {
            switch download.status {
            case .downloading, .queued:
                return .downloading(progress: download.progress)
            case .paused:
                return .paused(progress: download.progress)
            case .completed:
                if download.isExpired { return .expired }
                return .downloaded(expiresAt: download.expiresAt)
            case .failed:
                return .failed
            }
        }

        if offlineService.hasOfflineDownloadEntitlement {
            return .available
        }
        return .premiumRequired
    }
    
    enum DownloadState: Equatable {
        case available
        case downloading(progress: Double)
        case paused(progress: Double)
        case downloaded(expiresAt: Date)
        case expired
        case failed
        case premiumRequired
    }
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    downloadIcon
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(iconColor)
                        .scaleEffect(isPressed ? 0.9 : 1.0)

                    if case .downloading(let progress) = downloadState {
                        Circle()
                            .trim(from: 0, to: max(0.04, progress))
                            .stroke(iconColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 18, height: 18)
                    }
                }

                if case .downloading(let progress) = downloadState {
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                } else {
                    Text(downloadTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(backgroundFill)
            )
            .scaleEffect((isPressed ? 0.95 : 1.0) * pulseScale)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isPressed)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: pulseScale)
        }
        .buttonStyle(PillPressedButtonStyle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed { isPressed = true }
                }
                .onEnded { _ in
                    isPressed = false
                }
        )
        .onAppear {
            if case .downloading = downloadState {
                startPulseAnimation()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(downloadTitle) button")
    }
    
    private var backgroundFill: Color {
        AppTheme.Colors.surface
    }

    private var iconColor: Color {
        switch downloadState {
        case .downloaded:
            return AppTheme.Colors.textPrimary
        case .expired, .failed:
            return AppTheme.Colors.textSecondary
        default:
            return AppTheme.Colors.textSecondary
        }
    }
    
    private func startPulseAnimation() {
        withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
            pulseScale = 1.02
        }
    }
    
    @ViewBuilder
    private var downloadIcon: some View {
        switch downloadState {
        case .available, .premiumRequired:
            Image(systemName: "arrow.down.to.line")
        case .downloading:
            Image(systemName: "arrow.down.to.line")
        case .paused:
            Image(systemName: "pause.fill")
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill")
        case .expired:
            Image(systemName: "arrow.clockwise")
        case .failed:
            Image(systemName: "exclamationmark.circle")
        }
    }

    private var downloadTitle: String {
        switch downloadState {
        case .available, .premiumRequired:
            return "Download"
        case .downloading:
            return "Downloading"
        case .paused:
            return "Paused"
        case .downloaded:
            return "Downloaded"
        case .expired:
            return "Expired"
        case .failed:
            return "Retry"
        }
    }
}

