//
//  DownloadPremiumGateSheet.swift
//  MyChannel
//
//  YouTube in-player download sheets: Plus gate + cellular override.
//

import SwiftUI

struct DownloadPremiumGateSheet: View {
    let video: Video
    var onTryPlus: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 16)

            AppAsyncImage(url: URL(string: video.thumbnailURL)) { image in
                image.resizable().scaledToFill()
                    .thumbnailCrop(width: 160, height: 90, cornerRadius: 8)
            } placeholder: {
                Color.white.opacity(0.08)
                    .frame(width: 160, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding(.bottom, 16)

            Text("Download this video")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text("Get MyChannel Plus to download videos and watch them anywhere, even without internet.")
                .font(.system(size: 14))
                .foregroundColor(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 14) {
                gateRow(icon: "arrow.down.circle", text: "Download unlimited videos")
                gateRow(icon: "wifi.slash", text: "Watch without internet")
                gateRow(icon: "play.slash", text: "Ad-free viewing")
            }
            .padding(.top, 24)
            .padding(.horizontal, 32)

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
            .padding(.top, 28)
            .accessibilityLabel("Try MyChannel Plus free")

            Button("No thanks") {
                dismiss()
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(Color.white.opacity(0.55))
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }

    private func gateRow(icon: String, text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(.white)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 15))
                .foregroundColor(.white)
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}

struct DownloadCellularSheet: View {
    var onDownloadAnyway: () -> Void
    var onNotNow: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 20)

            Image(systemName: "wifi.slash")
                .font(.system(size: 36, weight: .medium))
                .foregroundColor(.white)
                .padding(.bottom, 16)

            Text("Can't download over cellular")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Text("You're set to download over Wi-Fi only. Download this video using cellular data, or wait until you're on Wi-Fi.")
                .font(.system(size: 14))
                .foregroundColor(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .padding(.top, 8)

            Button {
                HapticManager.shared.impact(style: .medium)
                onDownloadAnyway()
            } label: {
                Text("Download anyway")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.white)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .accessibilityLabel("Download anyway using cellular data")

            Button("Not now") {
                onNotNow()
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(Color.white.opacity(0.55))
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}

struct DownloadStorageBreakdownView: View {
    let downloadsBytes: Int64
    let freeBytes: Int64
    let totalBytes: Int64

    private var usedOther: Int64 {
        max(0, totalBytes - freeBytes - downloadsBytes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    bar(color: .white, fraction: fraction(downloadsBytes), width: geo.size.width)
                    bar(color: Color.white.opacity(0.35), fraction: fraction(usedOther), width: geo.size.width)
                    bar(color: Color.white.opacity(0.12), fraction: fraction(freeBytes), width: geo.size.width)
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)

            VStack(alignment: .leading, spacing: 6) {
                legend(color: .white, title: "Downloads", bytes: downloadsBytes)
                legend(color: Color.white.opacity(0.35), title: "Other", bytes: usedOther)
                legend(color: Color.white.opacity(0.12), title: "Free", bytes: freeBytes)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Storage. Downloads \(byteString(downloadsBytes)), \(byteString(freeBytes)) free")
    }

    private func fraction(_ value: Int64) -> CGFloat {
        guard totalBytes > 0 else { return 0 }
        return CGFloat(Double(value) / Double(totalBytes))
    }

    private func bar(color: Color, fraction: CGFloat, width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: max(4, width * max(0.02, fraction)))
    }

    private func legend(color: Color, title: String, bytes: Int64) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(.white)
            Spacer()
            Text(byteString(bytes))
                .font(.system(size: 13))
                .foregroundColor(Color.white.opacity(0.5))
        }
    }

    private func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

#Preview("Plus gate") {
    DownloadPremiumGateSheet(
        video: Video(
            title: "Sample",
            description: "",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            videoURL: "https://example.com/v.mp4",
            duration: 120,
            viewCount: 0,
            likeCount: 0,
            creator: .defaultUser,
            category: .entertainment
        ),
        onTryPlus: {}
    )
}
