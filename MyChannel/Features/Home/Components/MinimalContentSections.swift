import SwiftUI
import Combine

// MARK: - Minimal Content Sections
struct MinimalContentSections: View {
    /// Creator-uploaded public videos (shared with chip feed via `HomeViewModel.feedVideos`).
    let creatorUploads: [Video]
    let onPlayVideo: (Video) -> Void
    let onSelectMovie: (FreeMovie) -> Void
    let onSeeAllFreeMovies: ([FreeMovie]) -> Void
    let onSeeAllLiveTV: () -> Void
    let onSeeAllTrending: () -> Void
    let onSeeAllMusic: () -> Void
    let onSeeAllExplore: () -> Void
    let onSeeAllArtists: () -> Void
    let onSeeAllFilmmakers: () -> Void
    let onSeeAllChannels: () -> Void
    let onOpenArtistDetail: (String, String, [Video], Int) -> Void
    let onOpenArtistMusicProfile: (CatalogArtist) -> Void
    let onOpenFilmmakerDetail: (String, [FreeMovie]) -> Void
    let onOpenChannelDetail: (String, String, Int, Int, [Video]) -> Void
    var onSelectLiveStream: ((FirestoreLiveStream) -> Void)? = nil

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var catalogLoader: HomeCatalogLoader
    @ObservedObject private var rankService = TopRankMLService.shared
    @State private var blockbusterMovies: [FreeMovie] = []
    @ObservedObject private var movieCatalog = MovieCatalogStore.shared
    @State private var loadingBlockbusters: Bool = false
    @State private var friendChannelVideos: [Video] = []
    @State private var liveChannelsAPI: [LiveTVChannel] = []
    @State private var showLocalArtistsOnly: Bool = false
    @State private var selectedLiveTVChannel: LiveTVChannel?
    private var friendVideoId: String { "friend_video_yt_71GJrAY54Ew" }
    private var friendChannelID: String { "UCITAM_FKtyKEq40aHVXFTcQ" }

    private func makeFriendTrendingVideo() -> Video {
        let friendUser = User(
            username: "scatz",
            displayName: "Scatz",
            email: "music@artist.com",
            profileImageURL: "https://i.ytimg.com/vi/71GJrAY54Ew/hqdefault.jpg",
            bannerImageURL: nil,
            bio: "Artist",
            subscriberCount: 21_300,
            videoCount: 0,
            isVerified: true,
            isCreator: true
        )
        return Video(
            id: friendVideoId,
            title: "Scatz - Rebound ( Official Music Video ) Shot By @ImmortalVision",
            description: "Official music video. Shot by @ImmortalVision.",
            thumbnailURL: "https://i.ytimg.com/vi/71GJrAY54Ew/hqdefault.jpg",
            videoURL: "https://www.youtube.com/watch?v=71GJrAY54Ew",
            duration: 94,
            viewCount: 5_000,
            likeCount: 191,
            commentCount: 12,
            createdAt: Calendar.current.date(byAdding: .weekOfYear, value: -4, to: Date()) ?? Date(),
            creator: friendUser,
            category: .music,
            tags: ["music","official","video","scatz","immortalvision"],
            isPublic: true,
            quality: [.quality720p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .youtube,
            externalID: "71GJrAY54Ew",
            isVerified: true
        )
    }

    private func extraTrendingVideos() -> [Video] {
        var videos: [Video] = []
        
        // Baby Ju - Free Ty (Featured as #1 trending)
        let babyJuCreator = User(
            username: "babyju",
            displayName: "Baby Ju",
            email: "noreply@yt.com",
            profileImageURL: "https://i.ytimg.com/vi/JSXmfgZzHqQ/hqdefault.jpg",
            bannerImageURL: nil,
            bio: "Artist",
            subscriberCount: 2040,
            videoCount: 0,
            isVerified: true,
            isCreator: true,
            location: "CALIFORNIA"
        )
        let babyJuVideo = Video(
            id: "yt_JSXmfgZzHqQ",
            title: "Baby Ju - Free Ty (Official Video) #ShotByBigHornet",
            description: "Official Music Video to \"Free Ty\" by Baby Ju off the \"Rock Em Baba\" tape. Shot by @BigHornet. Stream \"Free Ty\" on the \"Rock Em Baba\" EP",
            thumbnailURL: "https://i.ytimg.com/vi/JSXmfgZzHqQ/hqdefault.jpg",
            videoURL: "https://www.youtube.com/watch?v=JSXmfgZzHqQ",
            duration: 184,
            viewCount: 10_000_000,
            likeCount: 572,
            commentCount: 39,
            createdAt: Date(),
            creator: babyJuCreator,
            category: .music,
            tags: ["music", "baby ju", "free ty", "rock em baba", "shotbybighornet"],
            isPublic: true,
            quality: [.quality720p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .youtube,
            externalID: "JSXmfgZzHqQ",
            isVerified: true
        )
        videos.append(babyJuVideo)
        
        // KTrip - Whatever (Featured as #2 trending)
        let kTripCreator = User(
            username: "ktrip",
            displayName: "KTrip",
            email: "noreply@yt.com",
            profileImageURL: "https://i.ytimg.com/vi/xfdydb_3Ra0/hqdefault.jpg",
            bannerImageURL: nil,
            bio: "Artist",
            subscriberCount: 5000,
            videoCount: 0,
            isVerified: true,
            isCreator: true
        )
        let kTripVideo = Video(
            id: "yt_xfdydb_3Ra0",
            title: "KTrip - \"Whatever\" (Block Logic Exclusive - Official Music Video)",
            description: "Official Music Video by KTrip",
            thumbnailURL: "https://i.ytimg.com/vi/xfdydb_3Ra0/hqdefault.jpg",
            videoURL: "https://www.youtube.com/watch?v=xfdydb_3Ra0",
            duration: HomeSeededCatalogMetrics.duration(seed: "ktrip_whatever", range: 90...300),
            viewCount: 8_000_000,
            likeCount: HomeSeededCatalogMetrics.int(seed: "ktrip_likes", range: 100...50_000),
            commentCount: HomeSeededCatalogMetrics.int(seed: "ktrip_comments", range: 10...10_000),
            createdAt: Date(),
            creator: kTripCreator,
            category: .music,
            tags: ["music", "ktrip", "whatever", "block logic"],
            isPublic: true,
            quality: [.quality720p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .youtube,
            externalID: "xfdydb_3Ra0",
            isVerified: true
        )
        videos.append(kTripVideo)
        
        // Other videos
        let friendUser = User(
            username: "scatz",
            displayName: "Scatz",
            email: "music@artist.com",
            profileImageURL: "https://i.ytimg.com/vi/71GJrAY54Ew/hqdefault.jpg",
            bannerImageURL: nil,
            bio: "Artist",
            subscriberCount: 21_300,
            videoCount: 0,
            isVerified: true,
            isCreator: true
        )
        let entries: [(id: String, title: String)] = [
            ("71GJrAY54Ew", "Scatz - Rebound (Official Music Video)")
        ]
        let otherVideos = entries.map { e in
            Video(
                id: "yt_\(e.id)",
                title: e.title,
                description: "Official video",
                thumbnailURL: "https://i.ytimg.com/vi/\(e.id)/hqdefault.jpg",
                videoURL: "https://www.youtube.com/watch?v=\(e.id)",
                duration: HomeSeededCatalogMetrics.duration(seed: "yt_\(e.id)_dur", range: 90...300),
                viewCount: HomeSeededCatalogMetrics.int(seed: "yt_\(e.id)_views", range: 3_000...2_000_000),
                likeCount: HomeSeededCatalogMetrics.int(seed: "yt_\(e.id)_likes", range: 100...50_000),
                commentCount: HomeSeededCatalogMetrics.int(seed: "yt_\(e.id)_comments", range: 10...10_000),
                createdAt: Date(),
                creator: friendUser,
                category: .music,
                tags: ["music","official","video","friend"],
                isPublic: true,
                quality: [.quality720p],
                aspectRatio: .landscape,
                isLiveStream: false,
                contentSource: .youtube,
                externalID: e.id,
                isVerified: true
            )
        }
        videos.append(contentsOf: otherVideos)
        
        return videos
    }

    // Curated Flint artists showcase to seed All/Trending so the app looks full and professional
    private func flintShowcaseVideos() -> [Video] {
        struct Entry { let artist: String; let slug: String; let title: String; let ytID: String }
        let items: [Entry] = [
            .init(artist: "YN Jay",     slug: "yn_jay",       title: "YN Jay – Official Video",           ytID: "1482962180".isEmpty ? "" : ""),
            .init(artist: "RMC Mike",   slug: "rmc_mike",     title: "RMC Mike – Official Video",         ytID: ""),
            .init(artist: "Louie Ray",  slug: "louie_ray",    title: "Louie Ray – Official Video",        ytID: ""),
            .init(artist: "Babyface E", slug: "babyface_e",   title: "Babyface E – Official Video",       ytID: ""),
            .init(artist: "YSR Gramz",  slug: "ysr_gramz",    title: "YSR Gramz – Official Video",        ytID: ""),
            .init(artist: "Scatz",      slug: "scatz_flint",  title: "Scatz – Official Music Video",      ytID: "71GJrAY54Ew"),
            .init(artist: "Baby Ghost", slug: "baby_ghost",   title: "Baby Ghost – Official Video",       ytID: "")
        ]
        // Known YouTube IDs for artists we have confirmed videos for.
        // For artists without a confirmed YT ID the creator's Apple Music artwork is the fallback.
        let knownThumbnails: [String: String] = [
            "scatz_flint": "https://i.ytimg.com/vi/71GJrAY54Ew/hqdefault.jpg",
        ]
        return items.compactMap { e -> Video? in
            guard !e.ytID.isEmpty || knownThumbnails[e.slug] != nil else { return nil }
            let creator = User(
                username: e.artist.replacingOccurrences(of: " ", with: "_").lowercased(),
                displayName: e.artist,
                email: "artist@music.com",
                profileImageURL: "",   // No pravatar — posterCandidates blocks it anyway
                isVerified: true,
                isCreator: true
            )
            // Use a real YouTube thumbnail where we have one; otherwise leave empty
            // so posterCandidates falls through to the styled placeholder.
            let thumbnail = knownThumbnails[e.slug] ?? ""
            return Video(
                title: e.title,
                description: "\(e.artist) • Official Video",
                thumbnailURL: thumbnail,
                videoURL: e.ytID.isEmpty ? "" : "https://www.youtube.com/watch?v=\(e.ytID)",
                duration: HomeSeededCatalogMetrics.duration(seed: "flint_\(e.slug)", range: 120...240),
                viewCount: HomeSeededCatalogMetrics.int(seed: "flint_views_\(e.slug)", range: 100_000...5_000_000),
                likeCount: HomeSeededCatalogMetrics.int(seed: "flint_likes_\(e.slug)", range: 2_000...120_000),
                commentCount: HomeSeededCatalogMetrics.int(seed: "flint_comments_\(e.slug)", range: 200...20_000),
                createdAt: Date(),
                creator: creator,
                category: .music,
                tags: ["flint","music","rap"],
                isPublic: true,
                quality: [.quality720p],
                aspectRatio: .landscape,
                isLiveStream: false,
                contentSource: .userUploaded,
                externalID: nil,
                isVerified: true
            )
        }
    }

    private func detroitFlintArtistsTrending() -> [Video] {
        func yt(_ id: String, _ title: String, _ artist: String, views: Int) -> Video {
            Video(
                id: "yt_\(id)",
                title: title,
                description: "\(artist) • Official Video",
                thumbnailURL: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg",
                videoURL: "https://www.youtube.com/watch?v=\(id)",
                duration: HomeSeededCatalogMetrics.duration(seed: "detroit_\(id)", range: 120...240),
                viewCount: views,
                likeCount: Int(Double(views) * 0.06),
                commentCount: Int(Double(views) * 0.01),
                creator: User(username: artist.replacingOccurrences(of: " ", with: "_").lowercased(),
                              displayName: artist,
                              email: "artist@music.com",
                              profileImageURL: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg",
                              isVerified: true,
                              isCreator: true),
                category: .music,
                tags: ["detroit","flint","music","rap"],
                isPublic: true,
                quality: [.quality720p],
                aspectRatio: .landscape,
                isLiveStream: false,
                contentSource: .youtube,
                externalID: id,
                isVerified: true
            )
        }
        return [
            yt("qGQhX_iQZu4", "Tee Grizzley - First Day Out", "Tee Grizzley", views: 265_000_000),
            yt("3Btk3asR_vc", "Sada Baby - Whole Lotta Choppas", "Sada Baby", views: 96_000_000),
            yt("7bUr0vbJIUK", "Icewear Vezzo - Up The Scoe ft. Lil Durk", "Icewear Vezzo", views: 47_000_000),
            yt("N8WcJ5d0-YI", "Babyface Ray - What The Business Is", "Babyface Ray", views: 20_000_000),
            yt("kQ3JrQxv7CM", "Peezy - 2 Million Up", "Peezy", views: 56_000_000)
        ]
    }

    private func gamingCOD() -> [Video] {
        func yt(_ id: String, _ title: String, views: Int) -> Video {
            Video(
                id: "yt_\(id)",
                title: title,
                description: "Call of Duty gameplay",
                thumbnailURL: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg",
                videoURL: "https://www.youtube.com/watch?v=\(id)",
                duration: HomeSeededCatalogMetrics.duration(seed: "cod_\(id)", range: 600...1800),
                viewCount: views,
                likeCount: Int(Double(views) * 0.05),
                commentCount: Int(Double(views) * 0.007),
                creator: User(username: "cod_channel", displayName: "COD Highlights", email: "cod@yt.com", profileImageURL: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", isVerified: true, isCreator: true),
                category: .gaming,
                tags: ["gaming","cod","modern warfare","warzone"],
                isPublic: true,
                quality: [.quality720p],
                aspectRatio: .landscape,
                isLiveStream: false,
                contentSource: .youtube,
                externalID: id,
                isVerified: true
            )
        }
        return [
            yt("x9v2Q8l2dY4", "Warzone 2: 20 Kill Solo Win!", views: 2_400_000),
            yt("b8r0Jk1aZsQ", "MW3 Ranked Play – Tactical Nuke!", views: 1_200_000),
            yt("p7C1LkQ0vPY", "Best Kastov‑74u Class Setup (MWII)", views: 980_000),
            yt("w6B2Kp4eX1M", "Rebirth Island High Kill Gameplay", views: 1_650_000),
            yt("q1Zk3Lm0TyU", "Top 10 Tips to Win More Gunfights", views: 1_050_000),
            yt("m2N9rV3xQeE", "Warzone Movement Guide", views: 880_000)
        ]
    }

    @ViewBuilder private var topSections: some View {
        LiveNowSection { stream in
            onSelectLiveStream?(stream)
        }
        .onAppear {
            LiveStreamManager.shared.startListening()
        }

        ForYouSection(onPlayVideo: onPlayVideo, onSeeAllExplore: onSeeAllExplore)

        if appState.isAuthenticated {
            ContinueWatchingSection(onVideoTap: { video in
                onPlayVideo(video)
            })
        }

        TrendingNowSection(
            videos: trendingVideos(),
            onSeeAll: { onSeeAllTrending() },
            onPlay: { v in onPlayVideo(v) }
        )

        // Music section — friend artist carousel uses local assets + Apple Music links only.
        // Not gated on enableThirdPartyCatalog (that flag blocks YouTube streams / TMDB movies).
        MinimalMusicSection(
            onOpenArtistMusicProfile: onOpenArtistMusicProfile,
            appState: _appState,
            onSeeAll: { onSeeAllMusic() }
        )
    }

    @ViewBuilder private var bottomSections: some View {
        MinimalCategoriesSection(
            onPlayVideo: onPlayVideo,
            // 🔒 5.2.3: YouTube-sourced feeds hidden until licensing docs are in ASC.
            codVideos: AppConfig.Features.enableThirdPartyCatalog ? gamingCOD() : [],
            musicVideos: AppConfig.Features.enableThirdPartyCatalog ? detroitFlintArtistsTrending() : [],
            allVideos: categoriesAllVideos()
        )

        if AppConfig.Features.enableLiveTV {
            AILiveTVSection(
                onSelectChannel: { channel in selectedLiveTVChannel = channel },
                onSeeAll: { onSeeAllLiveTV() }
            )

            QuickTuneSection(liveChannelsAPI: liveChannelsAPI)
        }

        // Posters and trailer previews. Full movie files stay off until licensed.
        if AppConfig.Features.enableMoviePreviews || AppConfig.Features.enableThirdPartyCatalog {
            MinimalSection(title: "Movies", seeAllAction: { onSeeAllFreeMovies(homeBlockbusterMovies) }) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(Array(homeBlockbusterMovies.prefix(18))) { movie in
                            MinimalMovieCard(movie: movie, action: { onSelectMovie(movie) })
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }

        if AppConfig.Features.enablePublicDomainMovies && !movieCatalog.publicDomainFilms.isEmpty {
            MinimalSection(title: "Full Films", seeAllAction: { onSeeAllFreeMovies(movieCatalog.publicDomainFilms) }) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(Array(movieCatalog.publicDomainFilms.prefix(18))) { movie in
                            MinimalMovieCard(movie: movie, action: { onSelectMovie(movie) })
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }

        if !homeArtistRankings.isEmpty {
            TopArtistsSection(
                rankings: homeArtistRankings,
                sourceVideos: homeArtistSourceVideos,
                onSelect: { name, avatar, vids, total in onOpenArtistDetail(name, avatar, vids, total) },
                onSeeAll: onSeeAllArtists
            )
        }

        if !homeFilmmakerRankings.isEmpty {
            TopIndieFilmmakersSection(
                rankings: homeFilmmakerRankings,
                onSeeAll: onSeeAllFilmmakers,
                onSelect: { name, films in onOpenFilmmakerDetail(name, films) }
            )
        }

        if !homeChannelRankings.isEmpty {
            TopMyChannelsSection(
                rankings: homeChannelRankings,
                sourceVideos: homeChannelSourceVideos,
                onSelect: { name, avatar, subs, total, vids in onOpenChannelDetail(name, avatar, subs, total, vids) },
                onSeeAll: onSeeAllChannels
            )
        }
    }

    /// Playable uploads only. Skips YouTube links and placeholder `example.com` URLs.
    private func playableFirstPartyVideos() -> [Video] {
        let owned = creatorUploads.filter { video in
            guard video.contentSource != .youtube else { return false }
            let url = video.videoURL.lowercased()
            guard !url.isEmpty,
                  !url.contains("example.com"),
                  !url.contains("youtube.com"),
                  !url.contains("youtu.be") else { return false }
            return true
        }
        return SeedCatalogService.shared.backfillIfEmpty(owned, limit: 24)
    }

    private var homeArtistSourceVideos: [Video] {
        if AppConfig.Features.enableThirdPartyCatalog {
            return detroitFlintArtistsTrending() + [makeFriendTrendingVideo()] + creatorUploads
        }
        return playableFirstPartyVideos()
    }

    private var homeChannelSourceVideos: [Video] {
        if AppConfig.Features.enableThirdPartyCatalog {
            return detroitFlintArtistsTrending() + gamingCOD() + creatorUploads
        }
        return playableFirstPartyVideos()
    }

    private var homeArtistRankings: [TopRankedUser] {
        // Same as filmmakers: live ranks when they exist, otherwise the saved list.
        rankService.topArtists.isEmpty ? TopRankMLService.fallbackTopArtists : rankService.topArtists
    }

    private var homeFilmmakerRankings: [TopRankedUser] {
        // Always surface filmmakers — use live Firestore data when available,
        // otherwise show the curated fallback (local assets, no third-party catalog needed).
        rankService.topFilmmakers.isEmpty ? TopRankMLService.fallbackTopFilmmakers : rankService.topFilmmakers
    }

    private var homeChannelRankings: [TopRankedUser] {
        rankService.topChannels.isEmpty ? TopRankMLService.fallbackTopChannels : rankService.topChannels
    }

    private func trendingVideos() -> [Video] {
        // 🔒 5.2.3: When third-party catalog is disabled, only surface playable UGC
        // (or the open-movie fallback when Firestore has nothing yet).
        guard AppConfig.Features.enableThirdPartyCatalog else {
            return playableFirstPartyVideos()
        }
        let base = friendChannelVideos.isEmpty ? [] : friendChannelVideos
        let pinnedIDs = ["JSXmfgZzHqQ", "xfdydb_3Ra0", "71GJrAY54Ew"]
        let pinnedVideos: [Video] = pinnedIDs.compactMap { id in
            extraTrendingVideos().first(where: { $0.externalID == id }) ??
            detroitFlintArtistsTrending().first(where: { $0.externalID == id })
        }
        // Only real, playable content in Trending — no placeholder/filler videos.
        let merged = pinnedVideos + [makeFriendTrendingVideo()] + extraTrendingVideos() + base
        var seen = Set<String>()
        return merged.filter { v in
            if seen.contains(v.id) { return false }
            seen.insert(v.id)
            return true
        }
    }

    private func categoriesAllVideos() -> [Video] {
        // 🔒 5.2.3: When third-party catalog is disabled, only surface UGC / showcase videos.
        guard AppConfig.Features.enableThirdPartyCatalog else {
            return playableFirstPartyVideos()
        }
        var vids = flintShowcaseVideos() + detroitFlintArtistsTrending() + gamingCOD() + creatorUploads + SeedCatalogService.shared.seedVideos
        vids.insert(makeFriendTrendingVideo(), at: 0)
        return vids
    }

    private var pinnedFeaturedMovies: [FreeMovie] {
        MovieCatalogRanking.pinnedMovies(from: FreeMovie.sampleMovies)
    }

    private static func sortedApprovalSafeBlockbusters() -> [FreeMovie] {
        MovieCatalogRanking.orderedApprovalSafeBlockbusters()
    }

    private var homeBlockbusterMovies: [FreeMovie] {
        let merged: [FreeMovie]
        if AppConfig.Features.enableThirdPartyCatalog {
            merged = pinnedFeaturedMovies + blockbusterMovies + Self.sortedApprovalSafeBlockbusters()
                + FreeMovie.sampleMovies.sorted { lhs, rhs in
                    if lhs.year != rhs.year { return lhs.year > rhs.year }
                    return lhs.imdbRating > rhs.imdbRating
                }
        } else {
            // App Review: trailer + poster discovery only — no Archive.org full streams on Home.
            merged = Self.sortedApprovalSafeBlockbusters()
        }
        var seen = Set<String>()
        return merged.filter { movie in
            let key = "\(movie.id)|\(movie.title.lowercased())"
            guard movie.isAvailable, !movie.streamURL.isEmpty, !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    var body: some View {
        VStack(spacing: 40) {
            topSections
            bottomSections
        }
        // Native PiP doesn't affect layout, so no need to disable animations
        .task {
            await loadPublicDomainFilms()
        }
        .task {
            guard !catalogLoader.hasPerformedInitialLoad else { return }
            catalogLoader.hasPerformedInitialLoad = true

            // ⚡ PERFORMANCE FIX: Load all in parallel instead of sequentially
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await loadBlockbusters() }
                group.addTask { await loadFriendChannelVideos() }
                group.addTask { await loadLiveChannelsAPI() }
            }
            // Start real-time ML-powered rankings
            rankService.startRealTimeRanking()

            // 🧠 Self-classify the signed-in creator into the right Top shelf
            // (artist / filmmaker / channel) from their own bio + uploads.
            await CreatorCategoryClassifier.shared.classifyCurrentUserIfNeeded()
        }
        .fullScreenCover(item: $selectedLiveTVChannel) { channel in
            if AppConfig.Features.enableLiveTV {
                LiveTVPlayerView(channel: channel)
                    .environmentObject(appState)
                    .background(Color.black)
            } else {
                UnavailableFullScreenView(
                    title: "Live TV is unavailable",
                    message: "This channel is not available in the current version of MyChannel.",
                    onClose: { selectedLiveTVChannel = nil }
                )
            }
        }
    }

    private func loadPublicDomainFilms() async {
        guard AppConfig.Features.enablePublicDomainMovies else { return }
        if movieCatalog.publicDomainFilms.count >= 12 { return }
        let cached = ArchivePublicDomainService.cachedFilms()
        if !cached.isEmpty {
            await MainActor.run { movieCatalog.replacePublicDomain(cached) }
        }
        let fresh = await ArchivePublicDomainService.fetchFeatureFilms(limit: 24)
        guard !fresh.isEmpty else { return }
        await MainActor.run {
            movieCatalog.replacePublicDomain(fresh)
            ArchivePublicDomainService.store(fresh)
        }
    }

    // Loader for TMDB popular trailers powering the Home Free Movies row
    private func loadBlockbusters() async {
        // 🔒 5.2.3: TMDB catalog disabled until licensing docs are in ASC.
        guard AppConfig.Features.enableThirdPartyCatalog else { return }
        guard blockbusterMovies.isEmpty else { return }
        loadingBlockbusters = true
        defer { loadingBlockbusters = false }
        do {
            guard !AppSecrets.tmdbAPIKey.isEmpty else {
                print("[TMDB] API key missing. Showing sample movies.")
                return
            }

            async let trailersPage1 = TMDBService.shared.fetchPopularWithTrailersUS(page: 1, limit: 30)
            async let trailersPage2 = TMDBService.shared.fetchPopularWithTrailersUS(page: 2, limit: 30)
            async let freePage1 = TMDBService.shared.fetchFreeWithAdsMoviesUS(page: 1, limit: 30)
            async let freePage2 = TMDBService.shared.fetchFreeWithAdsMoviesUS(page: 2, limit: 30)
            let items = try await trailersPage1 + trailersPage2 + freePage1 + freePage2
            var chosen: [FreeMovie] = items.filter { $0.trailerURL != nil }

            if chosen.isEmpty {
                print("[TMDB] No trailer-attached items returned. Falling back to popular items without trailer filter.")
                chosen = items
            }

            if chosen.isEmpty {
                print("[TMDB] Popular items still empty. Falling back to free-with-ads providers list.")
                let freeList = try await TMDBService.shared.fetchFreeWithAdsMoviesUS(page: 1, limit: 20)
                chosen = freeList
            }

            let ranked = MovieCatalogRanking.sortedForDiscovery(chosen)

            await MainActor.run {
                self.blockbusterMovies = ranked
            }
        } catch {
            print("[TMDB] Error loading blockbusters: \(error)")
        }
    }

    private func loadFriendChannelVideos() async {
        // 🔒 5.2.3: YouTube Data API disabled until licensing docs are in ASC.
        guard AppConfig.Features.enableThirdPartyCatalog else { return }
        guard friendChannelVideos.isEmpty else { return }
        do {
            let items = try await YouTubeAPIService.shared.fetchChannelVideos(channelID: friendChannelID, maxResults: 24)
            await MainActor.run {
                self.friendChannelVideos = items
            }
        } catch {
            print("[YouTube] Error loading friend channel: \(error)")
        }
    }

    private func loadLiveChannelsAPI() async {
        guard AppConfig.Features.enableLiveTV else { return }
        guard liveChannelsAPI.isEmpty else { return }
        
        // 🔥 FIRE: Preload the first channels for instant thumbnail playback
        await LiveTVService.shared.preloadFireChannels(count: 6)
        
        let fetched = await IPTVOrgService.shared.fetchTopChannels(limit: 24, countries: ["US","GB","CA"], languages: ["eng"], categories: nil)
        await MainActor.run {
            self.liveChannelsAPI = fetched
        }
    }
}
