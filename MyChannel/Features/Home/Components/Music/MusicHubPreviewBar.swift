import SwiftUI

/// Compact bar for `AudioPreviewPlayer` while browsing Music Hub.
struct MusicHubPreviewBar: View {
    let onExpand: () -> Void
    @ObservedObject private var preview = AudioPreviewPlayer.shared

    var body: some View {
        Button(action: onExpand) {
            HStack(spacing: 12) {
                artwork
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(preview.currentTitle ?? "Now Playing")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textPrimary)
                        .lineLimit(1)
                    Text(preview.currentArtist ?? "MyChannel Music")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                        .lineLimit(1)
                    ProgressView(value: preview.progress)
                        .progressViewStyle(.linear)
                        .tint(AppTheme.Colors.primary)
                }

                Spacer(minLength: 4)

                Button {
                    HapticManager.shared.impact(style: .light)
                    if preview.isPlaying { preview.pause() } else { preview.resume() }
                } label: {
                    Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppTheme.Colors.cardBackground)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Now playing, \(preview.currentTitle ?? "track")")
    }

    @ViewBuilder
    private var artwork: some View {
        if let url = preview.currentArtworkURL {
            AppAsyncImage(url: url) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                placeholderArt
            }
        } else {
            placeholderArt
        }
    }

    private var placeholderArt: some View {
        ZStack {
            AppTheme.Colors.surface
            Image(systemName: "music.note")
                .foregroundColor(AppTheme.Colors.textSecondary)
        }
    }
}