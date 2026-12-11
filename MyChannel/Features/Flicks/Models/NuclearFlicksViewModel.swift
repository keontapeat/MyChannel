import SwiftUI
import AVKit
import AVFoundation
import FirebaseFirestore

@MainActor
class NuclearFlicksViewModel: ObservableObject {
    
    @Injected private var agentService: AgentAPIService
    @Injected private var firestoreService: VideoFirestoreService
    @Injected private var seedCatalog: SeedCatalogService
    
    // 🔥 STRONGER: App-wide warmup on launch
    static func warmupOnLaunch() {
        Task { @MainActor in
            print("🔥 [NuclearFlicks] App-wide warmup started")
            let viewModel = NuclearFlicksViewModel()
            await viewModel.loadInitialFlicks()
            // Pre-warm player pool
            _ = PlayerPoolManager.shared.getPoolStats()
            print("✅ [NuclearFlicks] App-wide warmup complete")
        }
    }
    @Published var flicks: [NuclearFlick] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var error: String?
    
    @Published var likedFlickIds: Set<String> = []
    @Published var followedCreatorIds: Set<String> = []
    @Published var savedFlickIds: Set<String> = []
    
    @Published var commentsFlick: NuclearFlick?
    @Published var shareFlick: NuclearFlick?
    @Published var selectedCreatorProfile: User?
    
    @Published var albumArtRotation: Double = 0
    
    private var lastDocument: DocumentSnapshot?
    private var preloadedIndices: Set<Int> = []
    private var rotationTimer: Timer?
    private var recommendationsEnabled = false
    private var servedRecommendationIDs: Set<String> = []
    private var engagementSessionIDs: [String: String] = [:]
    private var hydratedFlickLikeIDs: Set<String> = []
    private var hydratedLikesUserId: String?
    private var engagementListener: ListenerRegistration?
    @Published var commentsFocusComposer = false
    private var validatedURLs: Set<String> = []
    private var invalidURLs: Set<String> = []
    private let blacklistKey = "NuclearFlicks_DeadURLBlacklist"
    private var persistentBlacklist: Set<String> {
        get { UserDefaults.standard.stringArray(forKey: blacklistKey).map { Set($0) } ?? [] }
        set { UserDefaults.standard.set(Array(newValue), forKey: blacklistKey) }
    }
    
    init() {
        startAlbumArtRotation()
        // Load persistent blacklist on init
        invalidURLs = persistentBlacklist
        // Seed per-user state from the app's persisted collections so likes,
        // follows, and saves survive relaunch and sync across devices instead of
        // resetting to empty every time Flicks opens. Remote marker state is
        // hydrated only for loaded pages, never by scanning lifetime likes.
        likedFlickIds = AppState.shared.likedVideos
        followedCreatorIds = AppState.shared.subscriptions
        savedFlickIds = AppState.shared.watchLaterVideos
    }
    
    deinit {
        rotationTimer?.invalidate()
        engagementListener?.remove()
    }
    
    // MARK: - Data Loading
    
    func loadInitialFlicks() async {
        isLoading = true
        error = nil
        recommendationsEnabled = false
        servedRecommendationIDs.removeAll()
        defer { isLoading = false }
        
        if await loadRecommendedFeedIfAvailable(limit: 20) {
            print("✅ [NuclearFlicks] Loaded Vertex AI recommendations")
            preloadVideos(around: 0, count: 1)  // visible+1 — docs/launch-perf-flicks.md
            return
        }
        
        #if canImport(FirebaseFirestore)
        do {
            let db = Firestore.firestore()
            
            // Try flicks collection first
            let query = db.collection("flicks")
                .order(by: "createdAt", descending: true)
                .limit(to: 20)
            
            let snapshot = try await query.getDocuments()
            
            var mainVideoBackfill = await loadPublicVideoFlicks(limit: 60)

            // 🔄 MIGRATION FALLBACK: pull any flicks still living in the legacy
            // "shorts" collection so pre-rename content isn't stranded.
            if snapshot.documents.isEmpty {
                let legacy = await loadLegacyShortsFlicks(limit: 20)
                if !legacy.isEmpty {
                    mainVideoBackfill = mergePlayableFlicks(primary: legacy, fallback: mainVideoBackfill, minimumCount: legacy.count + mainVideoBackfill.count)
                }
            }
            
            if !snapshot.documents.isEmpty {
                lastDocument = snapshot.documents.last
                var parsed = snapshot.documents.compactMap { doc in
                    parseFlickFromDocument(doc)
                }
                parsed = await validateFlicks(parsed)
                let backfill = await validateFlicks(mainVideoBackfill)
                parsed = mergePlayableFlicks(primary: parsed, fallback: backfill, minimumCount: parsed.count)
                flicks = parsed
                print("✅ [NuclearFlicks] Loaded \(flicks.count) playable Flicks")
                preloadVideos(around: 0, count: 1)  // visible+1 — docs/launch-perf-flicks.md
            } else if !mainVideoBackfill.isEmpty {
                flicks = await validateFlicks(mainVideoBackfill)
                print("✅ [NuclearFlicks] Loaded \(flicks.count) playable videos from public videos")
                preloadVideos(around: 0, count: 1)  // visible+1 — docs/launch-perf-flicks.md
            } else {
                // Silently fallback to demo data (no error - this is expected when starting)
                flicks = []
                print("📺 [NuclearFlicks] No playable Flicks yet.")
                preloadVideos(around: 0, count: 1)  // visible+1 — docs/launch-perf-flicks.md
            }
        } catch {
            // Only show error for actual failures (network issues, permissions, etc.)
            print("🚨 [NuclearFlicks] Error loading from Firestore: \(error.localizedDescription)")
            
            // Don't show error to user - just fallback gracefully to demo content
            flicks = []
            print("📺 [NuclearFlicks] Load failed. Not showing sample clips.")
        }
        #else
        flicks = []
        print("📺 [NuclearFlicks] Firebase not available.")
        #endif

        await hydrateFlickLikeState(for: flicks.map(\.id))
        if let first = flicks.first {
            observeEngagement(for: first)
        }
    }

    /// Loads shorts from creators the user follows (Firestore `in` query, max 30 creators).
    func loadFollowingFlicksIfNeeded() async {
        #if canImport(FirebaseFirestore)
        let creatorIds = Array(AppState.shared.subscriptions.prefix(30))
        guard !creatorIds.isEmpty else {
            followingFeedFlicks = []
            return
        }
        do {
            let db = Firestore.firestore()
            var collected: [NuclearFlick] = []
            for start in stride(from: 0, to: creatorIds.count, by: 10) {
                let chunk = Array(creatorIds[start..<min(start + 10, creatorIds.count)])
                let flickSnap = try await db.collection("flicks")
                    .whereField("creatorId", in: chunk)
                    .order(by: "createdAt", descending: true)
                    .limit(to: 15)
                    .getDocuments()
                collected.append(contentsOf: flickSnap.documents.compactMap { parseFlickFromDocument($0) })
            }
            let creatorSet = Set(creatorIds)
            let fromVideos = await loadPublicVideoFlicks(limit: 80)
                .filter { creatorSet.contains($0.creator.id) }
            let merged = await validateFlicks(
                mergePlayableFlicks(primary: collected, fallback: fromVideos, minimumCount: 0)
            )
            followingFeedFlicks = merged
            await hydrateFlickLikeState(for: merged.map(\.id))
        } catch {
            print("⚠️ [NuclearFlicks] Following feed load failed: \(error.localizedDescription)")
            followingFeedFlicks = flicks.filter { followedCreatorIds.contains($0.creator.id) }
        }
        #else
        followingFeedFlicks = []
        #endif
    }

    @Published private(set) var followingFeedFlicks: [NuclearFlick] = []
    
    private func loadRecommendedFeedIfAvailable(limit: Int) async -> Bool {
        guard let userId = AppState.shared.currentUser?.id else { return false }
        do {
            let sessionHistory = Array(AppState.shared.watchHistory.prefix(25).map { $0.contentId })
            let ids = try await agentService.getRecommendations(
                userId: userId,
                sessionHistory: sessionHistory,
                limit: limit
            )
            let freshIds = ids.filter { !servedRecommendationIDs.contains($0) }
            let flickResults = await validateFlicks(await fetchFlicks(for: freshIds))
            guard !flickResults.isEmpty else { return false }
            flicks = flickResults
            servedRecommendationIDs.formUnion(flickResults.map { $0.id })
            recommendationsEnabled = true
            lastDocument = nil
            await hydrateFlickLikeState(for: flickResults.map(\.id))
            return true
        } catch {
            print("⚠️ [NuclearFlicks] Recommendation load failed: \(error)")
            return false
        }
    }

    func loadMoreFlicks() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        
        if recommendationsEnabled {
            let appended = await appendAdditionalRecommendations(limit: 10)
            if appended { return }
        }
        
        #if canImport(FirebaseFirestore)
        guard let lastDoc = lastDocument else { return }
        
        do {
            let db = Firestore.firestore()
            let query = db.collection("flicks")
                .order(by: "createdAt", descending: true)
                .start(afterDocument: lastDoc)
                .limit(to: 10)
            
            let snapshot = try await query.getDocuments()
            
            if !snapshot.documents.isEmpty {
                let newCursor = snapshot.documents.last
                if newCursor?.documentID == lastDocument?.documentID {
                    print("⚠️ [NuclearFlicks] Pagination cursor unchanged — skipping duplicate page")
                    return
                }
                lastDocument = newCursor
                var newFlicks = snapshot.documents.compactMap { doc in
                    parseFlickFromDocument(doc)
                }
                newFlicks = await validateFlicks(newFlicks)
                flicks = mergePlayableFlicks(primary: flicks, fallback: newFlicks, minimumCount: flicks.count + newFlicks.count)
            } else {
                let publicVideos = await loadPublicVideoFlicks(limit: 20)
                flicks = mergePlayableFlicks(primary: flicks, fallback: publicVideos, minimumCount: flicks.count + min(publicVideos.count, 10))
            }
        } catch {
            print("🚨 [NuclearFlicks] Error loading more: \(error)")
        }
        await hydrateFlickLikeState(for: flicks.map(\.id))
        #endif
    }
    
    // MARK: - Actions

    private func hydrateFlickLikeState(for flickIds: [String]) async {
        #if canImport(FirebaseFirestore)
        guard let userId = AppState.shared.currentUser?.id else { return }

        if hydratedLikesUserId != userId {
            hydratedLikesUserId = userId
            hydratedFlickLikeIDs.removeAll()
            likedFlickIds = AppState.shared.likedVideos
        }

        let normalizedIds: Set<String> = Set(flickIds.compactMap { flickId in
            let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
            guard !baseId.isEmpty, baseId.count <= 1_500, !baseId.contains("/") else { return nil }
            return baseId
        })
        let pendingIds: [String] = normalizedIds
            .subtracting(hydratedFlickLikeIDs)
            .sorted()
        guard !pendingIds.isEmpty else { return }

        let markers = Firestore.firestore()
            .collection("users").document(userId)
            .collection("flickLikes")

        for startIndex in stride(from: 0, to: pendingIds.count, by: 10) {
            let endIndex = min(startIndex + 10, pendingIds.count)
            let chunk = Array(pendingIds[startIndex..<endIndex])
            do {
                let snapshot = try await markers
                    .whereField(FieldPath.documentID(), in: chunk)
                    .getDocuments()
                let likedIds = Set(snapshot.documents.map(\.documentID))
                let unlikedIds = Set(chunk).subtracting(likedIds)

                likedFlickIds.formUnion(likedIds)
                likedFlickIds.subtract(unlikedIds)
                AppState.shared.likedVideos.formUnion(likedIds)
                AppState.shared.likedVideos.subtract(unlikedIds)
                hydratedFlickLikeIDs.formUnion(chunk)
            } catch {
                print("⚠️ [NuclearFlicks] Failed to hydrate Flick likes: \(error.localizedDescription)")
            }
        }
        #endif
    }
    
    func toggleLike(flick: NuclearFlick) {
        guard AppState.shared.requireAuthentication(
            hint: "Sign in to like Flicks and sync them across devices."
        ), let userId = AppState.shared.currentUser?.id else { return }

        let baseId = flick.id.components(separatedBy: "_loop_").first ?? flick.id
        let wasLiked = likedFlickIds.contains(baseId)
        let nextLiked = !wasLiked
        if nextLiked {
            likedFlickIds.insert(baseId)
            AppState.shared.likedVideos.insert(baseId)
        } else {
            likedFlickIds.remove(baseId)
            AppState.shared.likedVideos.remove(baseId)
        }
        applyEngagementDelta(
            flickId: baseId,
            likeDelta: nextLiked ? 1 : -1
        )

        Task { [weak self] in
            guard let self else { return }
            let markerOK = await self.persistFlickLikeState(
                flickId: baseId,
                userId: userId,
                isLiked: nextLiked
            )
            if flick.engagementStore == .videos {
                _ = await self.recordEngagementEvent(
                    flickId: baseId,
                    store: .videos,
                    type: nextLiked ? "like" : "unlike"
                )
            }
            guard !markerOK, self.likedFlickIds.contains(baseId) == nextLiked else { return }
            if wasLiked {
                self.likedFlickIds.insert(baseId)
                AppState.shared.likedVideos.insert(baseId)
                self.applyEngagementDelta(flickId: baseId, likeDelta: 1)
            } else {
                self.likedFlickIds.remove(baseId)
                AppState.shared.likedVideos.remove(baseId)
                self.applyEngagementDelta(flickId: baseId, likeDelta: -1)
            }
        }
    }

    private func persistFlickLikeState(
        flickId: String,
        userId: String,
        isLiked: Bool
    ) async -> Bool {
        #if canImport(FirebaseFirestore)
        let marker = Firestore.firestore()
            .collection("users").document(userId)
            .collection("flickLikes").document(flickId)
        do {
            if isLiked {
                try await marker.setData([
                    "flickId": flickId,
                    "createdAt": FieldValue.serverTimestamp()
                ])
            } else {
                try await marker.delete()
            }
            return true
        } catch {
            print("🚨 [NuclearFlicks] Failed to update Flick like: \(error.localizedDescription)")
            return false
        }
        #else
        return true
        #endif
    }
    
    func isLiked(flickId: String) -> Bool {
        let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
        return likedFlickIds.contains(baseId)
    }
    
    func toggleFollow(creator: FlickCreator) {
        // Route through AppState so the follow persists to
        // users/{uid}/subscriptions and drives the rest of the app's feeds.
        AppState.shared.toggleSubscription(for: creator.id)
        followedCreatorIds = AppState.shared.subscriptions
    }
    
    func isFollowing(creatorId: String) -> Bool {
        followedCreatorIds.contains(creatorId)
    }

    func toggleSave(flick: NuclearFlick) {
        let baseId = flick.id.components(separatedBy: "_loop_").first ?? flick.id
        // Watch Later is already a deterministic users/{uid}/watchLater/{flickId}
        // marker. It is canonical save state and does not belong in engagement events.
        AppState.shared.toggleWatchLater(for: baseId)
        savedFlickIds = AppState.shared.watchLaterVideos
    }

    func isSaved(flickId: String) -> Bool {
        let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
        return savedFlickIds.contains(baseId)
    }
    
    func openComments(flick: NuclearFlick, focusComposer: Bool = false) {
        commentsFocusComposer = focusComposer
        commentsFlick = flick
    }
    
    func openShare(flick: NuclearFlick) {
        shareFlick = flick
    }

    func recordShareCompleted(for flick: NuclearFlick) {
        applyEngagementDelta(flickId: flick.id, shareDelta: 1)
        Task { [weak self] in
            _ = await self?.recordEngagementEvent(
                flickId: flick.id,
                store: flick.engagementStore,
                type: "share"
            )
        }
    }

    func bumpCommentCount(for flickId: String) {
        let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
        applyEngagementDelta(flickId: baseId, commentDelta: 1)
    }

    func observeEngagement(for flick: NuclearFlick) {
        #if canImport(FirebaseFirestore)
        engagementListener?.remove()
        let baseId = flick.id.components(separatedBy: "_loop_").first ?? flick.id
        let docRef = Firestore.firestore()
            .collection(flick.engagementStore.collectionName)
            .document(baseId)
        engagementListener = docRef.addSnapshotListener { [weak self] snapshot, error in
            guard let self, let data = snapshot?.data() else { return }
            if let error {
                print("⚠️ [NuclearFlicks] Engagement listener: \(error.localizedDescription)")
                return
            }
            self.mergeEngagementFromFirestore(
                flickId: baseId,
                viewCount: data["viewCount"] as? Int,
                likeCount: data["likeCount"] as? Int,
                commentCount: data["commentCount"] as? Int,
                shareCount: data["shareCount"] as? Int
            )
        }
        #endif
    }

    func preloadVideos(in visibleFlicks: [NuclearFlick], around index: Int, count: Int = 1) {
        guard let range = FeedMath.preloadRange(
            around: index,
            before: 0,
            after: max(0, count),
            total: visibleFlicks.count
        ) else { return }

        for i in range {
            if !preloadedIndices.contains(i) {
                preloadedIndices.insert(i)
                let flick = visibleFlicks[i]
                Task { [weak self] in
                    await self?.preloadVideo(flick: flick)
                }
            }
        }
    }

    private func applyEngagementDelta(
        flickId: String,
        viewDelta: Int = 0,
        likeDelta: Int = 0,
        commentDelta: Int = 0,
        shareDelta: Int = 0
    ) {
        let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
        func patch(_ list: inout [NuclearFlick]) {
            guard let idx = list.firstIndex(where: { $0.id == baseId || $0.id.hasPrefix("\(baseId)_loop_") }) else { return }
            let flick = list[idx]
            list[idx] = flick.withEngagementCounts(
                viewCount: max(0, flick.viewCount + viewDelta),
                likeCount: max(0, flick.likeCount + likeDelta),
                commentCount: max(0, flick.commentCount + commentDelta),
                shareCount: max(0, flick.shareCount + shareDelta)
            )
        }
        patch(&flicks)
        patch(&followingFeedFlicks)
    }

    private func mergeEngagementFromFirestore(
        flickId: String,
        viewCount: Int?,
        likeCount: Int?,
        commentCount: Int?,
        shareCount: Int?
    ) {
        func patch(_ list: inout [NuclearFlick]) {
            guard let idx = list.firstIndex(where: { $0.id == flickId || $0.id.hasPrefix("\(flickId)_loop_") }) else { return }
            let flick = list[idx]
            list[idx] = flick.withEngagementCounts(
                viewCount: viewCount,
                likeCount: likeCount,
                commentCount: commentCount,
                shareCount: shareCount
            )
        }
        patch(&flicks)
        patch(&followingFeedFlicks)
    }
    
    func removeUnavailableFlick(id: String) {
        let baseId = id.components(separatedBy: "_loop_").first ?? id
        flicks.removeAll { flick in
            flick.id == id || flick.id == baseId || flick.id.hasPrefix("\(baseId)_loop_")
        }
    }
    
    func navigateToCreator(_ creator: FlickCreator) {
        // Convert FlickCreator to User and navigate to profile
        let user = User(
            id: creator.id,
            username: creator.username,
            displayName: creator.displayName,
            email: "",
            profileImageURL: creator.profileImageURL,
            isVerified: creator.isVerified
        )
        selectedCreatorProfile = user
    }
    
    // MARK: - Preloading
    
    /// Preload video assets for the focused item and up to `count` items ahead.
    /// Default `count: 1` = visible+1 (current + next only). See docs/launch-perf-flicks.md.
    func preloadVideos(around index: Int, count: Int = 1) {
        guard let range = FeedMath.preloadRange(
            around: index,
            before: 0,
            after: max(0, count),
            total: flicks.count
        ) else { return }
        
        for i in range {
            if !preloadedIndices.contains(i) {
                preloadedIndices.insert(i)
                let flick = flicks[i]
                Task { [flick] in
                    await preloadVideo(flick: flick)
                }
            }
        }
    }
    
    private func preloadVideo(flick: NuclearFlick) async {
        guard isPlayableFlick(flick) else { return }
        
        if flick.contentSource != Video.ContentSource.youtube {
            VideoPlayerManager.prewarm(urlString: flick.videoURL)
            PlayerPoolManager.shared.preloadAsset(for: flick.videoURL)
            
            // 🔥 Phase 3: Intelligent Actor-based Video Prefetching
            Task {
                await AVPlayerItemPrefetcher.shared.prefetch(urls: [flick.videoURL])
            }
            
            if let thumbURL = URL(string: flick.thumbnailURL) {
                ImagePrefetcher.shared.prefetch(url: thumbURL)
            }
            let alive = await isURLAlive(flick.videoURL)
            if !alive {
                removeUnavailableFlick(id: flick.id)
            }
        }
    }
    
    // MARK: - Analytics
    
    func trackView(flick: NuclearFlick) async {
        // 🔒 Engagement is recorded as a userId-stamped event; the
        // onFlickEngagementEvent Cloud Function aggregates it into the
        // server-authoritative viewCount. Clients no longer increment counters
        // directly, which closes the spoofing/inflation hole.
        await recordEngagementEvent(flickId: flick.id, store: flick.engagementStore, type: "view")

        // Track with RealtimeViewTracker
        if let userId = AppState.shared.currentUser?.id {
            await RealtimeViewTracker.shared.startViewSession(videoId: flick.id, userId: userId)
        }
    }
    
    func trackWatchTime(flickId: String, duration: TimeInterval) async {
        guard duration > 0 else { return }
        // Watch time flows through the same event pipeline (no more writes to a
        // shared, world-writable analytics/watch_time doc).
        let store = flicks.first(where: { $0.id == flickId })?.engagementStore
            ?? followingFeedFlicks.first(where: { $0.id == flickId })?.engagementStore
            ?? .flicks
        await recordEngagementEvent(flickId: flickId, store: store, type: "watch_time", extra: [
            "watchTime": Int(duration.rounded())
        ])
    }

    /// 🔒 Records a userId-stamped engagement event. Cloud Functions aggregate into
    /// server-authoritative counters on `flicks` or `videos` depending on `store`.
    @discardableResult
    func recordEngagementEvent(
        flickId: String,
        store: FlickEngagementStore,
        type: String,
        extra: [String: Any] = [:]
    ) async -> Bool {
        #if canImport(FirebaseFirestore)
        guard let userId = AppState.shared.currentUser?.id else { return true }
        let baseId = flickId.components(separatedBy: "_loop_").first ?? flickId
        let sessionId = engagementSessionIDs[baseId] ?? UUID().uuidString
        engagementSessionIDs[baseId] = sessionId
        var payload: [String: Any] = [
            "userId": userId,
            "type": type,
            "sessionId": sessionId,
            "createdAt": FieldValue.serverTimestamp()
        ]
        payload.merge(extra) { _, new in new }
        do {
            _ = try await Firestore.firestore()
                .collection(store.collectionName).document(baseId)
                .collection("events").addDocument(data: payload)
            return true
        } catch {
            print("🚨 [NuclearFlicks] Failed to record \(type) event: \(error.localizedDescription)")
            return false
        }
        #else
        return true
        #endif
    }
    
    // MARK: - Album Art Rotation
    
    func startAlbumArtRotation() {
        guard rotationTimer == nil else { return }
        // 30fps is visually smooth for a small spinning disc and halves wakeups.
        rotationTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.albumArtRotation += 2
                if self.albumArtRotation >= 360 {
                    self.albumArtRotation -= 360
                }
            }
        }
    }

    func stopAlbumArtRotation() {
        rotationTimer?.invalidate()
        rotationTimer = nil
    }
    
    // MARK: - Helpers
    
    private func parseFlickFromDocument(_ doc: DocumentSnapshot) -> NuclearFlick? {
        let data = doc.data() ?? [:]
        
        guard let title = data["title"] as? String,
              let videoURL = data["videoUrl"] as? String ?? data["videoURL"] as? String ?? data["downloadURL"] as? String ?? data["downloadUrl"] as? String else {
            return nil
        }
        
        let creatorId = data["creatorId"] as? String ?? "unknown"
        let creator = FlickCreator(
            id: creatorId,
            username: LiveProfileIdentity.shared.username(for: creatorId, fallback: data["creatorUsername"] as? String ?? "creator"),
            displayName: LiveProfileIdentity.shared.displayName(for: creatorId, fallback: data["creatorDisplayName"] as? String ?? "Creator"),
            profileImageURL: LiveProfileIdentity.shared.imageURL(for: creatorId, fallback: data["creatorProfileImage"] as? String) ?? "",
            isVerified: data["creatorIsVerified"] as? Bool ?? false
        )
        
        var musicTrack: FlickMusicTrack?
        if let musicData = data["musicTrack"] as? [String: Any],
           let musicTitle = musicData["title"] as? String,
           let musicArtist = musicData["artist"] as? String,
           let albumArt = musicData["albumArt"] as? String {
            musicTrack = FlickMusicTrack(title: musicTitle, artist: musicArtist, albumArt: albumArt)
        }
        
        let flick = NuclearFlick(
            id: doc.documentID,
            videoURL: videoURL,
            thumbnailURL: data["thumbnailUrl"] as? String ?? data["thumbnailURL"] as? String ?? "",
            title: title,
            description: data["description"] as? String ?? "",
            duration: data["duration"] as? TimeInterval ?? 30,
            viewCount: data["viewCount"] as? Int ?? 0,
            likeCount: data["likeCount"] as? Int ?? 0,
            commentCount: data["commentCount"] as? Int ?? 0,
            shareCount: data["shareCount"] as? Int ?? 0,
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
            creator: creator,
            tags: data["tags"] as? [String] ?? [],
            musicTrack: musicTrack,
            contentSource: (data["contentSource"] as? String).flatMap { Video.ContentSource(rawValue: $0) } ?? Video.ContentSource.userUploaded,
            externalID: data["externalID"] as? String,
            engagementStore: .flicks
        )
        
        guard isPlayableFlick(flick) else { return nil }
        return flick
    }
    
    private func makeDemoFlicks() -> [NuclearFlick] {
        let freeVideos = seedCatalog.freeCatalogVideos
        let seedVideos = seedCatalog.seedVideos
        let combined = (freeVideos + seedVideos)
            .filter { isPlayableVideo($0) && isKnownReliableURLString($0.videoURL) }
            .shuffled()
        if !combined.isEmpty {
            return combined.prefix(60).map { video in
                videoToFlick(video)
            }
        }
        let demoCreator = FlickCreator(
            id: "demo1",
            username: "demo_creator",
            displayName: "Demo Creator",
            profileImageURL: "https://i.pravatar.cc/200?u=demo_creator",
            isVerified: true
        )
        return (1...10).map { i in
            NuclearFlick(
                id: "demo_\(i)",
                videoURL: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4",
                thumbnailURL: "https://picsum.photos/seed/flick\(i)/1080/1920",
                title: "Amazing Flick #\(i) 🔥",
                description: "This is an amazing short video! Check it out!",
                duration: 30,
                viewCount: 0,
                likeCount: 0,
                commentCount: 0,
                shareCount: 0,
                createdAt: Date(),
                creator: demoCreator,
                tags: ["trending", "viral", "fyp"],
                musicTrack: FlickMusicTrack(
                    title: "Original Audio",
                    artist: "Demo Creator",
                    albumArt: "https://picsum.photos/seed/music\(i)/300/300"
                ),
                contentSource: Video.ContentSource.userUploaded,
                externalID: nil as String?,
                engagementStore: .flicks
            )
        }
    }

    private func parseVideoDocumentAsFlick(_ doc: DocumentSnapshot) -> NuclearFlick? {
        let data = doc.data() ?? [:]
        guard let title = data["title"] as? String,
              let videoURL = data["videoUrl"] as? String ?? data["videoURL"] as? String else { return nil }
        let creatorId = data["creatorId"] as? String ?? data["userId"] as? String ?? "unknown"
        let creator = FlickCreator(
            id: creatorId,
            username: LiveProfileIdentity.shared.username(for: creatorId, fallback: data["username"] as? String ?? "creator"),
            displayName: LiveProfileIdentity.shared.displayName(for: creatorId, fallback: data["displayName"] as? String ?? "Creator"),
            profileImageURL: LiveProfileIdentity.shared.imageURL(for: creatorId, fallback: data["profileImageURL"] as? String) ?? "",
            isVerified: data["isVerified"] as? Bool ?? false
        )
        let flick = NuclearFlick(
            id: doc.documentID,
            videoURL: videoURL,
            thumbnailURL: data["thumbnailURL"] as? String ?? data["thumbnailUrl"] as? String ?? "",
            title: title,
            description: data["description"] as? String ?? "",
            duration: data["duration"] as? TimeInterval ?? 30,
            viewCount: data["viewCount"] as? Int ?? 0,
            likeCount: data["likeCount"] as? Int ?? 0,
            commentCount: data["commentCount"] as? Int ?? 0,
            shareCount: data["shareCount"] as? Int ?? 0,
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date(),
            creator: creator,
            tags: data["tags"] as? [String] ?? [],
            musicTrack: nil,
            contentSource: (data["contentSource"] as? String).flatMap { Video.ContentSource(rawValue: $0) } ?? .userUploaded,
            externalID: data["externalID"] as? String,
            engagementStore: .videos
        )
        guard isPlayableFlick(flick) else { return nil }
        return flick
    }

    private func fetchFlicks(for videoIds: [String]) async -> [NuclearFlick] {
        guard !videoIds.isEmpty else { return [] }
        do {
            let videos = try await firestoreService.fetchMultipleVideos(videoIds: videoIds)
            guard !videos.isEmpty else { return [] }
            // Filter out videos with empty/invalid URLs (e.g. deleted videos)
            let validVideos = videos.filter { isPlayableVideo($0) }
            let flickMap = Dictionary(validVideos.map { ($0.id, videoToFlick($0)) }, uniquingKeysWith: { _, last in last })
            return videoIds.compactMap { flickMap[$0] }
        } catch {
            print("⚠️ [NuclearFlicks] Failed to hydrate recommended IDs: \(error)")
            return []
        }
    }
    
    private func appendAdditionalRecommendations(limit: Int) async -> Bool {
        guard let userId = AppState.shared.currentUser?.id else { return false }
        do {
            let sessionHistory = Array(AppState.shared.watchHistory.prefix(30).map { $0.contentId })
            let ids = try await AgentAPIService.shared.getRecommendations(
                userId: userId,
                sessionHistory: sessionHistory,
                limit: limit
            )
            let newIds = ids.filter { !servedRecommendationIDs.contains($0) }
            let flickResults = await fetchFlicks(for: newIds)
            guard !flickResults.isEmpty else { return false }
            flicks.append(contentsOf: flickResults)
            servedRecommendationIDs.formUnion(flickResults.map { $0.id })
            await hydrateFlickLikeState(for: flickResults.map(\.id))
            return true
        } catch {
            print("⚠️ [NuclearFlicks] Failed to append recommendations: \(error)")
            return false
        }
    }
    
    private func loadPublicVideoFlicks(limit: Int) async -> [NuclearFlick] {
        let videos = await VideoFirestoreService.shared.fetchAllPublicVideos(limit: limit)
        return videos
            .filter { isPlayableVideo($0) }
            .map { videoToFlick($0) }
    }

    /// 🔄 MIGRATION FALLBACK: reads the legacy "shorts" collection (pre-rename)
    /// so existing content keeps showing until it's migrated into "flicks".
    /// Safe to remove once a server-side migration copies shorts/* → flicks/*.
    private func loadLegacyShortsFlicks(limit: Int) async -> [NuclearFlick] {
        #if canImport(FirebaseFirestore)
        do {
            let db = Firestore.firestore()
            let snapshot = try await db.collection("shorts")
                .order(by: "createdAt", descending: true)
                .limit(to: limit)
                .getDocuments()
            let parsed = snapshot.documents.compactMap { parseFlickFromDocument($0) }
            guard !parsed.isEmpty else { return [] }
            let validated = await validateFlicks(parsed)
            if !validated.isEmpty {
                print("🔄 [NuclearFlicks] Loaded \(validated.count) flicks from legacy 'shorts' collection")
            }
            return validated
        } catch {
            print("⚠️ [NuclearFlicks] Legacy shorts fallback failed: \(error.localizedDescription)")
            return []
        }
        #else
        return []
        #endif
    }
    
    private func mergePlayableFlicks(primary: [NuclearFlick], fallback: [NuclearFlick], minimumCount: Int) -> [NuclearFlick] {
        var seen = Set<String>()
        var merged: [NuclearFlick] = []
        
        for flick in primary + fallback {
            guard isPlayableFlick(flick), !seen.contains(flick.id) else { continue }
            seen.insert(flick.id)
            merged.append(flick)
        }
        
        return merged
    }
    
    // MARK: - URL Reachability Validation

    /// Checks if a video URL actually resolves (live file, not 404/deleted).
    /// Skips known-reliable hosts and uses a session-level cache so each URL is checked at most once.
    private func isURLAlive(_ urlString: String) async -> Bool {
        if isKnownReliableURLString(urlString) { return true }
        if validatedURLs.contains(urlString) { return true }
        if invalidURLs.contains(urlString) { return false }
        guard let url = URL(string: urlString) else {
            invalidURLs.insert(urlString)
            persistentBlacklist = invalidURLs
            return false
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 2.0  // 🔥 FASTER FAIL: 2s instead of 3s
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let alive = (response as? HTTPURLResponse).map { $0.statusCode < 400 } ?? true
            if alive { validatedURLs.insert(urlString) } else { 
                invalidURLs.insert(urlString)
                persistentBlacklist = invalidURLs
            }
            return alive
        } catch {
            invalidURLs.insert(urlString)
            persistentBlacklist = invalidURLs
            return false
        }
    }

    /// Validates a batch of flicks concurrently via HEAD requests.
    /// Filters out any with dead/unreachable URLs before they reach the feed.
    /// Known-reliable URLs and YouTube flicks are passed through without a network round-trip.
    private func validateFlicks(_ flicks: [NuclearFlick]) async -> [NuclearFlick] {
        guard !flicks.isEmpty else { return [] }
        let currentValidated = validatedURLs
        let currentInvalid = invalidURLs
        let results: [(index: Int, alive: Bool)] = await withTaskGroup(of: (index: Int, alive: Bool).self) { group in
            for (i, flick) in flicks.enumerated() {
                let urlString = flick.videoURL
                let thumbURL = flick.thumbnailURL
                let isYT = flick.contentSource == .youtube
                let isReliable = isKnownReliableURLString(urlString)
                let inValid = currentValidated.contains(urlString)
                let inInvalid = currentInvalid.contains(urlString)
                group.addTask {
                    if isYT || isReliable || inValid { return (index: i, alive: true) }
                    if inInvalid { return (index: i, alive: false) }
                    guard let url = URL(string: urlString) else { return (index: i, alive: false) }
                    var request = URLRequest(url: url)
                    request.httpMethod = "HEAD"
                    request.timeoutInterval = 2.0  // 🔥 FASTER FAIL
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    do {
                        let (_, response) = try await URLSession.shared.data(for: request)
                        let videoAlive = (response as? HTTPURLResponse).map { $0.statusCode < 400 } ?? true
                        // 🔥 ALSO VALIDATE THUMBNAIL
                        var thumbAlive = true
                        if let thumb = URL(string: thumbURL), !thumbURL.isEmpty {
                            var thumbReq = URLRequest(url: thumb)
                            thumbReq.httpMethod = "HEAD"
                            thumbReq.timeoutInterval = 2.0
                            thumbReq.cachePolicy = .reloadIgnoringLocalCacheData
                            let (_, thumbResp) = try await URLSession.shared.data(for: thumbReq)
                            thumbAlive = (thumbResp as? HTTPURLResponse).map { $0.statusCode < 400 } ?? true
                        }
                        return (index: i, alive: videoAlive && thumbAlive)
                    } catch {
                        return (index: i, alive: false)
                    }
                }
            }
            var collected: [(index: Int, alive: Bool)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        var valid: [NuclearFlick] = []
        for result in results.sorted(by: { $0.index < $1.index }) {
            if result.alive {
                validatedURLs.insert(flicks[result.index].videoURL)
                valid.append(flicks[result.index])
            } else {
                invalidURLs.insert(flicks[result.index].videoURL)
                persistentBlacklist = invalidURLs
                print("🚫 [NuclearFlicks] Filtered dead URL: \(flicks[result.index].videoURL.prefix(80))")
            }
        }
        return valid
    }

    private func isPlayableVideo(_ video: Video) -> Bool {
        if video.contentSource == .youtube || video.videoURL.lowercased().contains("youtube.com") || video.videoURL.lowercased().contains("youtu.be") {
            return AppConfig.Features.enableThirdPartyCatalog
                && !(video.externalID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if video.videoURL.lowercased().contains("example.com") { return false }
        if video.isLiveStream { return false }
        if video.duration <= 0 { return false }
        return isPlayableURLString(video.videoURL)
    }
    
    private func isPlayableFlick(_ flick: NuclearFlick) -> Bool {
        if flick.contentSource == .youtube || flick.videoURL.lowercased().contains("youtube.com") || flick.videoURL.lowercased().contains("youtu.be") {
            return AppConfig.Features.enableThirdPartyCatalog
                && !(flick.externalID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if flick.videoURL.lowercased().contains("example.com") { return false }
        let creatorName = flick.creator.displayName.lowercased()
        let creatorUsername = flick.creator.username.lowercased()
        if creatorName == "default user" || creatorUsername == "defaultuser" { return false }
        if flick.id.hasPrefix("free_") || flick.id.hasPrefix("demo_") || flick.id.hasPrefix("featured_") { return false }
        if flick.duration <= 0 { return false }
        if flick.thumbnailURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return isPlayableURLString(flick.videoURL)
    }
    
    private func isPlayableURLString(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http" || scheme == "file"
    }
    
    private func isKnownReliableURLString(_ value: String) -> Bool {
        let lowercased = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isPlayableURLString(lowercased) else { return false }
        return lowercased.contains("firebasestorage.googleapis.com")
            || lowercased.hasSuffix(".m3u8")
    }

    private func videoToFlick(_ video: Video) -> NuclearFlick {
        let creator = FlickCreator(
            id: video.creator.id,
            username: LiveProfileIdentity.shared.username(for: video.creator.id, fallback: video.creator.username),
            displayName: LiveProfileIdentity.shared.displayName(for: video.creator.id, fallback: video.creator.displayName),
            profileImageURL: LiveProfileIdentity.shared.imageURL(for: video.creator.id, fallback: video.creator.profileImageURL) ?? "https://i.pravatar.cc/200?u=\(video.id)",
            isVerified: video.creator.isVerified
        )
        return NuclearFlick(
            id: video.id,
            videoURL: video.videoURL,
            thumbnailURL: video.thumbnailURL,
            title: video.title,
            description: video.description,
            duration: video.duration,
            viewCount: video.viewCount,
            likeCount: video.likeCount,
            commentCount: video.commentCount,
            shareCount: 0,
            createdAt: video.createdAt,
            creator: creator,
            tags: video.tags.isEmpty ? ["free", "watch"] : video.tags,
            musicTrack: FlickMusicTrack(
                title: "Original Audio",
                artist: video.creator.displayName,
                albumArt: video.creator.profileImageURL ?? "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"
            ),
            contentSource: video.contentSource ?? .userUploaded,
            externalID: video.externalID,
            engagementStore: .videos
        )
    }
}


