//
//  VideoDownloadBadge.swift
//  MyChannel
//
//  YouTube thumbnail download indicator + long-press Download actions.
//  Overlay sits bottom-leading (duration stays bottom-trailing).
//

import SwiftUI

struct VideoDownloadBadge: View {
    let videoId: String
    @ObservedObject private var service = OfflineDownloadService.shared

    private var record: OfflineDownload? {
        service.downloads.first { $0.videoId == videoId && $0.status != .failed }
    }

    var body: some View {
        Group {
            if let record {
                badge(for: record)
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .allowsHitTesting(false)
                    .accessibilityLabel(accessibility(for: record))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: record?.status)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: record?.progress)
    }

    @ViewBuilder
    private func badge(for record: OfflineDownload) -> some View {
        switch record.status {
        case .downloading, .queued:
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.75))
                    .frame(width: 22, height: 22)
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: 2)
                    .frame(width: 14, height: 14)
                Circle()
                    .trim(from: 0, to: max(0.06, record.progress))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 14, height: 14)
            }
        case .paused:
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.75))
                    .frame(width: 22, height: 22)
                Image(systemName: "pause.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white)
            }
        case .completed:
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.75))
                    .frame(width: 22, height: 22)
                Image(systemName: record.isExpired ? "exclamationmark" : "arrow.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
            }
        case .failed:
            EmptyView()
        }
    }

    private func accessibility(for record: OfflineDownload) -> String {
        switch record.status {
        case .downloading, .queued: return "Downloading \(Int(record.progress * 100)) percent"
        case .paused: return "Download paused"
        case .completed: return record.isExpired ? "Download expired" : "Downloaded"
        case .failed: return "Download failed"
        }
    }
}

struct YouTubeDownloadButton: View {
    let video: Video
    @ObservedObject private var service = OfflineDownloadService.shared
    @State private var showingQuality = false
    @State private var showingGate = false
    @State private var showingCellular = false

    private var record: OfflineDownload? {
        service.downloads.first { $0.videoId == video.id }
    }

    var body: some View {
        Button {
            handleTap()
        } label: {
            Group {
                if let record, record.status == .downloading || record.status == .queued {
                    ZStack {
                        Circle()
                            .stroke(AppTheme.Colors.textSecondary.opacity(0.3), lineWidth: 2)
                        Circle()
                            .trim(from: 0, to: max(0.06, record.progress))
                            .stroke(AppTheme.Colors.textPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 22, height: 22)
                } else {
                    Image(systemName: iconName)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .sheet(isPresented: $showingQuality) {
            DownloadQualitySheet(video: video)
                .presentationDetents([.height(520)])
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingGate) {
            DownloadPremiumGateSheet(video: video) {
                showingGate = false
                NotificationCenter.default.post(name: .navigateToPremium, object: nil)
            }
            .presentationDetents([.height(480)])
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingCellular) {
            DownloadCellularSheet(
                onDownloadAnyway: {
                    showingCellular = false
                    service.allowNextDownloadOverCellular = true
                    Task { _ = try? await service.downloadVideoResolvingURL(video) }
                },
                onNotNow: { showingCellular = false }
            )
            .presentationDetents([.height(360)])
            .preferredColorScheme(.dark)
        }
    }

    private var iconName: String {
        guard let record else { return "arrow.down.to.line" }
        switch record.status {
        case .completed: return record.isExpired ? "arrow.clockwise" : "arrow.down.circle.fill"
        case .paused: return "play.circle"
        case .failed: return "exclamationmark.circle"
        default: return "arrow.down.to.line"
        }
    }

    private var label: String {
        guard let record else { return "Download" }
        switch record.status {
        case .completed: return record.isExpired ? "Renew download" : "Downloaded"
        case .downloading, .queued: return "Downloading"
        case .paused: return "Resume download"
        case .failed: return "Retry download"
        }
    }

    private func handleTap() {
        HapticManager.shared.impact(style: .medium)
        if !service.hasOfflineDownloadEntitlement {
            showingGate = true
            return
        }
        if service.downloadOnlyOnWiFi && !service.isOnWiFiConnection {
            showingCellular = true
            return
        }
        if let record {
            switch record.status {
            case .completed where record.isExpired:
                Task { await service.renewDownload(record.id) }
            case .paused:
                Task { await service.resumeDownload(record.id) }
            case .failed:
                showingQuality = true
            case .completed:
                Task { try? await service.deleteDownload(record.id) }
            case .downloading, .queued:
                Task { await service.pauseDownload(record.id) }
            }
            return
        }
        if service.alwaysAskDownloadQuality {
            showingQuality = true
        } else {
            Task { _ = try? await service.downloadVideoResolvingURL(video) }
        }
    }
}

struct YouTubeDownloadContextMenu: ViewModifier {
    let video: Video
    @ObservedObject private var service = OfflineDownloadService.shared
    @State private var showingQuality = false
    @State private var showingGate = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let record = service.downloads.first(where: { $0.videoId == video.id }) {
                    if record.status == .completed && !record.isExpired {
                        Button {
                            if let playable = service.offlinePlaybackVideo(for: video.id) {
                                NotificationCenter.default.post(name: .openVideoFromHistory, object: playable)
                            }
                        } label: {
                            Label("Play offline", systemImage: "play.fill")
                        }
                        Button(role: .destructive) {
                            Task { try? await service.deleteDownload(record.id) }
                        } label: {
                            Label("Remove download", systemImage: "trash")
                        }
                    } else if record.isExpired || record.status == .failed {
                        Button {
                            Task { await service.renewDownload(record.id) }
                        } label: {
                            Label("Renew download", systemImage: "arrow.clockwise")
                        }
                    } else if record.status == .paused {
                        Button {
                            Task { await service.resumeDownload(record.id) }
                        } label: {
                            Label("Resume download", systemImage: "play.circle")
                        }
                    } else {
                        Button {
                            Task { await service.cancelDownload(videoId: video.id) }
                        } label: {
                            Label("Cancel download", systemImage: "xmark")
                        }
                    }
                } else {
                    Button {
                        if !service.hasOfflineDownloadEntitlement {
                            showingGate = true
                        } else if service.alwaysAskDownloadQuality {
                            showingQuality = true
                        } else {
                            Task { _ = try? await service.downloadVideoResolvingURL(video) }
                        }
                    } label: {
                        Label("Download", systemImage: "arrow.down.to.line")
                    }
                }
            }
            .sheet(isPresented: $showingQuality) {
                DownloadQualitySheet(video: video)
                    .presentationDetents([.height(520)])
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showingGate) {
                DownloadPremiumGateSheet(video: video) {
                    showingGate = false
                    NotificationCenter.default.post(name: .navigateToPremium, object: nil)
                }
                .presentationDetents([.height(480)])
                .preferredColorScheme(.dark)
            }
    }
}

extension View {
    func youtubeDownloadBadge(videoId: String) -> some View {
        overlay { VideoDownloadBadge(videoId: videoId) }
    }

    func youtubeDownloadMenu(for video: Video) -> some View {
        modifier(YouTubeDownloadContextMenu(video: video))
    }

    @ViewBuilder
    func youtubeDownloadMenu(for video: Video?) -> some View {
        if let video {
            modifier(YouTubeDownloadContextMenu(video: video))
        } else {
            self
        }
    }
}

struct OfflineHomeDownloadsSection: View {
    @ObservedObject private var service = OfflineDownloadService.shared
    var onSeeAll: () -> Void

    var body: some View {
        if service.completedDownloads.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Downloads")
                        .font(.system(size: 18, weight: .bold))
                    Spacer()
                    Button("See all", action: onSeeAll)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                }
                .padding(.horizontal, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(service.completedDownloads.prefix(12)) { download in
                            Button {
                                if let video = service.offlinePlaybackVideo(for: download.videoId) {
                                    NotificationCenter.default.post(name: .openVideoFromHistory, object: video)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    AppAsyncImage(url: URL(string: download.thumbnailURL)) { image in
                                        image.resizable().scaledToFill()
                                            .thumbnailCrop(width: 160, height: 90, cornerRadius: 8)
                                    } placeholder: {
                                        Rectangle().fill(AppTheme.Colors.surface)
                                            .frame(width: 160, height: 90)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .youtubeDownloadBadge(videoId: download.videoId)
                                    .overlay(alignment: .bottom) {
                                        watchBar(for: download.videoId)
                                    }

                                    Text(download.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(AppTheme.Colors.textPrimary)
                                        .lineLimit(2)
                                        .frame(width: 160, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(download.title)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func watchBar(for videoId: String) -> some View {
        let fraction = WatchProgressService.shared.progress[videoId]?.completionPct ?? 0
        if fraction > 0.02 && fraction < 0.95 {
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.red)
                    .frame(width: geo.size.width * fraction, height: 3)
            }
            .frame(height: 3)
        }
    }
}

#Preview {
    ZStack {
        Color.black
        RoundedRectangle(cornerRadius: 12)
            .fill(Color.gray)
            .frame(width: 160, height: 90)
            .youtubeDownloadBadge(videoId: "preview")
    }
}
