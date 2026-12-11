import SwiftUI
import UIKit

/// In-app YouTube trailer player for movie detail.
struct TrailerPlayerView: View {
    let videoIDs: [String]
    let onClose: () -> Void

    @State private var activeIndex = 0
    @State private var playbackFailed = false

    init(trailerURLString: String, fallbackVideoIDs: [String] = [], onClose: @escaping () -> Void) {
        var ids: [String] = []
        if let primary = Self.youtubeID(from: trailerURLString) {
            ids.append(primary)
        }
        for id in fallbackVideoIDs where !ids.contains(id) {
            ids.append(id)
        }
        self.videoIDs = ids
        self.onClose = onClose
    }

    init(videoIDs: [String], onClose: @escaping () -> Void) {
        self.videoIDs = videoIDs
        self.onClose = onClose
    }

    private var currentVideoID: String? {
        guard activeIndex < videoIDs.count else { return nil }
        return videoIDs[activeIndex]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            if let id = currentVideoID, !playbackFailed {
                YouTubePlayerView(
                    videoID: id,
                    autoplay: true,
                    startTime: 0,
                    muted: false,
                    showControls: true,
                    loopsVideo: false,
                    preferDirectEmbed: true,
                    onError: { _ in advanceOrFail() }
                )
                .id(id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                unavailableState
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                    .padding(16)
            }
            .accessibilityLabel("Close trailer")
        }
        .statusBarHidden(true)
    }

    private var unavailableState: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundColor(.yellow)
            Text("Trailer unavailable")
                .foregroundColor(.white)
                .font(.headline)
            Text("This trailer couldn't be loaded in the app right now.")
                .foregroundColor(.white.opacity(0.6))
                .font(.subheadline)
                .multilineTextAlignment(.center)

            Button {
                activeIndex = 0
                playbackFailed = false
            } label: {
                Label("Try Again", systemImage: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                    .background(Color.white, in: Capsule())
            }
            .padding(.top, 4)
            .accessibilityLabel("Try playing trailer again")
        }
        .padding(32)
    }

    private func advanceOrFail() {
        if activeIndex + 1 < videoIDs.count {
            activeIndex += 1
            playbackFailed = false
        } else {
            playbackFailed = true
        }
    }

    static func youtubeID(from urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        if let host = url.host, host.contains("youtu.be") {
            return url.lastPathComponent
        }
        if let host = url.host, host.contains("youtube.com") {
            if let query = url.query {
                for part in query.components(separatedBy: "&") {
                    let kv = part.components(separatedBy: "=")
                    if kv.count == 2, kv[0] == "v" { return kv[1] }
                }
            }
            let comps = url.pathComponents
            if let idx = comps.firstIndex(of: "embed"), idx + 1 < comps.count {
                return comps[idx + 1]
            }
        }
        return nil
    }
}

#Preview("TrailerPlayerView") {
    TrailerPlayerView(trailerURLString: "https://www.youtube.com/watch?v=dQw4w9WgXcQ") { }
        .preferredColorScheme(.dark)
}