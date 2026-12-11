import SwiftUI
import AVKit
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

extension VideoDetailView {
    // MARK: - Video Player Section
    // One small host. Each branch is built in its own function so the
    // authorized player and the authorization gate never share a stack frame.
    @inline(never)
    private var videoPlayerSection: some View {
        makeVideoPlayerSection()
    }

    @inline(never)
    private func makeVideoPlayerSection() -> some View {
        PlayerSurfaceHost(
            content: makePlayerBranch(),
            membership: membershipGateActive ? makeMembershipBranch() : nil,
            debugHUD: makeDebugHUD(),
            ambient: ambientService,
            reduceMotion: reduceMotion
        )
    }

    @inline(never)
    private func makePlayerBranch() -> AnyView {
        if showingYouTubeAd, let ad = currentVideoAd {
            return makeYouTubeAdBranch(ad)
        }
        if isYouTube {
            return makeYouTubeBranch()
        }
        if case .allowed = playbackAuthorization {
            return makeAuthorizedBranch()
        }
        return makeGateBranch()
    }

    @inline(never)
    private func makeYouTubeAdBranch(_ ad: VideoAd) -> AnyView {
        AnyView(YouTubeAdPlayerScreen(
            ad: ad,
            adManager: adManager,
            onClose: { closeVideoDetail() },
            onSkip: { skipCurrentAd() }
        ))
    }

    @inline(never)
    private func makeYouTubeBranch() -> AnyView {
        AnyView(YouTubeEmbedPlayerScreen(
            videoID: video.externalID ?? "",
            title: video.title,
            onMinimize: {
                userExplicitlyClosed = true
                dismiss()
            },
            onClose: { closeVideoDetail() }
        ))
    }

    @inline(never)
    private func makeGateBranch() -> AnyView {
        AnyView(PlaybackAuthorizationGate(
            state: playbackAuthorization,
            checkingMessage: playbackCheckingMessage,
            onRetry: {
                authorizationTask?.cancel()
                authorizationTask = Task { await authorizeAndStartPlayback() }
            },
            onClose: { closeVideoDetail() }
        ))
    }

    @inline(never)
    private func makeAuthorizedBranch() -> AnyView {
        AnyView(AuthorizedAVPlayerScreen(
            layer: makeVideoLayer(),
            promotion: makePromotionBadge(),
            controls: makePlayerControls(),
            tap: makeTapArea(),
            preroll: makePrerollOverlay(),
            endScreen: makeEndScreen(),
            poll: makePollOverlay(),
            shoppable: makeShoppableTags(),
            infoCards: makeInfoCards(),
            status: makeStatusOverlays()
        ))
    }

    @inline(never)
    private func makeMembershipBranch() -> AnyView {
        AnyView(MembershipGateScreen(
            onJoin: {
                HapticManager.shared.impact(style: .medium)
                showingMembershipSheet = true
            },
            onClose: { closeVideoDetail() }
        ))
    }

    @inline(never)
    private func makeDebugHUD() -> AnyView? {
        guard showDebugHUD, let stats = playerManager.currentPlaybackStats() else { return nil }
        return AnyView(PlayerDebugHUDScreen(stats: stats))
    }

    @inline(never)
    private func makeVideoLayer() -> AnyView {
        AnyView(AVPlayerVideoLayerScreen(
            player: activePlayer,
            pinchScale: $pinchScale,
            lastPinchScale: $lastPinchScale,
            showDebugHUD: $showDebugHUD,
            reduceMotion: reduceMotion,
            fallbackAspect: video.aspectRatio.ratio
        ))
    }

    @inline(never)
    private func makePromotionBadge() -> AnyView {
        AnyView(PaidPromotionBadgeScreen(
            isVisible: (video.isSponsored ?? false) && playerManager.currentTime < 8
        ))
    }

    @inline(never)
    private func makePlayerControls() -> AnyView {
        let interactive = controlsCoordinator.showControls && !showUpNext
        return AnyView(PlayerControlsStack(
            top: makeTopBar(),
            center: makeCenterControls(),
            bottom: makeBottomBar(),
            interactive: interactive
        ))
    }

    @inline(never)
    private func makeTopBar() -> AnyView {
        AnyView(PlayerTopBarScreen(
            title: video.title,
            creator: video.creator,
            controlsVisible: controlsCoordinator.showControls,
            supportsCasting: effectivePlaybackSession?.capabilities.supportsCasting == true,
            onMinimize: {
                HapticManager.shared.impact(style: .medium)
                Task { await minimizeToSystemPictureInPicture() }
            },
            onChannelTap: { handleChannelTap($0) },
            onHashtagTap: { handleHashtagTap($0) },
            onSettings: {
                HapticManager.shared.impact(style: .light)
                showingPlayerSettings = true
            },
            onClose: { closeVideoDetail() }
        ))
    }

    @inline(never)
    private func makeCenterControls() -> AnyView {
        AnyView(PlayerCenterControlsScreen(
            isPlaying: playerManager.isPlaying,
            controlsVisible: controlsCoordinator.showControls,
            onRewind: {
                playerManager.seekBackward(10)
                HapticManager.shared.impact(style: .light)
            },
            onPlayPause: {
                playerManager.togglePlayPause()
                HapticManager.shared.impact(style: .medium)
                controlsCoordinator.showControlsAndResetTimer()
            },
            onForward: {
                playerManager.seekForward(10)
                HapticManager.shared.impact(style: .light)
            }
        ))
    }

    @inline(never)
    private func makeBottomBar() -> AnyView {
        AnyView(PlayerBottomStack(
            scrubber: makeScrubber(),
            times: makeTimeRow(),
            visible: controlsCoordinator.showControls
        ))
    }

    @inline(never)
    private func makeScrubber() -> AnyView {
        AnyView(PlayerScrubberChrome(
            core: makeScrubberControl(),
            chapters: makeChapterTicks(),
            preview: makeScrubPreview(),
            heatmap: makeHeatmapBar()
        ))
    }

    @inline(never)
    private func makeScrubberControl() -> AnyView {
        AnyView(PlayerScrubberControl(
            isScrubbing: $isScrubbing,
            scrubFraction: $scrubFraction,
            scrubPreviewImage: $scrubPreviewImage,
            currentTime: playerManager.currentTime,
            duration: playerManager.duration,
            formatTime: { formatTime($0) },
            onSeek: { playerManager.seek(to: $0) },
            onThumbnail: { playerManager.thumbnail(at: $0) },
            onSwipeBack: { playerManager.seekBackward(10) },
            onSwipeForward: { playerManager.seekForward(10) }
        ))
    }

    @inline(never)
    private func makeChapterTicks() -> AnyView {
        AnyView(PlayerChapterTicksScreen(
            chapters: video.chapters ?? [],
            duration: playerManager.duration,
            hoveredChapter: controlsCoordinator.hoveredChapter,
            tooltipX: chapterTooltipX,
            formatTime: { formatTime($0) },
            onHover: { x, width, chapters in
                updateHoveredChapterViaCoordinator(at: x, trackWidth: width, chapters: chapters)
            },
            onClearHover: { controlsCoordinator.clearHoveredChapter() }
        ))
    }

    @inline(never)
    private func makeScrubPreview() -> AnyView {
        AnyView(PlayerScrubPreviewScreen(
            isScrubbing: isScrubbing,
            image: scrubPreviewImage,
            fraction: scrubFraction,
            duration: playerManager.duration,
            formatTime: { formatTime($0) }
        ))
    }

    @inline(never)
    private func makeHeatmapBar() -> AnyView {
        AnyView(PlayerHeatmapBarScreen(
            isVisible: heatmapService.showHeatmap && !heatmapService.segments.isEmpty && playerManager.duration > 0,
            segments: heatmapService.segments,
            duration: playerManager.duration
        ))
    }

    @inline(never)
    private func makeTimeRow() -> AnyView {
        let rateLabel = playbackRate == 1.0 ? "1x" : String(format: "%.2gx", playbackRate)
        return AnyView(PlayerTimeRowScreen(
            currentTime: formatTime(playerManager.currentTime),
            duration: formatTime(playerManager.duration),
            rateLabel: rateLabel,
            rateIsDefault: playbackRate == 1.0,
            queueIsOpen: showingQueueSidebar,
            onSpeed: { showingPlaybackSpeedSelector = true },
            onQueue: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showingQueueSidebar.toggle()
                }
            },
            onFullscreen: { presentFullscreenPlayer() }
        ))
    }

    @inline(never)
    private func makeTapArea() -> AnyView {
        AnyView(PlayerTapAreaScreen(
            playerManager: playerManager,
            controlsCoordinator: controlsCoordinator,
            playbackRate: $playbackRate,
            savedPlaybackRate: $savedPlaybackRate,
            isLongPressSpeedUp: $isLongPressSpeedUp,
            showSpeedUpIndicator: $showSpeedUpIndicator,
            isHorizontalSeeking: $isHorizontalSeeking,
            seekStartTime: $seekStartTime,
            seekDeltaSeconds: $seekDeltaSeconds,
            currentBrightness: $currentBrightness,
            currentVolume: $currentVolume,
            verticalSwipeStartY: $verticalSwipeStartY,
            lastBrightnessFeedbackStep: $lastBrightnessFeedbackStep,
            lastVolumeFeedbackStep: $lastVolumeFeedbackStep,
            showSeekRippleBackward: $showSeekRippleBackward,
            showSeekRippleForward: $showSeekRippleForward,
            reduceMotion: reduceMotion,
            onSingleTap: { handlePlayerTap() }
        ))
    }

    @inline(never)
    private func makePrerollOverlay() -> AnyView {
        AnyView(PlayerPrerollScreen(
            url: showingAd ? prerollURL : nil,
            onFinish: {
                withAnimation { showingAd = false }
                if pendingContentResume {
                    playerManager.play()
                    pendingContentResume = false
                }
            }
        ))
    }

    @inline(never)
    private func makeEndScreen() -> AnyView {
        let next = showUpNext ? (upNextVideo ?? recommendedVideos.first(where: { $0.id != video.id })) : nil
        return AnyView(ZStack {
            PlayerCreatorEndScreenOverlay(
                videoId: video.id,
                currentTime: { activePlaybackTime },
                isSuppressed: showUpNext,
                onOpenVideo: { id in
                    Task { @MainActor in
                        if let nextVideo = try? await DatabaseService.shared.fetchVideo(id: id) {
                            playNext(nextVideo)
                        }
                    }
                },
                onSubscribe: { subscribeFromEndScreen() },
                onOpenChannel: { handleChannelTap($0) },
                onOpenPlaylist: { openEndScreenPlaylist($0) }
            )
            PlayerEndScreenView(
                next: next,
                countdown: upNextCountdown,
                formatTime: { formatTime($0) },
                onCancel: { cancelEndscreen() },
                onClose: { closeVideoDetail() },
                onPlay: { playNext($0) }
            )
        })
    }

    private func openEndScreenPlaylist(_ playlistId: String) {
        Task { @MainActor in
            guard let playlist = await Self.loadPlaylist(id: playlistId) else { return }
            endScreenPlaylist = playlist
        }
    }

    private static func loadPlaylist(id: String) async -> Playlist? {
        #if canImport(FirebaseFirestore)
        guard let snapshot = try? await Firestore.firestore().collection("playlists").document(id).getDocument(),
              snapshot.exists,
              let data = snapshot.data()
        else { return nil }
        let title = data["title"] as? String ?? "Playlist"
        let creatorId = (data["creatorId"] as? String) ?? (data["userId"] as? String) ?? ""
        return Playlist(
            id: snapshot.documentID,
            title: title,
            description: data["description"] as? String ?? "",
            thumbnailURL: data["thumbnailURL"] as? String,
            creatorId: creatorId,
            videoIds: data["videoIds"] as? [String] ?? [],
            isPublic: data["isPublic"] as? Bool ?? true
        )
        #else
        return nil
        #endif
    }

    private func subscribeFromEndScreen() {
        guard let uid = appState.currentUser?.id else { return }
        let creatorId = video.creator.id
        let shouldAdd = !isSubscribed
        isSubscribed = shouldAdd
        if shouldAdd {
            appState.subscriptions.insert(creatorId)
            HapticManager.shared.notification(type: .success)
        } else {
            appState.subscriptions.remove(creatorId)
            HapticManager.shared.impact(style: .light)
        }
        Task {
            await UserCollectionsFirestoreService.shared.toggleSubscription(
                userId: uid,
                creatorId: creatorId,
                add: shouldAdd
            )
        }
    }

    @inline(never)
    private func makePollOverlay() -> AnyView {
        AnyView(PlayerPollOverlayScreen(
            isEnabled: AppConfig.Features.enableVideoPollsQuizzes,
            poll: $displayedPoll,
            userID: AppState.shared.currentUser?.id,
            onVote: { pollID, optionID, userID in
                Task { [weak pollService] in
                    try? await pollService?.vote(pollId: pollID, optionId: optionID, uid: userID)
                }
            }
        ))
    }

    @inline(never)
    private func makeShoppableTags() -> AnyView {
        let tags = (shoppableService.tagsByVideo[video.id] ?? []).filter {
            playerManager.currentTime >= $0.startSeconds && playerManager.currentTime <= $0.endSeconds
        }
        return AnyView(PlayerShoppableTagsScreen(
            isEnabled: AppConfig.Features.enableShoppableVideo,
            tags: tags
        ))
    }

    @inline(never)
    private func makeInfoCards() -> AnyView {
        AnyView(PlayerInfoCardsScreen(manager: infoCardManager))
    }

    @inline(never)
    private func makeStatusOverlays() -> AnyView {
        AnyView(PlayerStatusStack(
            loading: makeLoadingError(),
            gestures: makeGestureIndicators(),
            levels: makeLevelOverlays(),
            smart: makeSmartBadges()
        ))
    }

    @inline(never)
    private func makeLoadingError() -> AnyView {
        AnyView(PlayerLoadingErrorScreen(
            isLoading: playerManager.isLoading,
            errorMessage: playerManager.hasError ? playerManager.errorMessage : nil,
            onRetry: {
                playerManager.hasError = false
                playerManager.errorMessage = nil
                authorizationTask?.cancel()
                authorizationTask = Task { await authorizeAndStartPlayback() }
            },
            onClose: { closeVideoDetail() }
        ))
    }

    @inline(never)
    private func makeGestureIndicators() -> AnyView {
        let targetTime = max(0, min(playerManager.duration, seekStartTime + seekDeltaSeconds))
        return AnyView(PlayerGestureIndicatorScreen(
            showBackward: showSeekRippleBackward,
            showForward: showSeekRippleForward,
            showSpeed: showSpeedUpIndicator,
            showSeek: controlsCoordinator.showSeekOverlay,
            seekLabel: formatTime(targetTime),
            seekDelta: seekDeltaSeconds
        ))
    }

    @inline(never)
    private func makeLevelOverlays() -> AnyView {
        AnyView(PlayerLevelOverlayScreen(
            showBrightness: controlsCoordinator.showBrightnessOverlay,
            showVolume: controlsCoordinator.showVolumeOverlay,
            brightness: UIScreen.main.brightness,
            volume: playerManager.player?.volume ?? 0
        ))
    }

    @inline(never)
    private func makeSmartBadges() -> AnyView {
        let replay = heatmapService.mostReplayed.first
        let inReplay: Bool = {
            guard let replay else { return false }
            let t = playerManager.currentTime
            return t >= replay.startSec && t <= replay.endSec
        }()
        let bubble = timestampedCommentsService.commentsAt(
            timestampSec: playerManager.currentTime,
            toleranceSec: 1.5
        ).first?.body
        return AnyView(PlayerSmartBadgeScreen(
            showDub: currentAudioTrack != "English (Original)" && !isDubSynthesizing,
            showSynthesizing: isDubSynthesizing,
            audioTrack: currentAudioTrack,
            showReplay: replay != nil,
            replayVisible: inReplay,
            playbackTime: playerManager.currentTime,
            reduceMotion: reduceMotion,
            showSilence: showSilenceSkipIndicator,
            comment: bubble
        ))
    }

    // Playback gate lives in its own struct. Keeping it as a computed property
    // on VideoDetailView nested it into the giant body generic and overflowed
    // the stack (EXC_BAD_ACCESS in playbackAuthorizationOverlay.getter).
    
    // 🔥 SKIP AD HANDLER
    func skipCurrentAd() {
        #if DEBUG
        print("⏭️ [VideoDetailView] Requesting ad skip")
        #endif
        // GoogleIMAAdManager owns the transition callback. Starting content here
        // as well races onAdSkipped and can create two AVPlayer items.
        adManager.skipAd()
    }
    var activePlayer: AVPlayer? {
        activePlayerManager.player
    }
    /// Authorized player. Built from separate screens in makeAuthorizedBranch.
    @inline(never)
    var avPlayerView: some View {
        makeAuthorizedBranch()
    }

    func handlePlayerTap() {
        #if DEBUG
        print("📱 Video tapped - Current controls state: \(controlsCoordinator.showControls)")
        #endif
        controlsCoordinator.toggleControls()
    }
    /// Shared label for the small circular chrome buttons (chevron, gear, close).
    /// Centralizes the fixed white-on-black player look via PlayerChrome tokens.
    @ViewBuilder
    func playerCircleButtonLabel(systemName: String, iconSize: CGFloat = 14, weight: Font.Weight = .semibold) -> some View {
        ZStack {
            Circle()
                .fill(PlayerChrome.controlBackground)
                .frame(width: PlayerChrome.controlButtonSize, height: PlayerChrome.controlButtonSize)
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: weight))
                .foregroundColor(PlayerChrome.onSurface)
        }
    }
    // MARK: - Fluid Slide-to-Fullscreen Gesture (YouTube parity)
    // Drag UP on the player → it expands toward fullscreen with a live elastic feel.
    // Drag DOWN → elastic resistance, release → snaps back (or past threshold → mini/PiP).
    private func playerExpandGesture(playerHeight: CGFloat, screenHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                // Only activate on primarily-vertical movement; horizontal is handled by seek gesture
                let isVertical = abs(value.translation.height) > abs(value.translation.width)
                guard isVertical else { return }

                // Don't compete with the horizontal seek overlay or brightness/volume overlays
                guard !isHorizontalSeeking,
                      !controlsCoordinator.showBrightnessOverlay,
                      !controlsCoordinator.showVolumeOverlay else { return }

                isExpandingPlayer = true
                let raw = value.translation.height  // negative = dragging up

                if raw < 0 {
                    // Dragging UP toward fullscreen — elastic resistance so it feels springy
                    let resistance: CGFloat = 0.55
                    playerExpandOffset = raw * resistance
                } else {
                    // Dragging DOWN — slight elastic resist (minimize territory)
                    let resistance: CGFloat = 0.3
                    playerExpandOffset = raw * resistance
                }
            }
            .onEnded { value in
                guard isExpandingPlayer else { return }
                isExpandingPlayer = false
                let velocity = value.predictedEndTranslation.height - value.translation.height

                // Threshold: 80pt upward OR fast upward flick velocity
                let shouldExpand = value.translation.height < -80 || velocity < -200

                // Threshold: 60pt downward → minimize (existing behavior kept)
                let shouldMinimize = value.translation.height > 60

                if shouldExpand {
                    // Snap to fullscreen with a snappy spring before presenting
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                        playerExpandOffset = -(screenHeight - playerHeight) / 2
                    }
                    HapticManager.shared.impact(style: .medium)
                    // Small delay so the spring has time to register before the cover appears
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        playerExpandOffset = 0
                        isExpandingPlayer = false
                        presentFullscreenPlayer()
                    }
                } else if shouldMinimize {
                    // Animate the player sliding DOWN off screen, then hand off to mini player.
                    // The whole VStack also needs to slide — drive via the view offset below.
                    HapticManager.shared.impact(style: .medium)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                        // Push the player down toward bottom of screen
                        playerExpandOffset = screenHeight * 0.6
                    }
                    Task { @MainActor in
                        // Brief pause so the animation is visible (≈ 200ms)
                        try? await Task.sleep(nanoseconds: 200_000_000)
                        // Reset offset before we dismiss (the view is going away anyway)
                        playerExpandOffset = 0
                        isExpandingPlayer = false
                        await minimizeToMiniPlayer()
                    }
                } else {
                    // Snap back to inline
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                        playerExpandOffset = 0
                    }
                }
            }
    }

    // How far (0…1) the player is into its expansion toward fullscreen
    private func expandProgress(playerHeight: CGFloat, screenHeight: CGFloat) -> CGFloat {
        guard playerHeight > 0, screenHeight > playerHeight else { return 0 }
        let maxTravel = (screenHeight - playerHeight) / 2
        return min(1, max(0, -playerExpandOffset / maxTravel))
    }

    @inline(never)
    var mainContent: some View {
        GeometryReader { geometry in
            let screenH = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            // Estimated player height based on 16:9 ratio of the screen width
            let playerH = geometry.size.width / max(video.aspectRatio.ratio, 0.45)
            let progress = expandProgress(playerHeight: playerH, screenHeight: screenH)

            VStack(spacing: 0) {
                // 🔥 iOS STATUS BAR: Reserve space for status bar with black background
                Color.black
                    .frame(height: geometry.safeAreaInsets.top)

                // ALL-IN-ONE Video Player with YouTube-style controls
                // 🔥 YOUTUBE PARITY: Fluid slide-to-fullscreen gesture lives here.
                // As the user drags up the player scales/translates toward filling the screen.
                videoPlayerSection
                    .offset(y: playerExpandOffset)
                    // Corner radius collapses from 12→0 as it nears fullscreen
                    .clipShape(RoundedRectangle(cornerRadius: 12 * (1 - progress), style: .continuous))
                    // Subtle scale-up so the video visually "grows" toward fullscreen
                    .scaleEffect(1.0 + progress * 0.05)
                    // Darken the rest of the screen as player expands
                    .shadow(color: .black.opacity(progress * 0.4), radius: 20)
                    .gesture(playerExpandGesture(playerHeight: playerH, screenHeight: screenH))
                    .zIndex(isExpandingPlayer ? 10 : 0)

                // Video metadata and controls
                VideoDetailMetaView(video: video,
                                    supportsOfflineDownload: canOfferOfflineDownload,
                                    downloadSourceVideo: downloadSourceVideo,
                                    isSubscribed: $isSubscribed,
                                    isWatchLater: $isWatchLater,
                                    isLiked: $isLiked,
                                    isDisliked: $isDisliked,
                                    expandedDescription: $expandedDescription,
                                    onShare: {
                                        showingShareSheet = true
                                    },
                                    onMore: { showingMoreOptions = true },
                                    onComment: { showingCommentComposer = true },
                                    onChapters: {
                                        // Only present if either chapters exist on model or can be parsed from description
                                        if (video.chapters?.isEmpty == false) || !video.parsedChaptersFromDescription.isEmpty {
                                            showingChapters = true
                                        }
                                    },
                                    onProfileTap: {
                                        selectedCreatorProfile = video.creator
                                        showingCreatorProfile = true
                                    },
                                    onChannelTap: { channelName in handleChannelTap(channelName) },
                                    onHashtagTap: { hashtag in handleHashtagTap(hashtag) },
                                    dynamicViewCount: currentViewCount,
                                    relatedVideos: recommendedVideos,
                                    onSelectRelated: { next in
                                        trackRecommendationClick(next)
                                        playNext(next)
                                    },
                                    onShowTranscript: { showingTranscript = true },
                                    onPlayOffline: {
                                        // Re-enter authorize — offline bundle short-circuits network auth.
                                        hasStartedContentPlayback = false
                                        playerManager.pause()
                                        playerManager.player?.replaceCurrentItem(with: nil)
                                        authorizationTask?.cancel()
                                        authorizationTask = Task { await authorizeAndStartPlayback() }
                                    })

                // 🔥 UP NEXT BAR — pinned at bottom of screen (outside scroll), YouTube parity
                if let next = recommendedVideos.first(where: { $0.id != video.id }) {
                    VideoDetailUpNextBar(
                        sourceVideo: video,
                        next: next,
                        autoplayEnabled: $autoplayEnabled,
                        onTap: {
                            HapticManager.shared.impact(style: .medium)
                            playNext(next)
                        },
                        onDismiss: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                // Remove the first recommendation so the bar hides.
                                // The bar re-appears if recommendations reload.
                                if let idx = recommendedVideos.firstIndex(where: { $0.id == next.id }) {
                                    recommendedVideos.remove(at: idx)
                                }
                            }
                        },
                        onImpression: { trackRecommendationImpression(next) }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(response: 0.38, dampingFraction: 0.88), value: recommendedVideos.count)
                }
            }
            // 🔥 YOUTUBE PARITY: Scrim darkens behind the player as it expands toward fullscreen
            .overlay {
                if isExpandingPlayer && progress > 0 {
                    Color.black
                        .opacity(progress * 0.55)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .animation(.linear(duration: 0.05), value: progress)
                }
            }
            // 🔥 YOUTUBE PARITY: When sliding DOWN to mini player, the whole view
            // translates and fades together — not just the player strip.
            // playerExpandOffset > 0 means downward drag (minimize direction).
            .offset(y: playerExpandOffset > 0 ? playerExpandOffset * 0.45 : 0)
            .opacity(playerExpandOffset > 0 ? max(0.5, 1 - playerExpandOffset / (screenH * 0.5)) : 1)
            .background(Color.black)
            .ignoresSafeArea(edges: .top) // 🔥 Extend black background under status bar
        }
    }
    
    /// Drag-down anywhere on the detail screen minimizes to the mini player.
    /// Kept off the sheet stack so the first frame can be the player alone.
    var minimizeDragGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                let isDownward = value.translation.height > 0
                let isDominantlyVertical = abs(value.translation.height) > abs(value.translation.width) * 1.5
                guard isDownward, isDominantlyVertical,
                      !isHorizontalSeeking,
                      !controlsCoordinator.showBrightnessOverlay,
                      !controlsCoordinator.showVolumeOverlay,
                      playerExpandOffset <= 0 else { return }

                isExpandingPlayer = true
                playerExpandOffset = value.translation.height * 0.38
            }
            .onEnded { value in
                guard isExpandingPlayer, playerExpandOffset > 0 else { return }
                let dy = value.translation.height
                let vy = value.predictedEndTranslation.height - dy
                let shouldMinimize = dy > 80 || vy > 280

                if shouldMinimize {
                    HapticManager.shared.impact(style: .medium)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                        playerExpandOffset = UIScreen.main.bounds.height * 0.55
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 200_000_000)
                        playerExpandOffset = 0
                        isExpandingPlayer = false
                        await minimizeToMiniPlayer()
                    }
                } else {
                    isExpandingPlayer = false
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                        playerExpandOffset = 0
                    }
                }
            }
    }

    /// Sheets only. The player lives in `mainContent` so this chain can attach
    /// after the first frame without rebuilding playback.
    @inline(never)
    var primaryOverlays: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        .sheet(isPresented: $showingCommentComposer) {
            RealTimeCommentsView(video: video, currentPlaybackTime: playerManager.currentTime)
                .presentationDetents([.large])
                .background(
                    UIKitSheetConfigurator(
                        configuration: UIKitSheetConfiguration(
                            detents: [.large()],
                            largestUndimmedDetentIdentifier: .large,
                            prefersGrabberVisible: true,
                            prefersScrollingExpandsWhenScrolledToEdge: false,
                            preferredCornerRadius: 28
                        )
                    )
                )
        }
        .fullScreenCover(isPresented: $showingFullscreenOverlay) {
            ImmersiveFullscreenPlayerView(video: video) {
                // Exit fullscreen back to inline without breaking playback
                globalPlayer.showingFullscreen = false
                showingFullscreenOverlay = false
            }
        }
        .sheet(isPresented: $showingChapters) {
            VideoChaptersSheet(video: video) { t in
                let progress = playerManager.duration > 0 ? t / playerManager.duration : 0
                playerManager.seek(to: progress)
                playerManager.play()
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showingMoreOptions) {
            VideoMoreOptionsSheet(video: video,
                                  isSubscribed: $isSubscribed,
                                  isWatchLater: $isWatchLater)
                .presentationDetents([.medium])
                .background(
                    UIKitSheetConfigurator(
                        configuration: UIKitSheetConfiguration(
                            detents: [.medium()],
                            largestUndimmedDetentIdentifier: .medium,
                            prefersGrabberVisible: true,
                            prefersScrollingExpandsWhenScrolledToEdge: false,
                            preferredCornerRadius: 28
                        )
                    )
                )
        }
    }
    
    @inline(never)
    var secondaryOverlays: some View {
        primaryOverlays
            .sheet(isPresented: $showingShareSheet) {
            VideoShareSheet(items: [shareURLWithTimestamp()])
        }
        // 🔥 FIX: Video editor sheet (YouTube-style edit interface)
        .sheet(isPresented: $showingVideoEditor) {
            PostUploadEditorView(video: video)
                .background(
                    UIKitSheetConfigurator(
                        configuration: UIKitSheetConfiguration(
                            detents: [.large()],
                            largestUndimmedDetentIdentifier: .large,
                            prefersGrabberVisible: true,
                            prefersScrollingExpandsWhenScrolledToEdge: false,
                            preferredCornerRadius: 28
                        )
                    )
                )
        }
        .sheet(isPresented: $showingSubtitlePicker) {
            NavigationStack {
                List {
                    Button("Off") {
                        playerManager.selectSubtitle(option: nil)
                        showingSubtitlePicker = false
                    }
                    ForEach(Array(playerManager.availableSubtitleOptions().enumerated()), id: \.offset) { _, opt in
                        Button(opt.displayName ?? "Track") {
                            playerManager.selectSubtitle(option: opt)
                            showingSubtitlePicker = false
                        }
                    }
                }
                .navigationTitle("Subtitles & CC")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { showingSubtitlePicker = false } } }
            }
            .presentationDetents([.medium])
            .background(
                UIKitSheetConfigurator(
                    configuration: UIKitSheetConfiguration(
                        detents: [.medium()],
                        largestUndimmedDetentIdentifier: .medium,
                        prefersGrabberVisible: true,
                        prefersScrollingExpandsWhenScrolledToEdge: false,
                        preferredCornerRadius: 28
                    )
                )
            )
        }
        .sheet(isPresented: $showingUpNextList) {
            UpNextQueueSheet(current: video, queue: recommendedVideos) { v in
                playNext(v)
            }
            .presentationDetents([.medium, .large])
        }
    }
    
    @inline(never)
    var tertiaryOverlays: some View {
        secondaryOverlays
            // 🔥 YOUTUBE PARITY: Settings gear → full settings sheet
            .sheet(isPresented: $showingPlayerSettings) {
                PlayerSettingsSheet(
                    qualityLabel: videoQuality.displayName,
                    speedLabel: playbackRate == 1.0 ? "Normal" : String(format: "%.2gx", playbackRate),
                    audioLabel: currentAudioTrack,
                    captionsAvailable: effectivePlaybackSession?.capabilities.supportsCaptions == true &&
                        !activePlayerManager.availableSubtitleOptions().isEmpty,
                    chaptersAvailable: (video.chapters?.isEmpty == false) || !video.parsedChaptersFromDescription.isEmpty,
                    isLooping: $isLooping,
                    isAmbient: Binding(
                        get: { ambientService.isEnabled },
                        set: { newValue in
                            if newValue != ambientService.isEnabled {
                                ambientService.toggle()
                                showAmbientGlow = ambientService.isEnabled
                                if ambientService.isEnabled, let player = activePlayerManager.player {
                                    ambientService.startLiveExtraction(for: player)
                                }
                            }
                        }
                    ),
                    isTheater: $isTheaterMode,
                    showStats: $showDebugHUD,
                    onQuality: { showingQualitySelector = true },
                    onSpeed: { showingPlaybackSpeedSelector = true },
                    onCaptions: {
                        guard effectivePlaybackSession?.capabilities.supportsCaptions == true else { return }
                        showingSubtitlePicker = true
                    },
                    onChapters: {
                        if (video.chapters?.isEmpty == false) || !video.parsedChaptersFromDescription.isEmpty {
                            showingChapters = true
                        }
                    },
                    onAudio: { showingAudioTrackSelector = true }
                )
            }
        .confirmationDialog("Audio Track", isPresented: $showingAudioTrackSelector, titleVisibility: .visible) {
            Button("English (Original)") {
                currentAudioTrack = "English (Original)"
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Additional AI dub tracks will appear here when available for this video.")
        }
        .sheet(isPresented: $showingQualitySelector) {
            VideoQualitySelector(selectedQuality: $videoQuality) { quality in
                videoQuality = quality
                playerManager.setPreferredQuality(quality)
            }
            .presentationDetents([.fraction(0.4)])
            .background(
                UIKitSheetConfigurator(
                    configuration: UIKitSheetConfiguration(
                        detents: [.medium()],
                        largestUndimmedDetentIdentifier: .medium,
                        prefersGrabberVisible: true,
                        prefersScrollingExpandsWhenScrolledToEdge: false,
                        preferredCornerRadius: 28
                    )
                )
            )
        }
        .sheet(isPresented: $showingPlaybackSpeedSelector) {
            PlaybackSpeedSelector(selectedSpeed: $playbackRate) { speed in
                playbackRate = speed
                playerManager.setPlaybackRate(speed)
            }
            .presentationDetents([.fraction(0.4)])
            .background(
                UIKitSheetConfigurator(
                    configuration: UIKitSheetConfiguration(
                        detents: [.medium()],
                        largestUndimmedDetentIdentifier: .medium,
                        prefersGrabberVisible: true,
                        prefersScrollingExpandsWhenScrolledToEdge: false,
                        preferredCornerRadius: 28
                    )
                )
            )
        }
    }
    
}

// MARK: - Player surface
// Each screen is its own struct so SwiftUI compiles a separate function.
// The host only stores type-erased children, which keeps every frame small.

private struct PlayerSurfaceHost: View {
    let content: AnyView
    let membership: AnyView?
    let debugHUD: AnyView?
    @ObservedObject var ambient: AmbientModeService
    let reduceMotion: Bool

    var body: some View { framed }

    @inline(never)
    private var framed: some View {
        ZStack {
            content
            if let membership {
                membership
            }
        }
        .background {
            PlayerAmbientBackdrop(ambient: ambient, reduceMotion: reduceMotion)
        }
        .overlay(alignment: .topLeading) {
            if let debugHUD {
                debugHUD
            }
        }
    }
}

private struct PlayerAmbientBackdrop: View {
    @ObservedObject var ambient: AmbientModeService
    let reduceMotion: Bool

    var body: some View { backdrop }

    @inline(never)
    private var backdrop: some View {
        Group {
            if ambient.isEnabled {
                let palette = ambient.currentPalette
                LinearGradient(
                    colors: [
                        Color(palette.dominant),
                        Color(palette.secondary),
                        Color(palette.accent)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .blur(radius: 60)
                .scaleEffect(1.2)
                .opacity(0.75 * ambient.glowIntensity)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: ambient.transitionDuration),
                    value: palette.dominant
                )
            } else {
                Color.black
            }
        }
    }
}

private struct PlayerCircleButton: View {
    let systemName: String
    var iconSize: CGFloat = 14
    var weight: Font.Weight = .semibold

    var body: some View {
        ZStack {
            Circle()
                .fill(PlayerChrome.controlBackground)
                .frame(width: PlayerChrome.controlButtonSize, height: PlayerChrome.controlButtonSize)
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: weight))
                .foregroundColor(PlayerChrome.onSurface)
        }
    }
}

private struct YouTubeAdPlayerScreen: View {
    let ad: VideoAd
    @ObservedObject var adManager: GoogleIMAAdManager
    let onClose: () -> Void
    let onSkip: () -> Void

    var body: some View { layout }

    @inline(never)
    private var layout: some View {
        ZStack(alignment: .topLeading) {
            adVideo
            closeButton
            if adManager.isAdVideoReady {
                YouTubeStyleAdOverlay(
                    ad: ad,
                    adTimeRemaining: adManager.adTimeRemaining,
                    canSkip: adManager.canSkip,
                    onSkip: onSkip,
                    onLearnMore: openAdvertiser
                )
            }
        }
    }

    @inline(never)
    private var adVideo: some View {
        Group {
            if let player = adManager.adPlayer, adManager.isAdVideoReady {
                RawPlayerLayerView(player: player, videoGravity: .resizeAspect)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .onAppear {
                        if player.rate == 0 { player.play() }
                    }
            } else {
                Color.black
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.2)
                            Text("Loading ad...")
                                .font(.system(size: 13))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    }
            }
        }
    }

    @inline(never)
    private var closeButton: some View {
        HStack {
            Button(action: onClose) {
                PlayerCircleButton(systemName: "xmark")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Close video")
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .zIndex(50)
    }

    private func openAdvertiser() {
        guard let url = SafePlaybackURL.external(ad.clickURL) else { return }
        adManager.clickAd()
        UIApplication.shared.open(url)
    }
}

private struct YouTubeEmbedPlayerScreen: View {
    let videoID: String
    let title: String
    let onMinimize: () -> Void
    let onClose: () -> Void

    var body: some View { layout }

    @inline(never)
    @ViewBuilder
    private var layout: some View {
        YouTubePlayerView(
            videoID: videoID,
            autoplay: true,
            startTime: 0,
            muted: false,
            showControls: true
        )
        .frame(maxWidth: .infinity)
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .background(Color.black)

        HStack {
            Button(action: onMinimize) {
                PlayerCircleButton(systemName: "chevron.down", iconSize: 16)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Minimize")

            Spacer()

            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(PlayerChrome.onSurface)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: AppTheme.CornerRadius.sm).fill(PlayerChrome.scrimSoft))

            Spacer()

            Button(action: onClose) {
                PlayerCircleButton(systemName: "xmark")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Close video")
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct AuthorizedAVPlayerScreen: View {
    let layer: AnyView
    let promotion: AnyView
    let controls: AnyView
    let tap: AnyView
    let preroll: AnyView
    let endScreen: AnyView
    let poll: AnyView
    let shoppable: AnyView
    let infoCards: AnyView
    let status: AnyView

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        ZStack {
            layer
            promotion
            controls
            tap
            preroll
            endScreen
            poll
            shoppable
            infoCards
            status
        }
    }
}

private struct AVPlayerVideoLayerScreen: View {
    let player: AVPlayer?
    @Binding var pinchScale: CGFloat
    @Binding var lastPinchScale: CGFloat
    @Binding var showDebugHUD: Bool
    let reduceMotion: Bool
    let fallbackAspect: CGFloat
    @State private var aspect: CGFloat

    init(
        player: AVPlayer?,
        pinchScale: Binding<CGFloat>,
        lastPinchScale: Binding<CGFloat>,
        showDebugHUD: Binding<Bool>,
        reduceMotion: Bool,
        fallbackAspect: CGFloat
    ) {
        self.player = player
        self._pinchScale = pinchScale
        self._lastPinchScale = lastPinchScale
        self._showDebugHUD = showDebugHUD
        self.reduceMotion = reduceMotion
        let starting = Self.displayAspect(fallbackAspect)
        self.fallbackAspect = starting
        self._aspect = State(initialValue: starting)
    }

    var body: some View { framed }

    @inline(never)
    private var framed: some View {
        picture
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: player == nil)
            .onLongPressGesture(minimumDuration: 0.5) {
                withAnimation(reduceMotion ? nil : .spring()) { showDebugHUD.toggle() }
            }
    }

    @inline(never)
    private var picture: some View {
        Group {
            if let player {
                PiPEnabledVideoPlayer(player: player)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(aspect, contentMode: .fit)
                    .background(Color.black)
                    .scaleEffect(pinchScale)
                    .gesture(pinch)
                    .clipped()
                    .transition(.opacity)
            } else {
                Color.black
                    .frame(maxWidth: .infinity)
                    .aspectRatio(aspect, contentMode: .fit)
                    .overlay { ProgressView().tint(.white) }
                    .transition(.opacity)
            }
        }
        .task {
            await followVideoAspect()
        }
    }

    /// Width / height that fills the screen edge to edge. A 16:9 slot pillarboxes every narrower video.
    private static func displayAspect(_ ratio: CGFloat) -> CGFloat {
        guard ratio.isFinite, ratio > 0.2 else { return 16.0 / 9.0 }
        return min(max(ratio, 9.0 / 16.0), 21.0 / 9.0)
    }

    private func followVideoAspect() async {
        for _ in 0..<40 {
            if Task.isCancelled { return }
            if let item = player?.currentItem {
                let size = item.presentationSize
                if size.width > 1, size.height > 1 {
                    let next = Self.displayAspect(size.width / size.height)
                    if abs(next - aspect) > 0.01 {
                        await MainActor.run {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) {
                                aspect = next
                            }
                        }
                    }
                    return
                }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                pinchScale = max(1.0, min(3.0, lastPinchScale * value))
            }
            .onEnded { _ in
                lastPinchScale = pinchScale
                if pinchScale < 1.1 {
                    withAnimation(reduceMotion ? nil : .spring()) {
                        pinchScale = 1.0
                        lastPinchScale = 1.0
                    }
                }
            }
    }
}

private struct PaidPromotionBadgeScreen: View {
    let isVisible: Bool

    var body: some View {
        if isVisible {
            HStack {
                Text("Paid promotion")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.6))
                    .clipShape(Capsule())
                Spacer()
            }
            .padding(.top, 8)
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.opacity)
        }
    }
}

private struct PlayerControlsStack: View {
    let top: AnyView
    let center: AnyView
    let bottom: AnyView
    let interactive: Bool

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        VStack(spacing: 0) {
            top
            Spacer()
            center
            bottom
        }
        .transition(.opacity)
        .zIndex(200)
        .allowsHitTesting(interactive)
        .contentShape(Rectangle())
        .opacity(interactive ? 1 : 0)
    }
}

private struct PlayerTopBarScreen: View {
    let title: String
    let creator: User
    let controlsVisible: Bool
    let supportsCasting: Bool
    let onMinimize: () -> Void
    let onChannelTap: (String) -> Void
    let onHashtagTap: (String) -> Void
    let onSettings: () -> Void
    let onClose: () -> Void

    var body: some View { bar }

    @inline(never)
    private var bar: some View {
        HStack {
            Button(action: onMinimize) {
                PlayerCircleButton(systemName: "chevron.down", iconSize: 16)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Minimize to Picture in Picture")

            Spacer()

            InteractiveRichTextTitleView(
                title: title,
                onChannelTap: onChannelTap,
                onHashtagTap: onHashtagTap,
                textColor: .white,
                channelMapper: ChannelMentionMapper(creator: creator)
            )
            .font(.system(size: 15, weight: .medium))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.8), radius: 2)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: AppTheme.CornerRadius.sm).fill(PlayerChrome.scrimSoft))

            Spacer()

            buttons
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .background(PlayerChrome.topGradient)
        .opacity(controlsVisible ? 1 : 0)
    }

    @inline(never)
    private var buttons: some View {
        HStack(spacing: 10) {
            if supportsCasting {
                AirPlayRoutePickerView()
                    .frame(width: PlayerChrome.controlButtonSize, height: PlayerChrome.controlButtonSize)
                    .background(Circle().fill(PlayerChrome.controlBackground))
                    .accessibilityLabel("Cast or AirPlay")
            }
            Button(action: onSettings) {
                PlayerCircleButton(systemName: "gearshape.fill")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Player settings")
            Button(action: onClose) {
                PlayerCircleButton(systemName: "xmark")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Close video")
        }
    }
}

private struct PlayerCenterControlsScreen: View {
    let isPlaying: Bool
    let controlsVisible: Bool
    let onRewind: () -> Void
    let onPlayPause: () -> Void
    let onForward: () -> Void

    var body: some View { controls }

    @inline(never)
    private var controls: some View {
        HStack(spacing: 24) {
            transportButton(systemName: "gobackward.10", size: 28, width: 60, label: "Seek backward 10 seconds", action: onRewind)
            transportButton(
                systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill",
                size: 56,
                width: 80,
                label: isPlaying ? "Pause" : "Play",
                action: onPlayPause
            )
            transportButton(systemName: "goforward.10", size: 28, width: 60, label: "Seek forward 10 seconds", action: onForward)
        }
        .padding(.bottom, 18)
        .opacity(controlsVisible ? 1 : 0)
        .allowsHitTesting(controlsVisible)
    }

    private func transportButton(systemName: String, size: CGFloat, width: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(PlayerChrome.onSurface)
        }
        .frame(width: width, height: width)
        .contentShape(Rectangle())
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
    }
}

private struct PlayerBottomStack: View {
    let scrubber: AnyView
    let times: AnyView
    let visible: Bool

    var body: some View {
        VStack {
            scrubber
            times
        }
        .background(PlayerChrome.bottomGradient)
        .opacity(visible ? 1 : 0)
    }
}

private struct PlayerScrubberChrome: View {
    let core: AnyView
    let chapters: AnyView
    let preview: AnyView
    let heatmap: AnyView

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        core
            .overlay(alignment: .bottomLeading) { chapters }
            .overlay(alignment: .topLeading) { preview }
            .overlay(alignment: .bottom) { heatmap }
    }
}

private struct PlayerScrubberControl: View {
    @Binding var isScrubbing: Bool
    @Binding var scrubFraction: Double
    @Binding var scrubPreviewImage: UIImage?
    let currentTime: TimeInterval
    let duration: TimeInterval
    let formatTime: (TimeInterval) -> String
    let onSeek: (Double) -> Void
    let onThumbnail: (TimeInterval) -> UIImage?
    let onSwipeBack: () -> Void
    let onSwipeForward: () -> Void

    var body: some View { scrubber }

    @inline(never)
    private var scrubber: some View {
        UIKitVideoScrubber(
            value: Binding(
                get: { isScrubbing ? scrubFraction : (duration > 0 ? currentTime / duration : 0) },
                set: { scrubFraction = max(0, min(1, $0)) }
            ),
            tintColor: .white,
            minimumTrackColor: .white,
            maximumTrackColor: UIColor.white.withAlphaComponent(0.35),
            onEditingChanged: { editing in
                isScrubbing = editing
                if editing {
                    scrubFraction = duration > 0 ? currentTime / duration : 0
                } else {
                    onSeek(scrubFraction)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        scrubPreviewImage = nil
                    }
                }
            },
            onScrubChanged: { fraction in
                scrubFraction = max(0, min(1, fraction))
                scrubPreviewImage = onThumbnail(duration * scrubFraction)
            },
            accessibilityValueText: "\(formatTime(isScrubbing ? duration * scrubFraction : currentTime)) of \(formatTime(duration))"
        )
        .frame(height: 32)
        .padding(.horizontal, 20)
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if value.translation.width > 80 { onSwipeBack() }
                    if value.translation.width < -80 { onSwipeForward() }
                }
        )
    }
}

private struct PlayerChapterTicksScreen: View {
    let chapters: [Video.Chapter]
    let duration: TimeInterval
    let hoveredChapter: Video.Chapter?
    let tooltipX: CGFloat
    let formatTime: (TimeInterval) -> String
    let onHover: (CGFloat, CGFloat, [Video.Chapter]) -> Void
    let onClearHover: () -> Void

    var body: some View { ticks }

    @inline(never)
    @ViewBuilder
    private var ticks: some View {
        if !chapters.isEmpty, duration > 0 {
            GeometryReader { geometry in
                let trackWidth = geometry.size.width - 40
                let sorted = chapters.sorted { $0.start < $1.start }
                ZStack(alignment: .topLeading) {
                    ForEach(sorted) { chapter in
                        let progress = max(0, min(1, chapter.start / duration))
                        Rectangle()
                            .fill(Color.white.opacity(0.45))
                            .frame(width: 1, height: 8)
                            .offset(x: CGFloat(progress) * trackWidth)
                    }
                    if let hoveredChapter {
                        VStack(spacing: 4) {
                            Text(hoveredChapter.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                            Text(formatTime(hoveredChapter.start))
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.8))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .offset(x: max(0, min(trackWidth - 120, tooltipX - 60)), y: -50)
                        .transition(.opacity.combined(with: .scale))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            onHover(value.location.x, trackWidth, sorted)
                        }
                        .onEnded { _ in onClearHover() }
                )
            }
            .frame(height: 50)
            .padding(.horizontal, 28)
        }
    }
}

private struct PlayerScrubPreviewScreen: View {
    let isScrubbing: Bool
    let image: UIImage?
    let fraction: Double
    let duration: TimeInterval
    let formatTime: (TimeInterval) -> String

    var body: some View { preview }

    @inline(never)
    @ViewBuilder
    private var preview: some View {
        if isScrubbing, let image, duration > 0 {
            GeometryReader { geo in
                let x = CGFloat(fraction) * max(0, geo.size.width - 160)
                VStack(spacing: 6) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 160, height: 90)
                        .clipped()
                        .cornerRadius(8)
                        .shadow(radius: 3)
                    Text(formatTime(duration * fraction))
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Capsule())
                }
                .offset(x: x, y: -100)
                .transition(.opacity)
            }
        }
    }
}

private struct PlayerHeatmapBarScreen: View {
    let isVisible: Bool
    let segments: [EngagementSegment]
    let duration: TimeInterval

    var body: some View { bar }

    @inline(never)
    @ViewBuilder
    private var bar: some View {
        if isVisible, duration > 0 {
            GeometryReader { geo in
                let width = geo.size.width - 40
                HStack(spacing: 0) {
                    ForEach(segments) { segment in
                        let start = CGFloat(segment.startSec / duration) * width
                        let end = CGFloat(segment.endSec / duration) * width
                        Rectangle()
                            .fill(Color.orange.opacity(segment.replayIntensity * 0.6))
                            .frame(width: max(2, end - start), height: 4)
                            .offset(x: start)
                    }
                }
            }
            .frame(height: 4)
            .padding(.horizontal, 20)
            .allowsHitTesting(false)
        }
    }
}

private struct PlayerTimeRowScreen: View {
    let currentTime: String
    let duration: String
    let rateLabel: String
    let rateIsDefault: Bool
    let queueIsOpen: Bool
    let onSpeed: () -> Void
    let onQueue: () -> Void
    let onFullscreen: () -> Void

    var body: some View { row }

    @inline(never)
    private var row: some View {
        HStack {
            Text(currentTime)
                .foregroundColor(PlayerChrome.onSurface)
                .font(.caption.monospacedDigit())
            Spacer()
            Button(action: onSpeed) {
                Text(rateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(rateIsDefault ? PlayerChrome.onSurface : PlayerChrome.accent)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Playback speed, \(rateLabel)")
            .accessibilityHint("Opens playback speed options")
            Button(action: onQueue) {
                Image(systemName: "list.bullet")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(queueIsOpen ? PlayerChrome.accent : PlayerChrome.onSurface)
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Up next queue")
            .accessibilityAddTraits(queueIsOpen ? [.isButton, .isSelected] : .isButton)
            Text(duration)
                .foregroundColor(PlayerChrome.onSurface)
                .font(.caption.monospacedDigit())
            Button(action: onFullscreen) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(PlayerChrome.onSurface)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Fullscreen")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }
}

private struct PlayerTapAreaScreen: View {
    @ObservedObject var playerManager: VideoPlayerManager
    @ObservedObject var controlsCoordinator: PlayerControlsCoordinator
    @Binding var playbackRate: Float
    @Binding var savedPlaybackRate: Float
    @Binding var isLongPressSpeedUp: Bool
    @Binding var showSpeedUpIndicator: Bool
    @Binding var isHorizontalSeeking: Bool
    @Binding var seekStartTime: TimeInterval
    @Binding var seekDeltaSeconds: TimeInterval
    @Binding var currentBrightness: CGFloat
    @Binding var currentVolume: Float
    @Binding var verticalSwipeStartY: CGFloat
    @Binding var lastBrightnessFeedbackStep: Int
    @Binding var lastVolumeFeedbackStep: Int
    @Binding var showSeekRippleBackward: Bool
    @Binding var showSeekRippleForward: Bool
    let reduceMotion: Bool
    let onSingleTap: () -> Void

    var body: some View { capture }

    @inline(never)
    private var capture: some View {
        PlayerTapCaptureView(
            onSingleTap: onSingleTap,
            onDoubleTap: handleDoubleTap,
            onLongPressStateChanged: handleLongPress,
            onPanChanged: handlePanChanged,
            onPanEnded: handlePanEnded
        )
        .zIndex(1)
    }

    private func handleDoubleTap(_ location: CGPoint, _ size: CGSize) {
        let isLeft = location.x < size.width / 2
        if isLeft {
            playerManager.seekBackward(10)
            showSeekRippleBackward = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                showSeekRippleBackward = false
            }
        } else {
            playerManager.seekForward(10)
            showSeekRippleForward = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                showSeekRippleForward = false
            }
        }
        HapticManager.shared.impact(style: .medium)
    }

    private func handleLongPress(_ isActive: Bool) {
        if isActive {
            guard !isLongPressSpeedUp else { return }
            savedPlaybackRate = playbackRate
            playbackRate = 2.0
            playerManager.setPlaybackRate(2.0)
            isLongPressSpeedUp = true
            withAnimation(reduceMotion ? nil : .spring(response: 0.2)) {
                showSpeedUpIndicator = true
            }
            HapticManager.shared.impact(style: .medium)
        } else if isLongPressSpeedUp {
            playbackRate = savedPlaybackRate
            playerManager.setPlaybackRate(savedPlaybackRate)
            isLongPressSpeedUp = false
            withAnimation(reduceMotion ? nil : .spring(response: 0.2)) {
                showSpeedUpIndicator = false
            }
            HapticManager.shared.impact(style: .light)
        }
    }

    private func handlePanChanged(_ startLocation: CGPoint, _ translation: CGPoint, _ location: CGPoint, _ size: CGSize) {
        let screenWidth = size.width
        let playerHeight = max(size.height, 1)
        let dx = translation.x
        let dy = translation.y

        if !isHorizontalSeeking && !controlsCoordinator.showBrightnessOverlay && !controlsCoordinator.showVolumeOverlay {
            if abs(dx) > abs(dy) && abs(dx) > 20 {
                isHorizontalSeeking = true
                seekStartTime = playerManager.currentTime
                seekDeltaSeconds = 0
            } else if abs(dy) > abs(dx) && abs(dy) > 20 {
                if startLocation.x < screenWidth * 0.5 {
                    controlsCoordinator.beginBrightnessOverlay()
                    currentBrightness = UIScreen.main.brightness
                } else {
                    controlsCoordinator.beginVolumeOverlay()
                    currentVolume = playerManager.player?.volume ?? currentVolume
                }
                verticalSwipeStartY = startLocation.y
            }
        }

        if isHorizontalSeeking {
            let seekScale = min(playerManager.duration, 60.0) / max(screenWidth, 1)
            seekDeltaSeconds = Double(dx) * seekScale
            controlsCoordinator.beginSeekOverlay()
        }

        if controlsCoordinator.showBrightnessOverlay {
            let brightnessChange = (verticalSwipeStartY - location.y) / playerHeight * 0.7
            let newBrightness = max(0, min(1, currentBrightness + brightnessChange))
            UIScreen.main.brightness = newBrightness
            noteStep(newBrightness, step: $lastBrightnessFeedbackStep)
            controlsCoordinator.pauseAutoHideForTransientOverlay()
        }

        if controlsCoordinator.showVolumeOverlay {
            let volumeChange = Float((verticalSwipeStartY - location.y) / playerHeight) * 0.7
            let newVolume = max(0, min(1, currentVolume + volumeChange))
            playerManager.player?.volume = newVolume
            noteStep(CGFloat(newVolume), step: $lastVolumeFeedbackStep)
            controlsCoordinator.pauseAutoHideForTransientOverlay()
        }
    }

    private func handlePanEnded(_ start: CGPoint, _ translation: CGPoint, _ location: CGPoint, _ size: CGSize) {
        if isHorizontalSeeking {
            let targetTime = max(0, min(playerManager.duration, seekStartTime + seekDeltaSeconds))
            let progress = playerManager.duration > 0 ? targetTime / playerManager.duration : 0
            playerManager.seek(to: progress)
            HapticManager.shared.impact(style: .light)
        }
        if controlsCoordinator.showBrightnessOverlay {
            currentBrightness = UIScreen.main.brightness
            lastBrightnessFeedbackStep = -1
            controlsCoordinator.endBrightnessOverlay()
        }
        if controlsCoordinator.showVolumeOverlay {
            currentVolume = playerManager.player?.volume ?? 0.5
            lastVolumeFeedbackStep = -1
            controlsCoordinator.endVolumeOverlay()
        }
        isHorizontalSeeking = false
        seekDeltaSeconds = 0
        controlsCoordinator.endSeekOverlay()
    }

    private func noteStep(_ normalizedValue: CGFloat, step: Binding<Int>) {
        let clamped = max(0, min(1, normalizedValue))
        let next = Int((clamped * 10).rounded())
        guard next != step.wrappedValue else { return }
        step.wrappedValue = next
        HapticManager.shared.impact(style: .light)
    }
}

private struct PlayerPrerollScreen: View {
    let url: String?
    let onFinish: () -> Void

    var body: some View {
        if let url {
            AdPlayerOverlay(adUrl: url, onFinish: onFinish)
                .frame(maxWidth: .infinity)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .transition(.opacity)
                .zIndex(100)
        }
    }
}

private struct PlayerEndScreenView: View {
    let next: Video?
    let countdown: Int
    let formatTime: (TimeInterval) -> String
    let onCancel: () -> Void
    let onClose: () -> Void
    let onPlay: (Video) -> Void

    var body: some View { layout }

    @inline(never)
    @ViewBuilder
    private var layout: some View {
        if let next {
            PlayerEndScreenLayout(
                next: next,
                countdown: countdown,
                formatTime: formatTime,
                onCancel: onCancel,
                onClose: onClose,
                onPlay: { onPlay(next) }
            )
        }
    }
}

private struct PlayerEndScreenLayout: View {
    let next: Video
    let countdown: Int
    let formatTime: (TimeInterval) -> String
    let onCancel: () -> Void
    let onClose: () -> Void
    let onPlay: () -> Void

    var body: some View { card }

    @inline(never)
    private var card: some View {
        ZStack(alignment: .topTrailing) {
            Rectangle().fill(Color.black.opacity(0.85))
            VStack(spacing: 0) {
                Text("Up next in \(countdown)s")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                preview
                Spacer()
                PlayerEndScreenActions(
                    countdown: countdown,
                    onCancel: onCancel,
                    onClose: onClose,
                    onPlay: onPlay
                )
            }
            Button(action: onClose) {
                PlayerCircleButton(systemName: "xmark")
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .accessibilityLabel("Close video")
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.95)),
            removal: .opacity
        ))
        .zIndex(300)
    }

    @inline(never)
    private var preview: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                CachedAsyncImage(url: URL(string: next.thumbnailURL)) { image in
                    image.resizable().aspectRatio(16 / 9, contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .overlay(Image(systemName: "photo").foregroundColor(.white.opacity(0.5)).font(.system(size: 20)))
                }
                .frame(width: 120, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                if next.duration > 0 {
                    Text(formatTime(TimeInterval(next.duration)))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.8))
                        .cornerRadius(2)
                        .padding(3)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(next.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(next.creator.displayName)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
    }
}

private struct PlayerEndScreenActions: View {
    let countdown: Int
    let onCancel: () -> Void
    let onClose: () -> Void
    let onPlay: () -> Void

    var body: some View { actions }

    @inline(never)
    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                HapticManager.shared.impact(style: .light)
                onCancel()
            } label: {
                Text("Cancel")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.15)))
            }
            .buttonStyle(.plain)
            Button {
                HapticManager.shared.impact(style: .medium)
                onClose()
            } label: {
                Text("Close")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close video")
            Button {
                HapticManager.shared.impact(style: .medium)
                onPlay()
            } label: {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Color.black.opacity(0.2), lineWidth: 2).frame(width: 18, height: 18)
                        Circle()
                            .trim(from: 0, to: CGFloat(countdown) / 5.0)
                            .stroke(Color.black, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .frame(width: 18, height: 18)
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: countdown)
                        Image(systemName: "play.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(.black)
                    }
                    Text("Play now")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.black)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 32)
    }
}

private struct PlayerPollOverlayScreen: View {
    let isEnabled: Bool
    @Binding var poll: VideoPoll?
    let userID: String?
    let onVote: (String, String, String) -> Void

    var body: some View { overlay }

    @inline(never)
    @ViewBuilder
    private var overlay: some View {
        if isEnabled, let current = poll {
            VideoPollOverlayView(
                poll: Binding(
                    get: { poll ?? current },
                    set: { poll = $0 }
                ),
                onVote: { optionID in
                    guard let userID else { return }
                    onVote(current.id, optionID, userID)
                },
                onDismiss: {
                    withAnimation(.easeOut(duration: 0.25)) { poll = nil }
                }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
            .zIndex(200)
        }
    }
}

private struct PlayerShoppableTagsScreen: View {
    let isEnabled: Bool
    let tags: [VideoProductTag]

    var body: some View { chips }

    @inline(never)
    @ViewBuilder
    private var chips: some View {
        if isEnabled, !tags.isEmpty {
            VStack {
                Spacer()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(tags) { tag in
                            Button {
                                UIApplication.shared.open(tag.merchantURL)
                                HapticManager.shared.impact(style: .light)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "bag.fill").font(.system(size: 11))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(tag.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .lineLimit(1)
                                        if let price = tag.price, let currency = tag.currency {
                                            Text("\(currency) \(price)")
                                                .font(.system(size: 10))
                                                .opacity(0.85)
                                        }
                                    }
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.black.opacity(0.75)))
                                .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 80)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(190)
        }
    }
}

private struct PlayerInfoCardsScreen: View {
    @ObservedObject var manager: InfoCardPlaybackManager

    var body: some View { cards }

    @inline(never)
    private var cards: some View {
        InfoCardsContainerView(manager: manager) { card in
            if let urlString = card.destination.urlString {
                if urlString.hasPrefix("mychannel://"), let url = URL(string: urlString) {
                    UIApplication.shared.open(url)
                } else if let url = SafePlaybackURL.external(urlString) {
                    UIApplication.shared.open(url)
                } else if let url = URL(string: urlString),
                          url.scheme?.lowercased() == "https",
                          url.host != nil {
                    UIApplication.shared.open(url)
                }
            }
            HapticManager.shared.impact(style: .light)
        }
        .zIndex(180)
    }
}

private struct PlayerStatusStack: View {
    let loading: AnyView
    let gestures: AnyView
    let levels: AnyView
    let smart: AnyView

    var body: some View {
        ZStack {
            loading
            gestures
            levels
            smart
        }
    }
}

private struct PlayerLoadingErrorScreen: View {
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        ZStack {
            if isLoading { PlayerLoadingIndicator() }
            if let errorMessage {
                PlayerErrorOverlay(message: errorMessage, onRetry: onRetry, onClose: onClose)
            }
        }
    }
}

private struct PlayerLoadingIndicator: View {
    var body: some View {
        ZStack {
            Circle().fill(.black.opacity(0.6)).frame(width: 80, height: 80)
            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white)).scaleEffect(1.2)
        }
        .zIndex(100)
    }
}

private struct PlayerErrorOverlay: View {
    let message: String
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View { overlay }

    @inline(never)
    private var overlay: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.9)
            VStack(spacing: 20) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundColor(.red)
                VStack(spacing: 8) {
                    Text("Video Error")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                    Text(message)
                        .font(.system(size: 16))
                        .foregroundColor(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                HStack(spacing: 12) {
                    Button(action: onRetry) {
                        Text("Retry")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(AppTheme.Colors.primary))
                    }
                    Button(action: onClose) {
                        Text("Close Video")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 1))
                    }
                }
            }
            .padding(.top, 24)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(12)
                    .background(Color.black.opacity(0.6), in: Circle())
            }
            .padding(16)
            .accessibilityLabel("Close video")
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .transition(.opacity)
        .zIndex(200)
    }
}

private struct PlayerGestureIndicatorScreen: View {
    let showBackward: Bool
    let showForward: Bool
    let showSpeed: Bool
    let showSeek: Bool
    let seekLabel: String
    let seekDelta: TimeInterval

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        ZStack {
            if showBackward { PlayerSeekRippleScreen(isForward: false) }
            if showForward { PlayerSeekRippleScreen(isForward: true) }
            if showSpeed { PlayerSpeedBadge() }
            if showSeek { PlayerSeekBadge(label: seekLabel, delta: seekDelta) }
        }
    }
}

private struct PlayerSeekRippleScreen: View {
    let isForward: Bool

    var body: some View { ripple }

    @inline(never)
    private var ripple: some View {
        HStack {
            if isForward { Spacer() }
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.2))
                    .frame(width: 300, height: 300)
                    .offset(x: isForward ? 150 : -150)
                VStack(spacing: 8) {
                    HStack(spacing: 2) {
                        Image(systemName: isForward ? "play.fill" : "backward.fill")
                        Image(systemName: isForward ? "play.fill" : "backward.fill")
                        Image(systemName: isForward ? "play.fill" : "backward.fill")
                    }
                    .font(.system(size: 14))
                    Text("10 seconds")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundColor(.white)
                .offset(x: isForward ? 40 : -40)
            }
            .frame(width: UIScreen.main.bounds.width / 2)
            .clipped()
            if !isForward { Spacer() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.opacity)
        .zIndex(340)
    }
}

private struct PlayerSpeedBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "forward.fill").font(.system(size: 12, weight: .bold))
            Text("2x").font(.system(size: 14, weight: .bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.7)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 60)
        .zIndex(350)
        .transition(.scale.combined(with: .opacity))
        .allowsHitTesting(false)
    }
}

private struct PlayerSeekBadge: View {
    let label: String
    let delta: TimeInterval

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
            HStack(spacing: 4) {
                Image(systemName: delta >= 0 ? "forward.fill" : "backward.fill").font(.system(size: 11))
                Text("\(delta >= 0 ? "+" : "")\(Int(delta))s")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(.white.opacity(0.8))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.7)))
        .zIndex(350)
        .allowsHitTesting(false)
    }
}

private struct PlayerLevelOverlayScreen: View {
    let showBrightness: Bool
    let showVolume: Bool
    let brightness: CGFloat
    let volume: Float

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        ZStack {
            if showBrightness { PlayerBrightnessBadge(level: brightness) }
            if showVolume { PlayerVolumeBadge(level: volume) }
        }
    }
}

private struct PlayerBrightnessBadge: View {
    let level: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: level > 0.5 ? "sun.max.fill" : "sun.min.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(level), total: 1.0)
                    .progressViewStyle(LinearProgressViewStyle(tint: .white))
                    .frame(width: 120)
                Text("\(Int(level * 100))%")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Capsule().fill(Color.black.opacity(0.75)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 24)
        .padding(.vertical, 100)
        .zIndex(350)
        .allowsHitTesting(false)
        .transition(.scale.combined(with: .opacity))
    }
}

private struct PlayerVolumeBadge: View {
    let level: Float

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 4) {
                ProgressView(value: Double(level), total: 1.0)
                    .progressViewStyle(LinearProgressViewStyle(tint: .white))
                    .frame(width: 120)
                Text("\(Int(level * 100))%")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
            }
            Image(systemName: level > 0.5 ? "speaker.wave.3.fill" : "speaker.wave.1.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 24)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Capsule().fill(Color.black.opacity(0.75)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 24)
        .padding(.vertical, 100)
        .zIndex(350)
        .allowsHitTesting(false)
        .transition(.scale.combined(with: .opacity))
    }
}

private struct PlayerSmartBadgeScreen: View {
    let showDub: Bool
    let showSynthesizing: Bool
    let audioTrack: String
    let showReplay: Bool
    let replayVisible: Bool
    let playbackTime: TimeInterval
    let reduceMotion: Bool
    let showSilence: Bool
    let comment: String?

    var body: some View { stack }

    @inline(never)
    private var stack: some View {
        ZStack {
            if showDub { PlayerDubBadge(title: "\(audioTrack) • AI Dubbed", synthesizing: false) }
            if showSynthesizing { PlayerDubBadge(title: "Synthesizing \(audioTrack)...", synthesizing: true) }
            if showReplay { PlayerReplayBadge(isVisible: replayVisible, playbackTime: playbackTime, reduceMotion: reduceMotion) }
            if showSilence { PlayerSilenceBadge() }
            if let comment { PlayerCommentBubble(text: comment) }
        }
    }
}

private struct PlayerDubBadge: View {
    let title: String
    let synthesizing: Bool

    var body: some View {
        HStack(spacing: synthesizing ? 8 : 6) {
            if synthesizing {
                ProgressView().tint(.green).scaleEffect(0.8)
            } else {
                Image(systemName: "waveform.circle.fill").foregroundColor(.green)
            }
            Text(title).font(.system(size: 12, weight: .bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.7)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.top, 60)
        .padding(.trailing, 20)
        .zIndex(340)
        .allowsHitTesting(false)
        .transition(.scale.combined(with: .opacity))
    }
}

private struct PlayerReplayBadge: View {
    let isVisible: Bool
    let playbackTime: TimeInterval
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "flame.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.orange)
            Text("Most replayed")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.7)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.leading, 20)
        .padding(.bottom, 60)
        .zIndex(340)
        .allowsHitTesting(false)
        .opacity(isVisible ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut, value: playbackTime)
    }
}

private struct PlayerSilenceBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform.slash").font(.system(size: 12, weight: .bold))
            Text("Skipping silence").font(.system(size: 13, weight: .semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.7)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 60)
        .zIndex(340)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

private struct PlayerCommentBubble: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "bubble.left.fill")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.7))
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.75)))
        .frame(maxWidth: 280, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.leading, 16)
        .padding(.bottom, 80)
        .zIndex(345)
        .allowsHitTesting(false)
        .transition(.scale.combined(with: .opacity))
    }
}

private struct MembershipGateScreen: View {
    let onJoin: () -> Void
    let onClose: () -> Void

    var body: some View { gate }

    @inline(never)
    private var gate: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.85)
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.white)
                Text("Members Only")
                    .font(.title2.bold())
                    .foregroundColor(.white)
                Text("Join this channel to watch this video.")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                Button(action: onJoin) {
                    Text("Join channel")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 28)
                        .background(Capsule().fill(AppTheme.Colors.primary))
                }
                .accessibilityLabel("Join channel membership")
                Button(action: onClose) {
                    Text("Close")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("Close video")
            }
            .padding(24)
            Button(action: onClose) {
                PlayerCircleButton(systemName: "xmark")
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .accessibilityLabel("Close video")
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .transition(.opacity)
        .zIndex(400)
    }
}

private struct PlayerDebugHUDScreen: View {
    let stats: VideoPlayerManager.PlaybackStats

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("⚙️ Debug HUD").font(.caption2).bold().foregroundColor(.white)
            Text("Res: \(stats.width)x\(stats.height)").font(.caption2).foregroundColor(.white)
            Text("Bitrate: \(stats.bitrateKbps) kbps").font(.caption2).foregroundColor(.white)
            Text(String(format: "FPS: %.1f", stats.fps)).font(.caption2).foregroundColor(.white)
            Text(String(format: "Time: %.1f/%.1f", stats.currentTime, stats.duration)).font(.caption2).foregroundColor(.white)
        }
        .padding(8)
        .background(Color.black.opacity(0.6))
        .cornerRadius(8)
        .padding(12)
        .transition(.opacity)
    }
}

/// Standalone so SwiftUI does not fold this gate into VideoDetailView's body.
/// That fold overflowed the stack and crashed on Play.
private struct PlaybackAuthorizationGate: View {
    let state: VideoDetailView.PlaybackAuthorizationState
    let checkingMessage: String
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
            gateContent
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Close video")
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
    }

    @ViewBuilder
    private var gateContent: some View {
        switch state {
        case .checking:
            VStack(spacing: AppTheme.Spacing.md) {
                ProgressView()
                    .tint(.white)
                Text(checkingMessage)
                    .font(AppTheme.Typography.body)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(checkingMessage)
        case .blocked(let message):
            VStack(spacing: AppTheme.Spacing.md) {
                Image(systemName: message.localizedCaseInsensitiveContains("offline") || message.localizedCaseInsensitiveContains("internet")
                      ? "wifi.slash"
                      : "lock.shield")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white)
                    .accessibilityHidden(true)
                Text(message)
                    .font(AppTheme.Typography.body)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Retry", action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                    Button("Close", action: onClose)
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .frame(minHeight: 44)
                }
            }
            .padding(AppTheme.Spacing.lg)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(message)
        case .allowed:
            EmptyView()
        }
    }
}
