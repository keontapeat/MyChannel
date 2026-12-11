import SwiftUI
import AVKit
import UIKit

@MainActor
final class PublicDomainAutoplay: ObservableObject {
    static let shared = PublicDomainAutoplay()

    @Published private(set) var upcoming: FreeMovie?
    @Published var captionsEnabled: Bool = UserDefaults.standard.object(forKey: "player.publicDomainCaptions") as? Bool ?? true {
        didSet { UserDefaults.standard.set(captionsEnabled, forKey: "player.publicDomainCaptions") }
    }
    @Published var captionSize: CGFloat = CGFloat(UserDefaults.standard.object(forKey: "player.publicDomainCaptionSize") as? Double ?? 18) {
        didSet { UserDefaults.standard.set(Double(captionSize), forKey: "player.publicDomainCaptionSize") }
    }
    @Published var playbackRate: Float = UserDefaults.standard.object(forKey: "player.publicDomainRate") as? Float ?? 1 {
        didSet { UserDefaults.standard.set(playbackRate, forKey: "player.publicDomainRate") }
    }
    @Published private(set) var finishedIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "player.publicDomainFinished") ?? [])
    private var armedID: String?
    private var cancelledVideoID: String?

    func setCaptionSize(_ size: CGFloat) {
        captionSize = size
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if GlobalVideoPlayerManager.shared.isPlaying {
            GlobalVideoPlayerManager.shared.player?.rate = rate
        }
    }

    func markFinished(_ movieID: String) {
        guard movieID.hasPrefix("ia-pd-") else { return }
        finishedIDs.insert(movieID)
        UserDefaults.standard.set(Array(finishedIDs), forKey: "player.publicDomainFinished")
    }

    func markUnfinished(_ movieID: String) {
        guard finishedIDs.contains(movieID) else { return }
        finishedIDs.remove(movieID)
        UserDefaults.standard.set(Array(finishedIDs), forKey: "player.publicDomainFinished")
    }

    func prepare(next: FreeMovie) {
        upcoming = next
    }

    func cancel(for videoID: String) {
        cancelledVideoID = videoID
        upcoming = nil
        armedID = nil
    }

    func arm(_ movieID: String) {
        armedID = movieID
    }

    func consume(_ movieID: String) -> Bool {
        guard armedID == movieID else { return false }
        armedID = nil
        return false == (cancelledVideoID == "movie-\(movieID)")
    }

    func shouldAdvance(from videoID: String) -> Bool {
        cancelledVideoID != videoID
    }
}

// MARK: - Movie Detail Playback (extracted from MovieDetailView)
extension MovieDetailView {

    // MARK: - Main Action Buttons
    var mainActionButtons: some View {
        HStack(spacing: 16) {
            primaryPlayButton

            if displayMovie.trailerURL != nil {
                trailerButton()
            }

            if displayMovie.id.hasPrefix("ia-pd-"),
               resumeProgress > 0.05,
               MoviePlaybackResolver.directPlayableURL(for: displayMovie) != nil {
                startOverButton
            }

            shareButton
        }
    }

    // MARK: - Primary Play Button
    var primaryPlayButton: some View {
        Button(action: playAction) {
            let isDirect = MoviePlaybackResolver.directPlayableURL(for: displayMovie) != nil
            let title: String = {
                if isDirect {
                    if resumeProgress > 0.05 {
                        return resumeSeconds > 0 ? "Resume from \(Self.formatTimecode(resumeSeconds))" : "Resume"
                    }
                    return "Play Now"
                }
                if displayMovie.trailerURL != nil { return "Play Trailer" }
                if MoviePlaybackResolver.externalWatchURL(for: displayMovie) != nil {
                    return "Watch on \(displayMovie.streamingSource.displayName)"
                }
                return "Play Trailer"
            }()
            let icon = "play.fill"
            VStack(spacing: 0) {
                Label(title, systemImage: icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                if resumeProgress > 0.05 && isDirect {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.black.opacity(0.15))
                            Capsule().fill(Color.black.opacity(0.55))
                                .frame(width: geo.size.width * CGFloat(min(1, resumeProgress)))
                        }
                    }
                    .frame(height: 3)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 5)
                }
            }
            .background(
                LinearGradient(
                    colors: [.white, .white.opacity(0.9)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: .white.opacity(0.3), radius: 12, x: 0, y: 4)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .accessibilityLabel(primaryPlayAccessibilityLabel)
    }

    private var primaryPlayAccessibilityLabel: String {
        if MoviePlaybackResolver.directPlayableURL(for: displayMovie) != nil {
            return resumeProgress > 0.05 ? "Resume movie" : "Play movie now"
        }
        return "Play trailer"
    }

    var startOverButton: some View {
        Button(action: playFromStart) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.2), lineWidth: 1)
                )
        }
        .buttonStyle(PressableScaleStyle())
        .accessibilityLabel("Start from the beginning")
    }

    // MARK: - Trailer Button
    func trailerButton() -> some View {
        Button {
            withAnimation(AppTheme.AnimationPresets.easeInOut) {
                showTrailerPlayer = true
            }
        } label: {
            Image(systemName: "play.rectangle")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.2), lineWidth: 1)
                )
        }
        .buttonStyle(PressableScaleStyle())
        .accessibilityLabel("Play trailer")
    }

    // MARK: - Share Button
    var shareButton: some View {
        Button(action: shareAction) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.2), lineWidth: 1)
                )
        }
        .buttonStyle(PressableScaleStyle())
        .accessibilityLabel("Share movie")
    }

    // MARK: - Helpers
    /// Formats seconds as `M:SS` (or `H:MM:SS` for feature-length resume points).
    static func formatTimecode(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Setup Methods
    func setupVideo() {
        if video == nil {
            video = MoviePlaybackResolver.videoIfDirect(from: displayMovie, creator: User.defaultUser)
        }
    }

    func enrichMovieMetadataIfNeeded() async {
        if let enriched = await TMDBService.shared.enrichMovieMetadata(movie) {
            await MainActor.run {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.88)) {
                    hydratedMovie = enriched
                }
                if video == nil {
                    video = MoviePlaybackResolver.videoIfDirect(from: enriched, creator: User.defaultUser)
                }
            }
        }
    }

    func loadResumeAndList() async {
        isWatchlisted = library.isInMyList(displayMovie.id)
        guard let userId = appState.currentUser?.id else { return }
        let videoID = MoviePlaybackResolver.stableVideoID(for: displayMovie)
        if let wp = try? await WatchProgressService.shared.fetchProgress(userId: userId, videoId: videoID) {
            await MainActor.run {
                if wp.completionPct > 0.05 && wp.completionPct < 0.95 {
                    resumeProgress = wp.completionPct
                    resumeSeconds = wp.positionSec
                }
            }
        }
    }

    func playIfArmed() async {
        guard PublicDomainAutoplay.shared.consume(movie.id) else { return }
        try? await Task.sleep(nanoseconds: 450_000_000)
        await MainActor.run { playAction() }
    }

    func handlePublicDomainPlayNow(_ notification: Notification) {
        guard movie.id.hasPrefix("ia-pd-"),
              let nextID = notification.object as? String,
              nextID != movie.id else { return }
        let next = PublicDomainAutoplay.shared.upcoming ?? MovieCatalogStore.shared.publicDomainFilms.first { $0.id == nextID }
        guard let next, next.id == nextID else { return }
        PublicDomainAutoplay.shared.arm(next.id)
        recordProgressFromPlayer()
        GlobalVideoPlayerManager.shared.closePlayer()
        showPlayer = false
        relatedMovie = next
    }

    func handlePublicDomainEnded(_ notification: Notification) {
        guard showPlayer, movie.id.hasPrefix("ia-pd-") else { return }
        guard let item = notification.object as? AVPlayerItem,
              item === GlobalVideoPlayerManager.shared.player?.currentItem else { return }
        Task {
            let next = await nextUnwatchedFilm()
            guard let next else { return }
            guard PublicDomainAutoplay.shared.shouldAdvance(from: MoviePlaybackResolver.stableVideoID(for: displayMovie)) else { return }
            PublicDomainAutoplay.shared.arm(next.id)
            await MainActor.run {
                recordProgressFromPlayer()
                GlobalVideoPlayerManager.shared.closePlayer()
                showPlayer = false
                relatedMovie = next
            }
        }
    }

    // MARK: - Action Methods
    func playAction() {
        if let directVideo = MoviePlaybackResolver.videoIfDirect(from: displayMovie, creator: User.defaultUser) {
            let start = (resumeSeconds > 5 && resumeProgress < 0.95) ? resumeSeconds : 0
            beginDirectPlayback(directVideo, at: start, allowFallback: true)
        } else if MoviePlaybackResolver.shouldPlayTrailerInApp(for: displayMovie) {
            showTrailerPlayer = true
        } else if AppConfig.Features.enableThirdPartyCatalog,
                  let watchURL = MoviePlaybackResolver.externalWatchURL(for: displayMovie) {
            UIApplication.shared.open(watchURL)
        } else {
            showUnavailableAlert = true
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func playFromStart() {
        resumeProgress = 0
        resumeSeconds = 0
        PublicDomainAutoplay.shared.markUnfinished(displayMovie.id)
        guard let directVideo = MoviePlaybackResolver.videoIfDirect(from: displayMovie, creator: User.defaultUser) else { return }
        if let userId = appState.currentUser?.id {
            Task {
                try? await WatchProgressService.shared.saveProgress(
                    userId: userId,
                    videoId: directVideo.id,
                    position: 0,
                    duration: directVideo.duration
                )
            }
        }
        beginDirectPlayback(directVideo, at: 0, allowFallback: true)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func nextUnwatchedFilm() async -> FreeMovie? {
        let picks = await MovieRelatedEngine.related(to: displayMovie, limit: 8)
        let finished = await MainActor.run { PublicDomainAutoplay.shared.finishedIDs }
        let fresh = picks.first { $0.id.hasPrefix("ia-pd-") && $0.id != displayMovie.id && !finished.contains($0.id) }
        return fresh ?? picks.first { $0.id.hasPrefix("ia-pd-") && $0.id != displayMovie.id }
    }

    private func beginDirectPlayback(_ directVideo: Video, at seconds: TimeInterval, allowFallback: Bool) {
        video = directVideo
        let vm = VideoPlayerManager()
        vm.setupPlayer(with: directVideo)
        vm.play()
        Task {
            await GlobalVideoPlayerManager.shared.adoptExternalPlayerManager(vm, video: directVideo, showFullscreen: true)
            await seekPlayback(to: seconds)
            await MainActor.run {
                let rate = PublicDomainAutoplay.shared.playbackRate
                if rate != 1 {
                    GlobalVideoPlayerManager.shared.player?.rate = rate
                }
            }
            if allowFallback {
                await switchToFallbackIfNeeded(from: directVideo, at: seconds)
            }
            await prepareUpNext(after: directVideo)
        }
        appState.addToHistory(video: directVideo, progress: resumeProgress, position: seconds)
        showPlayer = true
    }

    private func prepareUpNext(after directVideo: Video) async {
        guard directVideo.id.hasPrefix("movie-ia-pd-") else { return }
        guard let next = await nextUnwatchedFilm() else { return }
        await MainActor.run {
            PublicDomainAutoplay.shared.prepare(next: next)
        }
    }

    private func seekPlayback(to seconds: TimeInterval) async {
        guard seconds > 5 else { return }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        for _ in 0..<16 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            let ready = await MainActor.run { GlobalVideoPlayerManager.shared.player?.currentItem?.status == .readyToPlay }
            if ready {
                await MainActor.run {
                    GlobalVideoPlayerManager.shared.player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
                }
                return
            }
        }
    }

    private func switchToFallbackIfNeeded(from directVideo: Video, at seconds: TimeInterval) async {
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        let failed = await MainActor.run {
            GlobalVideoPlayerManager.shared.player?.currentItem?.status == .failed
        }
        guard failed,
              let movieID = MoviePlaybackResolver.movieID(fromVideoID: directVideo.id),
              let fallback = ArchivePublicDomainService.fallbackStreamURL(for: movieID),
              fallback != directVideo.videoURL else { return }
        var lighter = directVideo
        lighter.videoURL = fallback
        await MainActor.run {
            beginDirectPlayback(lighter, at: seconds, allowFallback: false)
        }
    }

    /// Persist playback position when fullscreen player closes.
    func recordProgressFromPlayer() {
        let gpm = GlobalVideoPlayerManager.shared
        guard let video, gpm.currentVideo?.id == video.id else { return }
        let position = gpm.currentTime
        let duration = gpm.duration > 0 ? gpm.duration : video.duration
        guard duration > 0, position > 1 else { return }

        let progress = min(1.0, position / duration)
        if progress >= 0.9 {
            PublicDomainAutoplay.shared.markFinished(displayMovie.id)
        }
        let keepResume = progress > 0.05 && progress < 0.95
        resumeProgress = keepResume ? progress : 0
        resumeSeconds = keepResume ? position : 0
        appState.updateHistoryProgress(contentId: video.id, progress: progress, position: position)

        guard let userId = appState.currentUser?.id else { return }
        Task {
            try? await WatchProgressService.shared.saveProgress(
                userId: userId,
                videoId: video.id,
                position: position,
                duration: duration
            )
        }
    }

    func shareAction() {
        let activityViewController = UIActivityViewController(
            activityItems: [
                displayMovie.title,
                "Check out this movie: \(displayMovie.title)",
                URL(string: displayMovie.trailerURL ?? "https://archive.org")
            ].compactMap { $0 },
            applicationActivities: nil
        )

        UIApplication.shared.presentShareSheet(activityViewController)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
