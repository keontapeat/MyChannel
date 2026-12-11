//
//  DownloadQualitySheet.swift
//  MyChannel
//
//  YouTube Premium-style download quality selection sheet
//

import SwiftUI

/// YouTube-style download quality bottom sheet: Standard / Higher / Best.
struct DownloadQualitySheet: View {
    let video: Video
    @Environment(\.dismiss) private var dismiss
    @StateObject private var offlineService = OfflineDownloadService.shared
    @State private var selectedQuality: DownloadQuality = .high
    @State private var isStarting: Bool = false
    @State private var showingError: Bool = false
    @State private var errorMessage: String = ""
    @State private var showingPremiumAlert: Bool = false
    @State private var showingCellularSheet: Bool = false

    private let pickerQualities: [DownloadQuality] = [.medium, .high, .hd]

    var body: some View {
        VStack(spacing: 0) {
            header
            videoInfoHeader
            qualitySelectionSection
            wifiToggle
            expirationNote
            downloadButton
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .onAppear {
            let saved = offlineService.downloadQuality
            if pickerQualities.contains(saved) {
                selectedQuality = saved
            } else if saved == .low {
                selectedQuality = .medium
            } else {
                selectedQuality = .hd
            }
        }
        .alert("Plus required", isPresented: $showingPremiumAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Try Plus Free") {
                NotificationCenter.default.post(name: .navigateToPremium, object: nil)
                dismiss()
            }
        } message: {
            Text("Offline downloads are available with MyChannel Plus. Upgrade to download videos and watch without internet.")
        }
        .alert("Couldn't download", isPresented: $showingError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
        .accessibilityLabel("Download quality")
        .sheet(isPresented: $showingCellularSheet) {
            DownloadCellularSheet(
                onDownloadAnyway: {
                    showingCellularSheet = false
                    offlineService.allowNextDownloadOverCellular = true
                    Task { await startDownload() }
                },
                onNotNow: { showingCellularSheet = false }
            )
            .presentationDetents([.height(360)])
            .preferredColorScheme(.dark)
        }
    }
    
    private var header: some View {
        HStack {
            Text("Download")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var videoInfoHeader: some View {
        HStack(spacing: 12) {
            AppAsyncImage(url: URL(string: video.thumbnailURL)) { img in
                img.resizable().scaledToFill()
                    .thumbnailCrop(width: 120, height: 68, cornerRadius: 8)
            } placeholder: {
                Color.white.opacity(0.08)
                    .frame(width: 120, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text(video.creator.displayName)
                    .font(.system(size: 13))
                    .foregroundColor(Color.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title), \(video.creator.displayName)")
    }

    private var qualitySelectionSection: some View {
        VStack(spacing: 0) {
            ForEach(pickerQualities, id: \.self) { quality in
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        selectedQuality = quality
                    }
                    HapticManager.shared.impact(style: .light)
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .stroke(selectedQuality == quality ? Color.white : Color.white.opacity(0.35), lineWidth: 2)
                                .frame(width: 22, height: 22)
                            if selectedQuality == quality {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 12, height: 12)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(quality.youtubePickerLabel)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.white)

                            if let subtitle = quality.youtubePickerSubtitle {
                                Text(subtitle)
                                    .font(.system(size: 13))
                                    .foregroundColor(Color.white.opacity(0.5))
                            }
                        }

                        Spacer()

                        Text(ByteCountFormatter.string(
                            fromByteCount: quality.estimatedBytes(forDuration: video.duration),
                            countStyle: .file
                        ))
                        .font(.system(size: 13))
                        .foregroundColor(Color.white.opacity(0.45))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(quality.youtubePickerLabel)\(quality.youtubePickerSubtitle.map { ", \($0)" } ?? "")")
                .accessibilityAddTraits(selectedQuality == quality ? .isSelected : [])
            }
        }
        .padding(.top, 4)
    }

    private var wifiToggle: some View {
        Toggle(isOn: $offlineService.downloadOnlyOnWiFi) {
            Text("Download over Wi-Fi only")
                .font(.system(size: 15))
                .foregroundColor(.white)
        }
        .tint(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .accessibilityLabel("Download over Wi-Fi only")
    }

    private var expirationNote: some View {
        Text("Downloads expire after 30 days. They refresh automatically over Wi-Fi.")
            .font(.system(size: 12))
            .foregroundColor(Color.white.opacity(0.4))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
    }

    private var downloadButton: some View {
        Button {
            Task { await startDownload() }
        } label: {
            HStack(spacing: 8) {
                if isStarting {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.black)
                }
                Text(isStarting ? "Starting…" : "Download")
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.white)
            .clipShape(Capsule())
        }
        .disabled(isStarting)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .accessibilityLabel("Download")
    }
    
    private func startDownload() async {
        guard offlineService.hasOfflineDownloadEntitlement else {
            showingPremiumAlert = true
            return
        }

        if offlineService.downloadOnlyOnWiFi && !offlineService.isOnWiFiConnection {
            showingCellularSheet = true
            return
        }

        if offlineService.isVideoAvailableOffline(video.id) {
            errorMessage = "This video is already downloaded."
            showingError = true
            return
        }

        isStarting = true
        offlineService.downloadQuality = selectedQuality

        do {
            _ = try await offlineService.downloadVideoResolvingURL(video, quality: selectedQuality)
            HapticManager.shared.notification(type: .success)
            dismiss()
        } catch let error as OfflineDownloadError where error == .wifiRequired {
            isStarting = false
            showingCellularSheet = true
        } catch {
            isStarting = false
            errorMessage = error.localizedDescription
            showingError = true
        }
    }
}

