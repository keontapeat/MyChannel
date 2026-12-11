import SwiftUI
import AVKit
import AVFoundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

struct StoryProfilePresentation: Identifiable {
    let id: String
    let user: User
}

struct StoryInsightsSnapshot {
    let views: Int
    let likes: Int
    let replies: Int
    let shares: Int
}

// MARK: - Instagram-Style Stories Pager
// Groups stories by user. Progress bars = one per story within current user.
// After last story of a user → auto-advance to next user.
// Swipe left/right = jump between users. Tap left/right = prev/next story.
// Swipe down = dismiss. Long press = pause. Double-tap = like.

struct AssetStoriesPagerView: View {
    let initialUserIndex: Int
    let onDismiss: () -> Void

    @State private var liveUserGroups: [UserStoryGroup]
    @State private var userIndex: Int
    @State private var storyIndex: Int = 0
    @State private var progress: Double = 0
    @State private var isPaused: Bool = false
    @State private var dragOffset: CGSize = .zero
    @State private var timer: Timer?
    @State private var transitionDirection: Int = 0 // -1 left, 0 none, 1 right

    // UX
    @State private var showHeartBurst: Bool = false
    @State private var heartScale: CGFloat = 0.6
    @State private var headerVisible: Bool = true
    @State private var isStoryLiked: Bool = false

    // Three-dot menu
    @State private var showStoryOptions: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var showArchiveConfirm: Bool = false
    @State private var isDeletingStory: Bool = false
    @State private var isArchivingStory: Bool = false
    @State private var storyActionErrorMessage: String?
    @State private var showStoryActionError: Bool = false
    @State private var showingReplyComposer: Bool = false
    @State private var replyText: String = ""
    @State private var showingReportSheet: Bool = false
    @State private var showingShareSheet: Bool = false
    @State private var presentedProfile: StoryProfilePresentation?
    @State private var isSubmittingReply: Bool = false
    @State private var isLikingStory: Bool = false
    @State private var currentPlayer: AVPlayer?
    @State private var currentVideoDuration: TimeInterval?
    @State private var playerEndObserver: NSObjectProtocol?
    @State private var showingInsightsSheet: Bool = false
    @State private var storyInsights = StoryInsightsSnapshot(views: 0, likes: 0, replies: 0, shares: 0)
    @State private var showingArchiveSheet: Bool = false
    @State private var showingHighlightPrompt: Bool = false
    @State private var highlightTitle: String = "Favorites"

    // Interactive stickers (loaded from the full Story doc for the current item)
    @State private var currentFullStory: Story?
    @State private var loadedStoryCache: [String: Story] = [:]
    @State private var activePoll: StoryPoll?
    @State private var activeQuestionPrompt: String?
    @State private var activeQuestionId: String?
    @State private var questionResponse: String = ""
    @State private var activeSlider: (id: String, prompt: String, emoji: String)?
    @State private var sliderValue: Double = 0.5
    @State private var showSeenBySheet: Bool = false
    @State private var seenByViewers: [User] = []
    @State private var seenByLikedUserIds: Set<String> = []
    @State private var isLoadingSeenBy: Bool = false
    @State private var archivedStories: [Story] = []
    @State private var manuallyArchivedStoryIds: Set<String> = []
    @State private var isStoryAudioMuted: Bool = false
    @State private var musicPlayer: AVPlayer?
    @State private var musicLoopObserver: NSObjectProtocol?

    @EnvironmentObject private var appState: AppState

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Tunables
    private let imageDuration: TimeInterval = 5.0
    private let videoDuration: TimeInterval = 8.0

    // Legacy init (flat story list, single user)
    init(stories: [AssetStory], initialIndex: Int = 0, onDismiss: @escaping () -> Void) {
        let groups = UserStoryGroup.group(from: stories)
        self.initialUserIndex = 0
        self.onDismiss = onDismiss
        _liveUserGroups = State(initialValue: groups)
        _userIndex = State(initialValue: 0)
        let safeStory = min(max(0, initialIndex), max(stories.count - 1, 0))
        _storyIndex = State(initialValue: safeStory)
    }

    private func configurePlaybackForCurrentStory() {
        tearDownPlayer()
        currentVideoDuration = nil

        guard let story = currentStory else { return }

        switch story.media {
        case .image:
            break
        case .video(let resource):
            guard let url = resolvedMediaURL(from: resource) else { return }
            let playerItem = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: playerItem)
            player.actionAtItemEnd = .pause
            currentPlayer = player

            Task {
                let duration = await loadVideoDuration(from: playerItem)
                await MainActor.run {
                    if currentStory?.stableStoryId == story.stableStoryId {
                        currentVideoDuration = duration
                        resetProgress()
                        if !isPaused {
                            currentPlayer?.play()
                        }
                    }
                }
            }

            playerEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: playerItem,
                queue: .main
            ) { _ in
                nextStory()
            }

            player.isMuted = isStoryAudioMuted
            if !isPaused {
                player.play()
            }
        }
    }

    private func tearDownPlayer() {
        if let observer = playerEndObserver {
            NotificationCenter.default.removeObserver(observer)
            playerEndObserver = nil
        }
        currentPlayer?.pause()
        currentPlayer = nil
        tearDownMusicPlayer()
    }

    private func tearDownMusicPlayer() {
        if let observer = musicLoopObserver {
            NotificationCenter.default.removeObserver(observer)
            musicLoopObserver = nil
        }
        musicPlayer?.pause()
        musicPlayer = nil
    }

    private var hasStoryAudio: Bool {
        if case .video? = currentStory?.media { return true }
        if let music = currentFullStory?.music, !music.previewURL.isEmpty { return true }
        return false
    }

    private func applyStoryMuteState() {
        currentPlayer?.isMuted = isStoryAudioMuted
        musicPlayer?.isMuted = isStoryAudioMuted
    }

    private func toggleStoryMute() {
        isStoryAudioMuted.toggle()
        applyStoryMuteState()
        HapticManager.shared.selection()
    }

    private func configureMusicPlayback(for story: Story?) {
        tearDownMusicPlayer()
        guard let music = story?.music,
              !music.previewURL.isEmpty,
              let url = URL(string: music.previewURL),
              url.scheme == "https" || url.scheme == "http" else { return }

        let player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        player.isMuted = isStoryAudioMuted
        musicPlayer = player

        if let item = player.currentItem {
            musicLoopObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak player] _ in
                player?.seek(to: .zero)
                player?.play()
            }
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])

        if !isPaused {
            player.play()
        }
    }

    private func syncPlaybackPauseState() {
        if isPaused {
            currentPlayer?.pause()
            musicPlayer?.pause()
        } else {
            if case .video? = currentStory?.media {
                currentPlayer?.play()
            }
            musicPlayer?.play()
        }
    }

    private func syncLikeStateForCurrentStory() {
        guard let storyId = currentStory?.stableStoryId else {
            isStoryLiked = false
            return
        }
        isStoryLiked = StoryActionService.shared.isLiked(storyId: storyId)
    }

    private func resolvedMediaURL(from resource: String) -> URL? {
        if let remoteURL = URL(string: resource), let scheme = remoteURL.scheme, scheme == "https" || scheme == "http" {
            return remoteURL
        }
        return Bundle.main.url(forResource: resource, withExtension: nil)
    }

    private func loadVideoDuration(from item: AVPlayerItem) async -> TimeInterval {
        let asset = item.asset
        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite, seconds > 0 {
                return seconds
            }
        } catch {
            print("⚠️ [AssetStoriesPagerView] Failed to load video duration: \(error.localizedDescription)")
        }
        return videoDuration
    }

    // Instagram-style init (grouped by user)
    init(
        userGroups: [UserStoryGroup],
        initialUserIndex: Int = 0,
        initialStoryIndex: Int = 0,
        onDismiss: @escaping () -> Void
    ) {
        let safeIdx = min(max(0, initialUserIndex), max(userGroups.count - 1, 0))
        self.initialUserIndex = safeIdx
        self.onDismiss = onDismiss
        _liveUserGroups = State(initialValue: userGroups)
        _userIndex = State(initialValue: safeIdx)
        let storiesInGroup = userGroups.indices.contains(safeIdx) ? userGroups[safeIdx].stories.count : 1
        let safeStoryIdx = min(max(0, initialStoryIndex), max(storiesInGroup - 1, 0))
        _storyIndex = State(initialValue: safeStoryIdx)
    }

    private var currentGroup: UserStoryGroup? {
        guard userIndex >= 0 && userIndex < liveUserGroups.count else { return nil }
        return liveUserGroups[userIndex]
    }

    private var currentStory: AssetStory? {
        guard let group = currentGroup,
              storyIndex >= 0 && storyIndex < group.stories.count else { return nil }
        return group.stories[storyIndex]
    }

    private var storiesInCurrentGroup: Int {
        currentGroup?.stories.count ?? 1
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if let story = currentStory {
                    storyContentView(for: story)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .scaleEffect(isPaused ? 1.02 : 1.0)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isPaused)
                        .id("\(userIndex)-\(storyIndex)")
                        .transition(.asymmetric(
                            insertion: .move(edge: transitionDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: transitionDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                        ))
                }

                StoryViewerTouchSurface(
                    topInset: 180,
                    bottomInset: 170,
                    onSingleTap: { point, size in
                        if point.x < size.width * 0.33 {
                            previousStory()
                        } else if point.x > size.width * 0.66 {
                            nextStory()
                        }
                    },
                    onDoubleTap: { Task { await toggleLike() } },
                    onLongPressChanged: { pressing in
                        if pressing { pause() } else { resume() }
                    },
                    onDragChanged: { translation in
                        dragOffset = translation
                        headerVisible = false
                    },
                    onDragEnded: { translation in
                        defer { dragOffset = .zero; headerVisible = true }
                        if translation.height > 120 {
                            HapticManager.shared.impact(style: .light)
                            onDismiss()
                            return
                        }
                        if translation.width < -80 {
                            nextUser()
                        } else if translation.width > 80 {
                            previousUser()
                        }
                    }
                )
                .frame(width: geo.size.width, height: geo.size.height)
                .zIndex(1)

                // 📊 INTERACTIVE STICKERS (live, tappable) — above navigation taps
                interactiveStickerOverlay(size: geo.size)

                // Pause indicator
                if isPaused {
                    Image(systemName: "pause.fill")
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .allowsHitTesting(false)
                        .transition(.scale.combined(with: .opacity))
                }

                // Heart animation
                if showHeartBurst {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 90))
                        .foregroundStyle(.red)
                        .scaleEffect(heartScale)
                        .opacity(heartScale >= 1.0 ? 0.0 : 1.0)
                        .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 4)
                        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: heartScale)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 12) {
                    progressBars
                        .padding(.horizontal, 10)
                    header
                        .padding(.horizontal, 12)
                }
                .padding(.top, 14)
                .opacity(headerVisible ? 1 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: headerVisible)
                .background(alignment: .top) {
                    LinearGradient(
                        colors: [Color.black.opacity(0.85), Color.black.opacity(0.0)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 160)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                bottomActions
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                    .opacity(headerVisible ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: headerVisible)
                    .background(alignment: .bottom) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.0), Color.black.opacity(0.6)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 200)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    }
            }
            .offset(dragOffset)
            .scaleEffect(dragOffset.height > 0 ? max(0.85, 1 - dragOffset.height / 900) : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: dragOffset)
            .onAppear {
                markCurrentStorySeen()
                Task {
                    if let userId = appState.currentUser?.id {
                        await StoryActionService.shared.loadLikeState(userId: userId)
                    }
                    await MainActor.run { syncLikeStateForCurrentStory() }
                }
                configurePlaybackForCurrentStory()
                startTimer()
                Task { await loadFullStoryForCurrent() }
                if let storyId = currentStory?.stableStoryId {
                    Task { await StoryViewTracker.shared.startTracking(storyId: storyId) }
                }
            }
            .onDisappear {
                stopTimer()
                tearDownPlayer()
                StoryViewTracker.shared.stopTracking()
            }
        }
        .statusBarHidden()
        .ignoresSafeArea()
        .alert("Delete this story?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                deleteCurrentStory()
            }
            Button("Cancel", role: .cancel) {
                resume()
            }
        } message: {
            Text("This will permanently remove the story for everyone.")
        }
        .alert("Archive this story?", isPresented: $showArchiveConfirm) {
            Button("Archive") {
                archiveCurrentStory()
            }
            Button("Cancel", role: .cancel) {
                resume()
            }
        } message: {
            Text("It will be removed from your live story but saved in your archive.")
        }
        .alert("Couldn’t update story", isPresented: $showStoryActionError) {
            Button("OK", role: .cancel) {
                resume()
            }
        } message: {
            Text(storyActionErrorMessage ?? "Please try again.")
        }
        .onChange(of: scenePhase) { newValue in
            switch newValue {
            case .active: resume()
            case .inactive, .background: pause()
            @unknown default: pause()
            }
        }
        .onChange(of: userIndex) { _ in
            configurePlaybackForCurrentStory()
            currentFullStory = nil
            syncLikeStateForCurrentStory()
            Task { await loadFullStoryForCurrent() }
            if let storyId = currentStory?.stableStoryId {
                Task { await StoryViewTracker.shared.startTracking(storyId: storyId) }
            }
        }
        .onChange(of: storyIndex) { _ in
            configurePlaybackForCurrentStory()
            currentFullStory = nil
            syncLikeStateForCurrentStory()
            Task { await loadFullStoryForCurrent() }
            if let storyId = currentStory?.stableStoryId {
                Task { await StoryViewTracker.shared.startTracking(storyId: storyId) }
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            if let story = currentStory {
                NativeShareSheet(
                    items: [storyShareText(for: story)],
                    onComplete: { completed in
                        Task {
                            await trackShareCompletion(completed: completed)
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showingReportSheet) {
            if let story = currentStory {
                ReportStoryView(story: storyModel(from: story)) {
                    showingReportSheet = false
                    resume()
                }
            }
        }
        .sheet(isPresented: $showingInsightsSheet, onDismiss: {
            resume()
        }) {
            StoryInsightsSheet(insights: storyInsights)
                .presentationDetents([.height(280)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingArchiveSheet, onDismiss: {
            resume()
        }) {
            StoryArchiveView(
                stories: archivedStories,
                manuallyArchivedStoryIds: manuallyArchivedStoryIds,
                onAddToHighlight: { story in
                    highlightTitle = "Favorites"
                    Task {
                        await StoryHighlightsService.shared.addStoryToHighlight(story: story, title: highlightTitle)
                        HapticManager.shared.notification(type: .success)
                    }
                },
                onDelete: { story in
                    try await deleteArchivedStoryPermanently(story)
                }
            )
        }
        .sheet(isPresented: $showingReplyComposer) {
            VStack(spacing: 16) {
                Capsule()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 42, height: 5)
                    .padding(.top, 10)

                HStack {
                    storyAvatar(for: currentGroup)
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())

                    Text("Reply to \(currentGroup?.username ?? "story")")
                        .font(.headline)

                    Spacer()
                }

                TextField("Send message", text: $replyText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)

                Button {
                    Task {
                        await sendReply()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmittingReply {
                            ProgressView()
                                .tint(.white)
                        }

                        Text("Send")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingReply ? Color.gray.opacity(0.35) : AppTheme.Colors.primary)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingReply)

                Spacer()
            }
            .padding(.horizontal, 18)
            .presentationDetents([.height(240)])
            .presentationDragIndicator(.hidden)
            .onDisappear {
                if showingReplyComposer == false {
                    resume()
                }
            }
        }
        .sheet(item: $presentedProfile) { presentation in
            NavigationStack {
                PublicProfileView(user: presentation.user)
                    .environmentObject(AuthenticationManager.shared)
                    .environmentObject(appState)
            }
        }
        // ❓ Question response composer
        .sheet(isPresented: Binding(
            get: { activeQuestionPrompt != nil },
            set: { if !$0 { activeQuestionPrompt = nil; activeQuestionId = nil; resume() } }
        )) {
            StoryQuestionComposer(
                prompt: activeQuestionPrompt ?? "Ask me anything",
                response: $questionResponse,
                isSubmitting: isSubmittingReply,
                onSend: { Task { await submitQuestionResponse() } }
            )
        }
        // 👁 Seen by sheet (owner only)
        .sheet(isPresented: $showSeenBySheet, onDismiss: { resume() }) {
            StorySeenBySheet(
                viewers: seenByViewers,
                likedUserIds: seenByLikedUserIds,
                isLoading: isLoadingSeenBy,
                onTapViewer: { user in
                    showSeenBySheet = false
                    presentedProfile = StoryProfilePresentation(id: user.id, user: user)
                }
            )
            .presentationDetents([.medium, .large])
        }
        .alert("Add to Highlight", isPresented: $showingHighlightPrompt) {
            TextField("Highlight title", text: $highlightTitle)
            Button("Save") {
                Task {
                    if let story = currentStory {
                        await StoryHighlightsService.shared.addStoryToHighlight(story: storyModel(from: story), title: highlightTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Favorites" : highlightTitle)
                        HapticManager.shared.notification(type: .success)
                        resume()
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                resume()
            }
        } message: {
            Text("Save this story to one of your profile highlights.")
        }
    }

    // MARK: - Content
    @ViewBuilder
    private func storyContentView(for story: AssetStory) -> some View {
        switch story.media {
        case .image(let name):
            if let remoteURL = URL(string: name), remoteURL.scheme == "https" || remoteURL.scheme == "http" {
                AsyncImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().aspectRatio(contentMode: .fill)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    case .failure:
                        ZStack {
                            Color.black
                            VStack(spacing: 12) {
                                Image(systemName: "photo")
                                    .font(.system(size: 48))
                                    .foregroundStyle(.white.opacity(0.5))
                                Text("Could not load image")
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    case .empty:
                        ZStack {
                            LinearGradient(
                                colors: [.gray.opacity(0.3), .gray.opacity(0.15)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                            ProgressView().tint(.white)
                        }
                    @unknown default:
                        EmptyView()
                    }
                }
            } else if let ui = UIImage(named: name) {
                Image(uiImage: ui)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                ZStack {
                    Color.black
                    VStack(spacing: 12) {
                        Image(systemName: "photo")
                            .font(.system(size: 48))
                            .foregroundStyle(.white.opacity(0.5))
                        Text("Image not found")
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        case .video(let resource):
            if let currentPlayer {
                RawPlayerLayerView(player: currentPlayer, videoGravity: .resizeAspectFill)
                    .transition(.opacity)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [.purple.opacity(0.7), .blue.opacity(0.7)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    VStack(spacing: 12) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 72))
                            .foregroundStyle(.white)
                        Text("Video not found")
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
        }
    }

    // MARK: - Progress Bars (per story within current user)
    private var progressBars: some View {
        HStack(spacing: 4) {
            ForEach(0..<storiesInCurrentGroup, id: \.self) { i in
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.25))
                        Capsule()
                            .fill(Color.white)
                            .frame(width: fillWidth(for: i, totalWidth: barGeo.size.width))
                            .animation(reduceMotion ? nil : .linear(duration: 0.05), value: progress)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        jumpToStory(at: i)
                    }
                }
                .frame(height: 2.5)
            }
        }
    }

    private func jumpToStory(at index: Int) {
        guard index >= 0, index < storiesInCurrentGroup else { return }
        if index == storyIndex {
            resetProgress()
            return
        }
        transitionDirection = index > storyIndex ? 1 : -1
        markCurrentStorySeen()
        if reduceMotion {
            storyIndex = index
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { storyIndex = index }
        }
        syncLikeStateForCurrentStory()
        resetProgress()
        HapticManager.shared.selection()
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                storyAvatar(for: currentGroup)
                    .frame(width: 32, height: 32)
                    .clipShape(Circle())
                    .onTapGesture {
                        Task {
                            await openCurrentProfile()
                        }
                    }
                HStack(spacing: 4) {
                    Text(currentGroup?.username ?? "")
                        .foregroundStyle(.white)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text((currentStory?.createdAt ?? Date()).storyHeaderTimeDisplay)
                        .foregroundStyle(.white.opacity(0.7))
                        .font(.system(size: 14, weight: .medium))
                }
                .onTapGesture {
                    Task {
                        await openCurrentProfile()
                    }
                }
            }
            Spacer()
            HStack(spacing: 16) {
                if hasStoryAudio {
                    Button {
                        toggleStoryMute()
                    } label: {
                        Image(systemName: isStoryAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.3), radius: 2)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(isStoryAudioMuted ? "Unmute story" : "Mute story")
                }

                if currentStory?.creatorId == appState.currentUser?.id {
                    Button {
                        pause()
                        Task {
                            await loadCurrentStoryInsights()
                            showingInsightsSheet = true
                        }
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.3), radius: 2)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }

                Button {
                    HapticManager.shared.selection()
                    pause()
                    showStoryOptions = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .confirmationDialog("", isPresented: $showStoryOptions, titleVisibility: .hidden) {
                    let isOwner = currentStory?.creatorId == appState.currentUser?.id
                    if isOwner {
                        Button("Add to Highlight") {
                            highlightTitle = currentGroup?.username ?? "Favorites"
                            showingHighlightPrompt = true
                        }
                        Button("View Archive") {
                            Task {
                                await loadArchivedStories()
                                showingArchiveSheet = true
                            }
                        }
                        Button("Delete Story", role: .destructive) {
                            showDeleteConfirm = true
                        }
                        Button("Archive Story") {
                            pause()
                            showArchiveConfirm = true
                        }
                    }
                    Button("Save to Photos") {
                        saveCurrentStoryToPhotos()
                    }
                    Button("Report", role: .destructive) {
                        showingReportSheet = true
                    }
                    Button("Cancel", role: .cancel) {
                        resume()
                    }
                }

                Button {
                    onDismiss()
                    HapticManager.shared.impact(style: .light)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }

    private var isOwnStory: Bool {
        currentStory?.creatorId == appState.currentUser?.id
    }

    @ViewBuilder
    private var bottomActions: some View {
        if isOwnStory {
            ownerBottomActions
        } else {
            viewerBottomActions
        }
    }

    private var ownerBottomActions: some View {
        HStack {
            Button {
                HapticManager.shared.selection()
                pause()
                Task { await loadSeenBy() }
                showSeenBySheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 16, weight: .semibold))
                    Text(seenByLabel)
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
            }
            Spacer()
            Button {
                HapticManager.shared.selection()
                pause()
                showingShareSheet = true
            } label: {
                Image(systemName: "paperplane")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2)
            }
        }
    }

    private var seenByLabel: String {
        let count = StoryViewTracker.shared.viewerCount
        if count <= 0 { return "Activity" }
        return "Seen by \(count.abbreviated)"
    }

    private var viewerBottomActions: some View {
        HStack(spacing: 16) {
            HStack {
                Text("Send message")
                    .foregroundStyle(.white)
                    .font(.system(size: 14, weight: .regular))
                Spacer()
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(Capsule().stroke(Color.white.opacity(0.4), lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture {
                pause()
                showingReplyComposer = true
            }

            Button {
                Task {
                    await toggleLike()
                }
            } label: {
                Image(systemName: isStoryLiked ? "heart.fill" : "heart")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(isStoryLiked ? .red : .white)
                    .shadow(color: .black.opacity(0.3), radius: 2)
            }

            Button {
                HapticManager.shared.selection()
                pause()
                showingShareSheet = true
            } label: {
                Image(systemName: "paperplane")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2)
            }
        }
    }

    private func storyAvatar(for group: UserStoryGroup?) -> some View {
        Group {
            let imgName = group?.authorImageName ?? ""
            if let remoteURL = URL(string: imgName), remoteURL.scheme == "https" || remoteURL.scheme == "http" {
                AsyncImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let img): img.resizable().scaledToFill()
                    default:
                        Circle().fill(Color.white.opacity(0.25))
                            .overlay(
                                Text(String((group?.username ?? "").prefix(2)).uppercased())
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                            )
                    }
                }
            } else if let img = UIImage(named: imgName) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Circle().fill(Color.white.opacity(0.25))
                    .overlay(
                        Text(String((group?.username ?? "").prefix(2)).uppercased())
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    )
            }
        }
    }

    // MARK: - Timing
    private func durationForCurrent() -> TimeInterval {
        guard let story = currentStory else { return imageDuration }
        switch story.media {
        case .image: return imageDuration
        case .video: return currentVideoDuration ?? videoDuration
        }
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            guard !isPaused else { return }
            let step = 0.05 / max(0.2, durationForCurrent())
            progress += step
            if progress >= 1.0 { nextStory() }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func resetProgress() {
        progress = 0
        startTimer()
    }

    private func pause() {
        if reduceMotion {
            isPaused = true
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isPaused = true }
        }
        syncPlaybackPauseState()
    }

    private func resume() {
        if reduceMotion {
            isPaused = false
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isPaused = false }
        }
        syncPlaybackPauseState()
    }

    // MARK: - Navigation (Instagram logic)

    /// Tap right / timer expires → next story within user, or next user if last story
    private func nextStory() {
        let count = storiesInCurrentGroup
        if storyIndex < count - 1 {
            // Next story within same user
            markCurrentStorySeen()
            transitionDirection = 1
            if reduceMotion {
                storyIndex += 1
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { storyIndex += 1 }
            }
            HapticManager.shared.selection()
            resetProgress()
            markCurrentStorySeen()
        } else {
            // Last story of this user → mark as seen, advance to next user
            markCurrentUserSeen()
            nextUser()
        }
    }

    /// Tap left → previous story within user, or previous user if first story
    private func previousStory() {
        if storyIndex > 0 {
            transitionDirection = -1
            if reduceMotion {
                storyIndex -= 1
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { storyIndex -= 1 }
            }
            HapticManager.shared.selection()
            resetProgress()
            markCurrentStorySeen()
        } else {
            previousUser()
        }
    }

    /// Swipe left / auto-advance → next user
    private func nextUser() {
        markCurrentUserSeen()
        if userIndex < liveUserGroups.count - 1 {
            transitionDirection = 1
            if reduceMotion {
                userIndex += 1
                storyIndex = 0
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    userIndex += 1
                    storyIndex = 0
                }
            }
            HapticManager.shared.impact(style: .light)
            resetProgress()
            markCurrentStorySeen()
        } else {
            // Last user → dismiss (Instagram behavior)
            onDismiss()
        }
    }

    /// Swipe right → previous user (start from their first story)
    private func previousUser() {
        if userIndex > 0 {
            transitionDirection = -1
            if reduceMotion {
                userIndex -= 1
                storyIndex = 0
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    userIndex -= 1
                    storyIndex = 0
                }
            }
            HapticManager.shared.impact(style: .light)
            resetProgress()
            markCurrentStorySeen()
        } else {
            onDismiss()
        }
    }

    /// Mark the current user's stories as seen
    private func markCurrentUserSeen() {
        guard let group = currentGroup else { return }
        let userId = AppState.shared.currentUser?.id ?? "anonymous"
        for story in group.stories {
            StorySeenTracker.shared.markSeen(userId: userId, storyId: story.stableStoryId, creatorId: story.creatorId.isEmpty ? group.username : story.creatorId)
        }
    }

    private func markCurrentStorySeen() {
        guard let story = currentStory else { return }
        let userId = AppState.shared.currentUser?.id ?? "anonymous"
        StorySeenTracker.shared.markSeen(userId: userId, storyId: story.stableStoryId, creatorId: story.creatorId)
    }

    // MARK: - Interactive Stickers

    @ViewBuilder
    private func interactiveStickerOverlay(size: CGSize) -> some View {
        if let story = currentFullStory, story.id == currentStory?.originalStoryId {
            ZStack {
                // Polls (and quizzes encoded as polls with [QUIZ:n] prefix)
                ForEach(story.polls) { poll in
                    StoryInteractivePollView(
                        poll: poll,
                        myVote: StoryInteractionService.shared.pollVotes[poll.id],
                        onVote: { optionId in
                            Task { await voteOnPoll(story: story, poll: poll, optionId: optionId) }
                        }
                    )
                    .position(x: poll.x * size.width, y: poll.y * size.height)
                }

                // Sticker-encoded interactives (question / slider / countdown / mention / location / hashtag)
                ForEach(story.stickers) { sticker in
                    interactiveStickerView(sticker, story: story, size: size)
                }

                // Links (swipe-up style chip)
                ForEach(story.links) { link in
                    Button {
                        Task { await openStoryLink(story: story, link: link) }
                    } label: {
                        InteractiveStickerBadge(kind: .link(url: link.url, title: link.title))
                    }
                    .buttonStyle(.plain)
                    .position(x: link.x * size.width, y: link.y * size.height)
                }
            }
            .allowsHitTesting(
                !story.polls.isEmpty || !story.stickers.isEmpty || !story.links.isEmpty
            )
        }
    }

    @ViewBuilder
    private func interactiveStickerView(_ sticker: StorySticker, story: Story, size: CGSize) -> some View {
        let pos = CGPoint(x: sticker.x * size.width, y: sticker.y * size.height)
        switch sticker.data {
        case .hashtag(let raw) where raw.hasPrefix("Q:"):
            // Question sticker
            let prompt = String(raw.dropFirst(2))
            Button {
                pause()
                activeQuestionId = sticker.id
                activeQuestionPrompt = prompt
            } label: {
                InteractiveStickerBadge(kind: .question(prompt: prompt))
            }
            .buttonStyle(.plain)
            .position(pos)
        case .emoji(let raw) where raw.hasPrefix("SLIDER:"):
            // Emoji slider: "SLIDER:<emoji>:<prompt>"
            let parts = raw.components(separatedBy: ":")
            let emoji = parts.count > 1 ? parts[1] : "😍"
            let prompt = parts.count > 2 ? parts[2...].joined(separator: ":") : ""
            StoryInteractiveSliderView(
                prompt: prompt,
                emoji: emoji,
                onSubmit: { value in
                    Task { await submitSlider(story: story, sliderId: sticker.id, value: value) }
                }
            )
            .position(pos)
        case .countdown(let title, let endTime):
            InteractiveStickerBadge(kind: .countdown(title: title, endTime: endTime))
                .onTapGesture {
                    Task {
                        if let userId = appState.currentUser?.id {
                            await StoryInteractionService.shared.setCountdownReminder(storyId: story.id, countdownId: sticker.id, userId: userId)
                            HapticManager.shared.notification(type: .success)
                        }
                    }
                }
                .position(pos)
        case .hashtag(let raw) where raw.hasPrefix("@"):
            InteractiveStickerBadge(kind: .mention(username: String(raw.dropFirst())))
                .onTapGesture { Task { await openMention(username: String(raw.dropFirst())) } }
                .position(pos)
        case .location(let name, _, _):
            InteractiveStickerBadge(kind: .location(name: name))
                .position(pos)
        case .hashtag(let tag):
            InteractiveStickerBadge(kind: .hashtag(tag: tag))
                .position(pos)
        default:
            EmptyView()
        }
    }

    private func loadFullStoryForCurrent() async {
        guard let storyId = currentStory?.originalStoryId else {
            currentFullStory = nil
            return
        }
        if let cached = loadedStoryCache[storyId] {
            currentFullStory = cached
            await preloadMyInteractions(story: cached)
            await MainActor.run {
                configureMusicPlayback(for: cached)
            }
            return
        }
        #if canImport(FirebaseFirestore)
        do {
            let doc = try await Firestore.firestore().collection("stories").document(storyId).getDocument()
            if let story = DatabaseService.shared.storyFromFirestoreData(doc.data() ?? [:], id: doc.documentID) {
                loadedStoryCache[storyId] = story
                if currentStory?.originalStoryId == storyId {
                    currentFullStory = story
                    await preloadMyInteractions(story: story)
                    await MainActor.run {
                        configureMusicPlayback(for: story)
                    }
                }
            }
        } catch {
            print("⚠️ [AssetStoriesPagerView] Failed to load full story: \(error.localizedDescription)")
        }
        #endif
    }

    private func preloadMyInteractions(story: Story) async {
        guard let userId = appState.currentUser?.id else { return }
        for poll in story.polls {
            await StoryInteractionService.shared.loadMyPollVote(storyId: story.id, pollId: poll.id, userId: userId)
        }
    }

    private func voteOnPoll(story: Story, poll: StoryPoll, optionId: String) async {
        guard let userId = appState.currentUser?.id else { return }
        await StoryInteractionService.shared.votePoll(storyId: story.id, pollId: poll.id, optionId: optionId, userId: userId)
        HapticManager.shared.impact(style: .medium)
    }

    private func submitSlider(story: Story, sliderId: String, value: Double) async {
        guard let userId = appState.currentUser?.id else { return }
        await StoryInteractionService.shared.submitSlider(storyId: story.id, sliderId: sliderId, value: value, userId: userId)
        HapticManager.shared.impact(style: .soft)
    }

    private func openStoryLink(story: Story, link: StoryLink) async {
        guard let url = URL(string: link.url) else { return }
        if let userId = appState.currentUser?.id {
            await StoryInteractionService.shared.trackLinkTap(storyId: story.id, linkURL: link.url, userId: userId)
        }
        await MainActor.run {
            UIApplication.shared.open(url)
        }
    }

    private func openMention(username: String) async {
        pause()
        if let user = await UserLookupService.shared.resolveUser(usernameOrDisplayName: username) {
            await MainActor.run { presentedProfile = StoryProfilePresentation(id: user.id, user: user) }
        } else {
            await MainActor.run { resume() }
        }
    }

    private func submitQuestionResponse() async {
        guard let story = currentFullStory,
              let questionId = activeQuestionId,
              let userId = appState.currentUser?.id else { return }
        let username = appState.currentUser?.username ?? "Someone"
        await StoryInteractionService.shared.answerQuestion(storyId: story.id, questionId: questionId, response: questionResponse, userId: userId, username: username)
        await MainActor.run {
            questionResponse = ""
            activeQuestionId = nil
            activeQuestionPrompt = nil
            HapticManager.shared.notification(type: .success)
            resume()
        }
    }

    private func fillWidth(for barIndex: Int, totalWidth: CGFloat) -> CGFloat {
        if barIndex < storyIndex { return totalWidth }
        if barIndex > storyIndex { return 0 }
        return totalWidth * CGFloat(min(1.0, max(0.0, progress)))
    }

    // MARK: - UX helpers
    private func likeBurst() {
        HapticManager.shared.impact(style: .soft)
        showHeartBurst = true
        heartScale = 0.6
        if reduceMotion {
            heartScale = 1.25
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                showHeartBurst = false
                heartScale = 0.6
            }
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { heartScale = 1.25 }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 600_000_000)
                showHeartBurst = false
                heartScale = 0.6
            }
        }
    }

    private func toggleLike() async {
        guard let story = currentStory,
              let userId = appState.currentUser?.id,
              !isLikingStory else { return }
        isLikingStory = true
        let didLike = await StoryActionService.shared.toggleLike(storyId: story.stableStoryId, creatorId: story.creatorId, userId: userId)
        await MainActor.run {
            isStoryLiked = didLike
            if didLike {
                likeBurst()
            } else {
                showHeartBurst = false
                heartScale = 0.6
                HapticManager.shared.selection()
            }
            isLikingStory = false
        }
    }

    private func sendReply() async {
        guard let story = currentStory,
              let userId = appState.currentUser?.id else { return }
        let pendingReply = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pendingReply.isEmpty else { return }

        isSubmittingReply = true
        do {
            try await StoryActionService.shared.sendReply(storyId: story.stableStoryId, creatorId: story.creatorId, userId: userId, text: pendingReply)
            await MainActor.run {
                HapticManager.shared.notification(type: .success)
                replyText = ""
                showingReplyComposer = false
                isSubmittingReply = false
                resume()
            }
        } catch {
            await MainActor.run {
                print("🚨 [AssetStoriesPagerView] Failed to send reply: \(error.localizedDescription)")
                isSubmittingReply = false
            }
        }
    }

    private func trackShareCompletion(completed: Bool) async {
        guard let story = currentStory,
              let userId = appState.currentUser?.id else {
            await MainActor.run { resume() }
            return
        }
        await StoryActionService.shared.trackShare(storyId: story.stableStoryId, creatorId: story.creatorId, userId: userId, completed: completed)
        await MainActor.run {
            resume()
        }
    }

    private func openCurrentProfile() async {
        guard let story = currentStory else { return }
        pause()
        if let user = try? await UserFirestoreService.shared.fetchUser(id: story.creatorId) {
            await MainActor.run {
                presentedProfile = StoryProfilePresentation(id: user.id, user: user)
            }
        } else {
            await MainActor.run {
                resume()
            }
        }
    }

    private func storyShareText(for story: AssetStory) -> String {
        let username = currentGroup?.username ?? story.username
        return "Check out @\(username)'s story on MyChannel! https://mychannel.app/stories/\(story.stableStoryId)"
    }

    private func storyModel(from story: AssetStory) -> Story {
        Story(
            id: story.stableStoryId,
            creatorId: story.creatorId,
            mediaURL: story.media.primaryURL,
            mediaType: story.media.storyMediaType,
            duration: durationForCurrent(),
            createdAt: Date(),
            expiresAt: Date().addingTimeInterval(86400)
        )
    }

    private func loadCurrentStoryInsights() async {
        guard let story = currentStory else { return }

        #if canImport(FirebaseFirestore)
        do {
            let db = Firestore.firestore()
            let storyDoc = try await db.collection("stories").document(story.stableStoryId).getDocument()
            let data = storyDoc.data() ?? [:]
            let likes = data["likeCount"] as? Int ?? 0
            let replies = data["replyCount"] as? Int ?? data["commentCount"] as? Int ?? 0
            let shares = data["shareCount"] as? Int ?? 0
            let views = data["viewCount"] as? Int ?? StoryViewTracker.shared.viewerCount

            await MainActor.run {
                storyInsights = StoryInsightsSnapshot(views: views, likes: likes, replies: replies, shares: shares)
            }
        } catch {
            await MainActor.run {
                storyInsights = StoryInsightsSnapshot(
                    views: StoryViewTracker.shared.viewerCount,
                    likes: 0,
                    replies: 0,
                    shares: 0
                )
            }
        }
        #else
        await MainActor.run {
            storyInsights = StoryInsightsSnapshot(
                views: StoryViewTracker.shared.viewerCount,
                likes: 0,
                replies: 0,
                shares: 0
            )
        }
        #endif
    }

    private func loadArchivedStories() async {
        guard let creatorId = appState.currentUser?.id else { return }
        do {
            let page = try await DatabaseService.shared.fetchCreatorStoryArchive(creatorId: creatorId)
            await MainActor.run {
                archivedStories = page.stories
                manuallyArchivedStoryIds = page.manuallyArchivedIds
            }
        } catch {
            await MainActor.run {
                archivedStories = []
                manuallyArchivedStoryIds = []
                storyActionErrorMessage = error.localizedDescription
                showStoryActionError = true
            }
        }
    }

    private func deleteArchivedStoryPermanently(_ story: Story) async throws {
        try await DatabaseService.shared.deleteStory(id: story.id)
        await loadArchivedStories()
        notifyStoriesChanged()
    }

    // MARK: - Seen By (owner)

    private func loadSeenBy() async {
        guard let story = currentStory else { return }
        await MainActor.run { isLoadingSeenBy = true; seenByViewers = []; seenByLikedUserIds = [] }
        async let likerIdsTask = StoryActionService.shared.fetchLikerUserIds(storyId: story.stableStoryId)
        let viewerIds = await StoryViewTracker.shared.getViewers(for: story.stableStoryId)
        let likerIds = await likerIdsTask
        let myId = appState.currentUser?.id
        let filtered = viewerIds.filter { $0 != myId }
        let users: [User] = await withTaskGroup(of: User?.self) { group in
            for id in filtered.prefix(200) {
                group.addTask { try? await UserFirestoreService.shared.fetchUser(id: id) }
            }
            var result: [User] = []
            for await u in group { if let u { result.append(u) } }
            return result
        }
        await MainActor.run {
            seenByViewers = users
            seenByLikedUserIds = likerIds
            isLoadingSeenBy = false
        }
    }

    // MARK: - Story Actions

    private func deleteCurrentStory() {
        guard let story = currentStory, let storyId = story.originalStoryId else {
            resume()
            return
        }
        isDeletingStory = true
        stopTimer()
        Task {
            do {
                try await DatabaseService.shared.deleteStory(id: storyId)
                HapticManager.shared.notification(type: .success)
                await MainActor.run {
                    isDeletingStory = false
                    removeStoryFromLiveGroups(stableStoryId: story.stableStoryId)
                    notifyStoriesChanged()
                }
            } catch {
                await MainActor.run {
                    isDeletingStory = false
                    storyActionErrorMessage = error.localizedDescription
                    showStoryActionError = true
                    print("❌ [Stories] Delete failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func archiveCurrentStory() {
        guard let story = currentStory, let storyId = story.originalStoryId else {
            resume()
            return
        }
        guard !isArchivingStory else { return }
        isArchivingStory = true
        stopTimer()
        Task {
            do {
                try await DatabaseService.shared.archiveStory(id: storyId)
                HapticManager.shared.notification(type: .success)
                await MainActor.run {
                    isArchivingStory = false
                    removeStoryFromLiveGroups(stableStoryId: story.stableStoryId)
                    notifyStoriesChanged()
                }
            } catch {
                await MainActor.run {
                    isArchivingStory = false
                    storyActionErrorMessage = error.localizedDescription
                    showStoryActionError = true
                    print("❌ [Stories] Archive failed: \(error.localizedDescription)")
                }
            }
        }
    }

    @MainActor
    private func removeStoryFromLiveGroups(stableStoryId: String) {
        guard userIndex >= 0, userIndex < liveUserGroups.count else {
            onDismiss()
            return
        }

        let removedIndex = storyIndex
        var groups = liveUserGroups
        let group = groups[userIndex]

        if let updatedGroup = group.removingStory(stableStoryId: stableStoryId) {
            groups[userIndex] = updatedGroup
            liveUserGroups = groups
            storyIndex = min(removedIndex, max(0, updatedGroup.stories.count - 1))
        } else {
            groups.remove(at: userIndex)
            liveUserGroups = groups
            guard !groups.isEmpty else {
                onDismiss()
                return
            }
            if userIndex >= groups.count {
                userIndex = groups.count - 1
            }
            storyIndex = min(removedIndex, max(0, groups[userIndex].stories.count - 1))
        }

        StoryViewTracker.shared.stopTracking()
        markCurrentStorySeen()
        syncLikeStateForCurrentStory()
        configurePlaybackForCurrentStory()
        resetProgress()
        Task { await loadFullStoryForCurrent() }
        if let storyId = currentStory?.stableStoryId {
            Task { await StoryViewTracker.shared.startTracking(storyId: storyId) }
        }
    }

    private func notifyStoriesChanged() {
        NotificationCenter.default.post(name: .storiesDidChange, object: nil)
    }

    private func saveCurrentStoryToPhotos() {
        guard let story = currentStory else { resume(); return }
        Task {
            switch story.media {
            case .image(let urlString):
                guard let url = URL(string: urlString),
                      let data = try? Data(contentsOf: url),
                      let image = UIImage(data: data) else {
                    await MainActor.run { resume() }
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                await MainActor.run {
                    HapticManager.shared.notification(type: .success)
                    resume()
                }
            case .video(let urlString):
                guard let url = URL(string: urlString) else {
                    await MainActor.run { resume() }
                    return
                }
                UISaveVideoAtPathToSavedPhotosAlbum(url.path, nil, nil, nil)
                await MainActor.run {
                    HapticManager.shared.notification(type: .success)
                    resume()
                }
            default:
                await MainActor.run { resume() }
            }
        }
    }
}

private extension AssetMedia {
    var primaryURL: String {
        switch self {
        case .image(let value):
            return value
        case .video(let value):
            return value
        }
    }

    var storyMediaType: Story.MediaType {
        switch self {
        case .image:
            return .image
        case .video:
            return .video
        }
    }
}

private struct StoryInsightsSheet: View {
    let insights: StoryInsightsSnapshot

    var body: some View {
        VStack(spacing: 18) {
            Capsule()
                .fill(Color.secondary.opacity(0.35))
                .frame(width: 42, height: 5)
                .padding(.top, 10)

            Text("Story insights")
                .font(.headline)

            HStack(spacing: 12) {
                insightCard(title: "Views", value: insights.views, icon: "eye.fill")
                insightCard(title: "Likes", value: insights.likes, icon: "heart.fill")
            }

            HStack(spacing: 12) {
                insightCard(title: "Replies", value: insights.replies, icon: "bubble.left.fill")
                insightCard(title: "Shares", value: insights.shares, icon: "paperplane.fill")
            }

            Spacer()
        }
        .padding(.horizontal, 18)
    }

    private func insightCard(title: String, value: Int, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppTheme.Colors.primary)

            Text("\(value)")
                .font(.system(size: 22, weight: .bold))

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(AppTheme.Colors.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview("Asset Stories Pager") {
    AssetStoriesPagerView(
        stories: AssetStory.sampleStories,
        initialIndex: 0,
        onDismiss: {}
    )
}