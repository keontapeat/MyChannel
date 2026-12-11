import SwiftUI
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif



// MARK: - HomeView
struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var featuredStore = FeaturedStore.shared
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var chrome = HomeChromeOffset()
    @StateObject private var catalogLoader = HomeCatalogLoader()
    @ObservedObject private var network = NetworkManager.shared
    @State private var showingOfflineDownloads = false


    // Route-driven presentation (fixes white screen when dismissing covers)
    
    // Quick profile menu
    
    // 🔥 Thermonuclear Featured Manager

    @Namespace private var storiesNS

    // 🔥 YOUTUBE PARITY: Home filter chips

    private var activeStoriesHeroId: String? {
        if case let .stories(story) = viewModel.route { return story.id }
        return nil
    }

    var body: some View {
        GeometryReader { geo in
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemBackground)
                    .ignoresSafeArea()

                homeScrollView

                homeHeader
                    .allowsHitTesting(true)
                    .zIndex(1)

                if !network.isConnected {
                    VStack {
                        OfflineWatchBanner {
                            showingOfflineDownloads = true
                        }
                        .padding(.top, 96)
                        Spacer()
                    }
                    .zIndex(2)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showingOfflineDownloads) {
                DownloadsView()
            }
        }
        .onAppear {
            viewModel.reloadFeaturedContent()
            viewModel.loadUserStories(appState: appState)
            viewModel.startStoriesRealtimeSync(appState: appState)
            loadWatchHistoryFromFirestore()
            guard !catalogLoader.hasLoadedPublicFeed else { return }
            catalogLoader.hasLoadedPublicFeed = true
            Task { await viewModel.fetchFeedVideos(refresh: true) }
        }
        .refreshable { await refreshContent() }
        .onChange(of: appState.isAuthenticated) { _ in
            viewModel.loadUserStories(appState: appState)
            viewModel.startStoriesRealtimeSync(appState: appState)
        }
        .onChange(of: featuredStore.featured) { _ in
            // 🔥 React to featured video changes (add/remove)
            viewModel.reloadFeaturedContent()
        }
        .onChange(of: viewModel.selectedHomeChip) { chip in
            guard chip != .all, chip != .watched else { return }
            Task { await viewModel.fetchFeedVideos() }
        }
        .sheet(isPresented: $viewModel.presentStoryCreator) {
            UltimateStoryCreatorView { story in
                print("🏠 [HomeView] Story created callback received: \(story.id)")
                // Notify stories changed so all views refresh
                NotificationCenter.default.post(name: .storiesDidChange, object: nil)
                // Reload stories immediately
                Task {
                    await MainActor.run {
                        viewModel.loadUserStories(appState: appState)
                    }
                    // Small delay to ensure database write completes
                    try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                    await MainActor.run {
                        viewModel.presentStoryCreator = false
                        print("✅ [HomeView] Story creator dismissed, stories reloaded")
                    }
                }
            }
            .environmentObject(appState)
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $viewModel.showingQuickProfile, onDismiss: {
            handlePendingQuickProfileAction()
        }) {
            if let user = appState.currentUser {
                ProfileQuickMenu(
                    user: user,
                    isPresented: $viewModel.showingQuickProfile,
                    onSelectAction: { action in
                        // Queue the action and close the sheet. The action runs in
                        // onDismiss above, once this sheet has fully dismissed — no
                        // sleep hacks, no "present while dismissing" glitches.
                        viewModel.pendingQuickProfileAction = action
                        viewModel.showingQuickProfile = false
                    }
                )
                .environmentObject(appState)
                .environmentObject(AuthenticationManager.shared)
                .uiKitSheet(
                    detents: [.large()],
                    showGrabber: true,
                    cornerRadius: 20,
                    scrollingExpandsToLargeDetent: true
                )
            }
        }
        .sheet(isPresented: $viewModel.showingEditProfile) {
            if let user = appState.currentUser {
                NavigationStack {
                    EditProfileView(user: .constant(user))
                }
                .environmentObject(appState)
                .environmentObject(AuthenticationManager.shared)
            }
        }
        .sheet(isPresented: $viewModel.showingSettings) {
            SafeProfileSettingsView()
                .environmentObject(appState)
                .environmentObject(AuthenticationManager.shared)
        }
        .sheet(isPresented: $viewModel.showingSwitchProfile) {
            ProfileSwitcherView()
                .environmentObject(appState)
                .environmentObject(AuthenticationManager.shared)
        }
        .sheet(isPresented: $viewModel.showingFeaturedManager) {
            ThermonuclearFeaturedManager()
                .environmentObject(appState)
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
        .onDisappear {
            viewModel.stopStoriesRealtimeSync()
        }
        // Auto-scroll removed: hero section only changes on manual swipe
        .onReceive(NotificationCenter.default.publisher(for: .storiesDidChange)) { _ in
            viewModel.loadUserStories(appState: appState)
        }
        // 🔥🔥🔥 YOUTUBE PARITY: When a video finishes uploading, the upload flow posts
        // "RefreshHomeFeed" with the new Video. Insert it at the top instantly (optimistic)
        // and reconcile with Firestore so the creator sees their post immediately — just
        // like YouTube. Falls back to a full refresh if no object is attached.
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("RefreshHomeFeed"))) { note in
            if let video = note.object as? Video {
                viewModel.insertUploadedVideoAtTop(video)
            }
            viewModel.reloadFeaturedContent()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("OpenFullProfile"))) { notification in
            if let user = notification.object as? User {
                viewModel.route = .publicProfile(user)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("OpenSettings"))) { _ in
            viewModel.showingSettings = true
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ShowSwitchProfile"))) { _ in
            viewModel.showingSwitchProfile = true
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("OpenCreatorStudioDashboard"))) { _ in
            // Open full Creator Studio dashboard with current user
            viewModel.route = .custom("creatorStudioDashboard")
        }
        .fullScreenCover(item: $viewModel.route) { route in
            destinationView(for: route)
        }
        .onChange(of: viewModel.route?.id) { newValue in
            let shouldPause = newValue != nil
            NotificationCenter.default.post(
                name: NSNotification.Name(shouldPause ? "LivePreviewsShouldPause" : "LivePreviewsShouldResume"),
                object: nil
            )
        }
        .environment(\.adaptiveCardWidth, iPadLayout.videoCardWidth(in: geo))
        .environmentObject(catalogLoader)
        }
    }
    
    // MARK: - Scroll content (extracted from body to keep the launch-time stack
    // frame small — see the Route Destination note below.)
    @ViewBuilder
    private var homeScrollView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: AppConfig.UI.homeHeaderScrollInset)

                // 🔥 YOUTUBE PARITY: Filter chips bar
                HomeFilterChipsBar(
                    selected: $viewModel.selectedHomeChip,
                    onChipTap: { chip in handleHomeChipTap(chip) }
                )
                .padding(.bottom, 8)

                if !network.isConnected {
                    OfflineHomeDownloadsSection {
                        showingOfflineDownloads = true
                    }
                }

                if viewModel.selectedHomeChip == .all {
                    if viewModel.showingStories && (!viewModel.assetStories.isEmpty || appState.isAuthenticated) {
                        AssetBouncyStoriesRow(
                            stories: viewModel.assetStories,
                            onStoryTap: { story in
                                viewModel.route = .stories(story)
                            },
                            onAddStory: {
                                HapticManager.shared.impact(style: .medium)
                                showStoryCreator()
                            },
                            ns: storiesNS,
                            activeHeroId: activeStoriesHeroId
                        )
                        .zIndex(2)
                        .padding(.bottom, 32)
                    }

                    MinimalHeroSection(
                        featuredContent: viewModel.featuredContent,
                        showLiveHeroPreviewInPreviews: true,
                        onPlayVideo: openVideo,
                        onAddToList: toggleWatchLater
                    )
                    .padding(.bottom, 40)

                    AIRecommendationsSection { video in
                        openVideo(video)
                    }
                    .padding(.bottom, 24)

                    homeContentSections
                } else {
                    homeChipFeed
                }

                Color.clear.frame(height: AppConfig.UI.homeTabBarScrollInset)
            }
        }
        .coordinateSpace(name: "scroll")
        .onScrollOffsetChange { offset in
            chrome.update(offset)
        }
    }

    @ViewBuilder
    private var homeContentSections: some View {
        MinimalContentSections(
            creatorUploads: viewModel.feedVideos,
            onPlayVideo: { video in openVideo(video) },
            onSelectMovie: { movie in viewModel.route = .movie(movie) },
            onSeeAllFreeMovies: { _ in viewModel.route = .allMovies },
            onSeeAllLiveTV: { viewModel.route = .allLiveTV },
            onSeeAllTrending: { viewModel.route = .trending },
            onSeeAllMusic: { viewModel.route = .custom("musicHub") },
            onSeeAllExplore: { viewModel.route = .custom("exploreHub") },
            onSeeAllArtists: { viewModel.route = .custom("topArtists") },
            onSeeAllFilmmakers: { viewModel.route = .custom("topFilmmakers") },
            onSeeAllChannels: { viewModel.route = .custom("topChannels") },
            onOpenArtistDetail: { name, avatar, vids, total in
                viewModel.route = .artistDetail(name: name, avatar: avatar, videos: vids, totalViews: total)
            },
            onOpenArtistMusicProfile: { artist in
                viewModel.route = .artistMusicProfile(artist)
            },
            onOpenFilmmakerDetail: { name, films in
                viewModel.route = .filmmakerDetail(name: name, films: films)
            },
            onOpenChannelDetail: { name, avatar, subs, total, vids in
                viewModel.route = .channelDetail(name: name, avatar: avatar, subscribers: subs, totalViews: total, videos: vids)
            },
            onSelectLiveStream: { stream in
                viewModel.route = .liveStream(stream)
            }
        )
    }

    @ViewBuilder
    private var homeHeader: some View {
        MinimalNavigationHeader(
            chrome: chrome,
            onSearchTap: { viewModel.route = .search },
            onProfileTap: {
                if appState.isAuthenticated {
                    // User is logged in → show quick profile menu
                    viewModel.showingQuickProfile = true
                } else {
                    // User is NOT logged in → show sign-in sheet
                    NotificationCenter.default.post(name: .presentSignInSheet, object: nil)
                }
            }
        )
    }

    // MARK: - Route Destination (extracted from body to keep the launch-time
    // stack frame small — a monolithic switch inside `.fullScreenCover` produced a
    // single arm64 frame > the main-thread stack guard page → EXC_BAD_ACCESS crash
    // on launch, especially on iPad's larger layout pass. See MainTabView for the
    // same split pattern.)
    @ViewBuilder
    private func destinationView(for route: FullScreenRoute) -> some View {
        switch route {
        case .video(let video):
            VideoDetailView(video: video)
                .onDisappear { self.viewModel.route = nil }

        case .movie(let movie):
            MovieDetailView(movie: movie)
                .onDisappear { self.viewModel.route = nil }

        case .search:
            SearchView()
                .onDisappear { self.viewModel.route = nil }

        case .stories(let story):
            storiesDestination(for: story)

        case .allMovies:
            // Posters and trailer previews. Full streams stay gated on enableThirdPartyCatalog.
            if AppConfig.Features.enableMoviePreviews || AppConfig.Features.enableThirdPartyCatalog {
                MoviesView()
                    .environmentObject(appState)
                    .onDisappear { self.viewModel.route = nil }
            } else {
                UnavailableFullScreenView(
                    title: "Movies are coming soon",
                    message: "We're finalising licensing for our movie catalog. Stay tuned.",
                    systemImage: "film",
                    onClose: { self.viewModel.route = nil }
                )
                .onDisappear { self.viewModel.route = nil }
            }

        case .allLiveTV:
            if AppConfig.Features.enableLiveTV {
                LiveTVChannelsView()
                    .environmentObject(appState)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .onDisappear { self.viewModel.route = nil }
            } else {
                // Never present a bare EmptyView here — SwiftUI still puts a full-screen
                // cover on screen and `onAppear` does not fire on EmptyView, leaving the
                // user on an undismissable blank screen (App Review 2.1(a)).
                LiveStreamsView(onClose: { self.viewModel.route = nil })
                    .environmentObject(appState)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .onDisappear { self.viewModel.route = nil }
            }

        case .allLiveStreams:
            LiveStreamsView(onClose: { self.viewModel.route = nil })
                .environmentObject(appState)
                .background(Color(.systemBackground).ignoresSafeArea())
                .onDisappear { self.viewModel.route = nil }

        case .trending:
            TrendingView()
                .background(Color(.systemBackground).ignoresSafeArea())
                .onDisappear { self.viewModel.route = nil }

        case .artistDetail(let name, let avatar, let videos, let total):
            ArtistDetailView(name: name, avatarURL: avatar, videos: videos, totalViews: total)
                .onDisappear { self.viewModel.route = nil }

        case .artistMusicProfile(let catalogArtist):
            NavigationStack {
                ArtistProfileView(artist: catalogArtist)
            }
            .onDisappear { self.viewModel.route = nil }

        case .filmmakerDetail(let name, let films):
            FilmmakerDetailView(name: name, films: films)
                .onDisappear { self.viewModel.route = nil }

        case .channelDetail(let name, let avatar, let subs, let total, let videos):
            ChannelDetailView(name: name, avatarURL: avatar, subscribers: subs, totalViews: total, videos: videos)
                .onDisappear { self.viewModel.route = nil }

        case .publicProfile(let user):
            PublicProfileView(user: user)
                .onDisappear { self.viewModel.route = nil }

        case .liveStream(let stream):
            LiveViewerView(stream: stream)
                .onDisappear { self.viewModel.route = nil }

        case .custom(let id):
            customDestination(for: id)
        }
    }

    @ViewBuilder
    private func storiesDestination(for story: AssetStory) -> some View {
        // Instagram-style: group ALL stories by user, open at tapped user, auto-advance to next
        let groups = UserStoryGroup.group(from: viewModel.allAssetStories)
        let sortedGroups = UserStoryGroup.sorted(groups)
        let tappedStoryId = story.stableStoryId
        let startIdx = sortedGroups.firstIndex(where: { group in
            group.stories.contains { $0.stableStoryId == tappedStoryId }
        }) ?? 0
        let initialStoryIdx = sortedGroups.indices.contains(startIdx)
            ? sortedGroups[startIdx].firstUnseenStoryIndex()
            : 0
        AssetStoriesPagerView(
            userGroups: sortedGroups,
            initialUserIndex: startIdx,
            initialStoryIndex: initialStoryIdx
        ) {
            self.viewModel.route = nil
        }
        .onDisappear { self.viewModel.route = nil }
    }

    @ViewBuilder
    private func customDestination(for id: String) -> some View {
        // Handle Creator Studio navigation
        if id.starts(with: "creatorStudioAnalytics_") || id == "creatorStudioDashboard" {
            NavigationStack {
                ComprehensiveCreatorStudioView()
                    .environmentObject(appState)
            }
            .onDisappear { self.viewModel.route = nil }
        } else if id == "musicHub" {
            MusicHubView()
                .environmentObject(appState)
                .onDisappear { self.viewModel.route = nil }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("DismissMusicHub"))) { _ in
                    self.viewModel.route = nil
                }
        } else if id == "exploreHub" {
            ExploreHubView()
                .onDisappear { self.viewModel.route = nil }
        } else if id == "topArtists" {
            TopArtistsListView(
                onDismiss: { self.viewModel.route = nil },
                sourceVideos: viewModel.feedVideos
            )
                .environmentObject(appState)
                .background(Color(.systemBackground).ignoresSafeArea())
                .onDisappear { self.viewModel.route = nil }
        } else if id == "topFilmmakers" {
            TopFilmmakersListView(onDismiss: { self.viewModel.route = nil })
                .background(Color(.systemBackground).ignoresSafeArea())
                .onDisappear { self.viewModel.route = nil }
        } else if id == "topChannels" {
            TopChannelsListView(
                onDismiss: { self.viewModel.route = nil },
                sourceVideos: viewModel.feedVideos
            )
                .background(Color(.systemBackground).ignoresSafeArea())
                .onDisappear { self.viewModel.route = nil }
        }
    }

    // MARK: - Setup Methods

    private func handlePendingQuickProfileAction() {
        guard let action = viewModel.pendingQuickProfileAction else { return }
        viewModel.pendingQuickProfileAction = nil

        guard let user = appState.currentUser else { return }

        switch action {
        case .creatorStudio:
            viewModel.route = .custom("creatorStudioDashboard")
        case .viewChannel:
            viewModel.route = .publicProfile(user)
        case .analytics:
            viewModel.route = .custom("creatorStudioAnalytics_\(user.id)")
        case .settings:
            viewModel.showingSettings = true
        case .switchProfile:
            viewModel.showingSwitchProfile = true
        case .editProfile:
            viewModel.showingEditProfile = true
        }
    }

    private func refreshContent() async {
        viewModel.isRefreshing = true
        
        // 1. Reload featured content
        viewModel.reloadFeaturedContent()
        
        // 2. Reload stories
        viewModel.loadUserStories(appState: appState)
        
        // 3. Reload watch history + collections from Firestore in parallel
        if let userId = appState.currentUser?.id {
            async let historyFetch = HistoryService.shared.fetch(userId: userId, limit: 100)
            async let wlFetch = UserCollectionsFirestoreService.shared.fetchWatchLater(userId: userId)
            async let subsFetch = UserCollectionsFirestoreService.shared.fetchSubscriptions(userId: userId)
            let (history, wl, subs) = await (historyFetch, wlFetch, subsFetch)
            await MainActor.run {
                appState.watchHistory = history
                appState.watchLaterVideos = wl
                appState.subscriptions = subs
            }
        }
        
        // 4. Notify Continue Watching and other sections to refresh
        NotificationCenter.default.post(name: .videoProgressUpdated, object: nil)
        await viewModel.fetchFeedVideos(refresh: true)
        
        viewModel.isRefreshing = false
    }
    
    // MARK: - Action Methods
    private func showStoryCreator() {
        viewModel.presentStoryCreator = true
    }

    private func loadWatchHistoryFromFirestore() {
        guard let userId = appState.currentUser?.id else { return }
        guard appState.watchHistory.isEmpty else { return }
        Task {
            let history = await HistoryService.shared.fetch(userId: userId, limit: 100)
            await MainActor.run {
                appState.watchHistory = history
                print("📺 [HomeView] Loaded \(history.count) watch history items from Firestore")
            }
        }
    }

    private func toggleWatchLater(_ video: Video) {
        appState.toggleWatchLater(for: video.id)
        HapticManager.shared.impact(style: .light)
    }

    private func openVideo(_ video: Video) {
        if video.id == HomeViewModel.newUserWelcomeVideoId {
            viewModel.markWelcomeFeaturedSeen()
        }
        NotificationCenter.default.post(name: NSNotification.Name("LivePreviewsShouldPause"), object: nil)

        let trimmed = video.videoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            Task {
                let resolved = await viewModel.resolveVideoForPlayback(video)
                await MainActor.run { viewModel.route = .video(resolved) }
            }
            return
        }
        DispatchQueue.main.async {
            viewModel.route = .video(video)
        }
    }

    private func handleHomeChipTap(_ chip: HomeFilterChip) {
        guard chip != .all else { return }
        guard chip != .watched else { return }
        guard viewModel.feedVideos.isEmpty else { return }
        Task { await viewModel.fetchFeedVideos(refresh: true) }
    }

    @ViewBuilder
    private var homeChipFeed: some View {
        let videos = viewModel.videos(for: viewModel.selectedHomeChip, history: appState.watchHistory)
        if videos.isEmpty && viewModel.isLoadingFeed {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        } else if videos.isEmpty {
            VStack(spacing: 8) {
                Text("Nothing in \(viewModel.selectedHomeChip.displayName) yet")
                    .font(.system(size: 16, weight: .semibold))
                Text("Pull to refresh, or switch back to All.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .accessibilityElement(children: .combine)
        } else {
            LazyVStack(spacing: 20) {
                ForEach(videos) { video in
                    MinimalVideoCard(video: video, action: { openVideo(video) }, useLivePreview: false, cardWidth: nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .onAppear {
                            guard video.id == videos.last?.id else { return }
                            guard viewModel.selectedHomeChip != .watched else { return }
                            Task { await viewModel.fetchFeedVideos() }
                        }
                }
            }
            .padding(.top, 8)
        }
    }
}

// ⚡ All section/card components extracted to HomeViewComponents.swift
