import SwiftUI
import Combine
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
class HomeViewModel: ObservableObject {
    @Published var miniActive = false
    @Published var isRefreshing: Bool = false
    
    // Routing state
    @Published var route: FullScreenRoute? = nil
    @Published var showingQuickProfile = false
    @Published var showingSettings = false
    @Published var showingSwitchProfile = false
    @Published var showingFeaturedManager = false
    @Published var showingEditProfile = false

    // Pending action to run AFTER the quick profile sheet finishes dismissing.
    // This avoids the old `Task.sleep` + NotificationCenter round-trip and the
    // racy "present a sheet while another is still dismissing" problem.
    @Published var pendingQuickProfileAction: QuickProfileAction? = nil

    enum QuickProfileAction {
        case creatorStudio
        case viewChannel
        case settings
        case switchProfile
        case editProfile
        case analytics
    }
    
    // Featured content
    @Published var featuredContent: [Video] = []
    
    // Stories
    @Published var showingStories: Bool = true
    @Published var assetStories: [AssetStory] = []
    @Published var allAssetStories: [AssetStory] = []
    @Published var presentStoryCreator: Bool = false
    /// Latest `loadUserStories` request; stale tasks must not overwrite trays.
    var storiesLoadToken = UUID()
    
    // Filters
    @Published var selectedHomeChip: HomeFilterChip = .all
    
    // Infinite Scroll Feed
    @Published var feedVideos: [Video] = []
    @Published var isLoadingFeed: Bool = false
    #if canImport(FirebaseFirestore)
    private var lastDocument: DocumentSnapshot? = nil
    #endif
    private var hasMoreVideos: Bool = true
    
    /// 🔥 YOUTUBE PARITY: Instantly show a freshly uploaded video at the top of the
    /// feed without waiting for a Firestore round-trip. Called when the upload flow
    /// posts `RefreshHomeFeed`. De-dupes so a later refresh won't show it twice.
    func insertUploadedVideoAtTop(_ video: Video) {
        guard video.isPublic else { return }
        feedVideos.removeAll { $0.id == video.id }
        feedVideos.insert(video, at: 0)
    }

    func fetchFeedVideos(refresh: Bool = false) async {
        guard !isLoadingFeed else { return }

        if refresh {
            feedVideos = []
            #if canImport(FirebaseFirestore)
            lastDocument = nil
            #endif
            hasMoreVideos = true
        }
        guard hasMoreVideos else { return }

        isLoadingFeed = true
        defer { isLoadingFeed = false }

        #if canImport(FirebaseFirestore)
        do {
            let pageSize = feedVideos.isEmpty ? 50 : 24
            var query: Query = Firestore.firestore().collection("videos")
                .whereField("isPublic", isEqualTo: true)
                .order(by: "createdAt", descending: true)
                .limit(to: pageSize)
            
            if let lastDoc = lastDocument {
                query = query.start(afterDocument: lastDoc)
            }
            
            let snap = try await query.getDocuments()
            if snap.documents.count < pageSize {
                hasMoreVideos = false
            }
            lastDocument = snap.documents.last
            
            var newVideos: [Video] = []
            for doc in snap.documents {
                guard let video = Self.videoFromPublicFirestoreDocument(doc) else { continue }
                newVideos.append(video)
            }
            
            newVideos = await applyFeedPersonalization(to: newVideos)
            
            self.feedVideos.append(contentsOf: newVideos.filter { newVideo in
                !self.feedVideos.contains(where: { $0.id == newVideo.id })
            })
        } catch {
            print("🚨 [HomeViewModel] Error fetching feed videos: \(error)")
        }
        #endif
    }

    #if canImport(FirebaseFirestore)
    private static func videoFromPublicFirestoreDocument(_ doc: DocumentSnapshot) -> Video? {
        let d = doc.data() ?? [:]
        let rawVideoUrl = ((d["videoUrl"] as? String) ?? (d["videoURL"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawVideoUrl.isEmpty else { return nil }

        let creatorId = d["userId"] as? String ?? ""
        let embeddedName = d["creatorDisplayName"] as? String ?? d["creatorName"] as? String ?? "Creator"
        let creator = User(
            id: creatorId,
            username: LiveProfileIdentity.shared.username(for: creatorId, fallback: d["creatorUsername"] as? String ?? "user"),
            displayName: LiveProfileIdentity.shared.displayName(for: creatorId, fallback: embeddedName),
            email: "",
            profileImageURL: LiveProfileIdentity.shared.imageURL(for: creatorId, fallback: d["creatorProfileImage"] as? String ?? d["creatorAvatarURL"] as? String),
            bannerImageURL: nil,
            bio: nil,
            subscriberCount: 0,
            videoCount: 0,
            isVerified: (d["creatorVerified"] as? Bool) ?? false,
            isCreator: true,
            createdAt: Date()
        )

        let createdAt = (d["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        return Video(
            id: doc.documentID,
            title: d["title"] as? String ?? "",
            description: d["description"] as? String ?? "",
            thumbnailURL: d["thumbnailUrl"] as? String ?? d["thumbnailURL"] as? String ?? "",
            videoURL: rawVideoUrl,
            duration: (d["duration"] as? Double) ?? 0,
            viewCount: (d["viewCount"] as? Int) ?? 0,
            likeCount: (d["likeCount"] as? Int) ?? 0,
            createdAt: createdAt,
            creator: creator,
            category: VideoCategory(rawValue: d["category"] as? String ?? "") ?? .entertainment,
            tags: (d["tags"] as? [String]) ?? [],
            isPublic: true,
            visibility: .public,
            isLiveStream: (d["isLiveStream"] as? Bool) ?? false
        )
    }
    #endif

    private func applyFeedPersonalization(to videos: [Video]) async -> [Video] {
        var newVideos = videos
        guard let currentUserId = AuthenticationManager.shared.currentUser?.id else { return newVideos }

        if let rerankedSlots = try? await FeedAutopilotService.shared.rerank(
            currentFeed: newVideos.enumerated().map { FeedSlot(id: $0.element.id, position: $0.offset, predictedSatisfaction: 0.5, source: .personalized) },
            userId: currentUserId
        ) {
            let videoDict = Dictionary(uniqueKeysWithValues: newVideos.map { ($0.id, $0) })
            newVideos = rerankedSlots.compactMap { videoDict[$0.id] }
        }

        try? await SessionGraphRecommenderService.shared.recommend(userId: currentUserId, count: 5)
        let recommendedIds = Set(SessionGraphRecommenderService.shared.recommendations.map { $0.id })
        guard !recommendedIds.isEmpty else { return newVideos }
        let recommended = newVideos.filter { recommendedIds.contains($0.id) }
        let rest = newVideos.filter { !recommendedIds.contains($0.id) }
        return recommended + rest
    }

    /// Videos the selected Home chip should show. All keeps the full catalog.
    func videos(for chip: HomeFilterChip, history: [WatchHistoryItem]) -> [Video] {
        switch chip {
        case .all:
            return feedVideos
        case .music:
            return feedVideos.filter { $0.category == .music }
        case .gaming:
            return feedVideos.filter { $0.category == .gaming }
        case .news:
            return feedVideos.filter { $0.category == .news }
        case .live:
            return feedVideos.filter { $0.isLiveStream }
        case .recentlyUploaded:
            return feedVideos.sorted { $0.createdAt > $1.createdAt }
        case .watched:
            return watchedVideos(history: history)
        case .newToYou:
            let seen = Set(history.map(\.contentId))
            return feedVideos.filter { !seen.contains($0.id) }
        }
    }

    private func watchedVideos(history: [WatchHistoryItem]) -> [Video] {
        let items = history.filter { $0.contentType == .video }
        let byId = Dictionary(uniqueKeysWithValues: feedVideos.map { ($0.id, $0) })
        return items.map { item in
            if let match = byId[item.contentId] { return match }
            let creator = User(
                id: item.creatorId,
                username: item.creatorName,
                displayName: item.creatorName,
                email: ""
            )
            return Video(
                id: item.contentId,
                title: item.title,
                description: "",
                thumbnailURL: item.thumbnailURL,
                videoURL: "",
                duration: item.duration,
                viewCount: 0,
                likeCount: 0,
                creator: creator,
                category: .entertainment
            )
        }
    }
}

/// Keeps the heavy Home catalog `.task` from re-running every time the user
/// switches filter chips away from All and back (SwiftUI tears down `if` branches).
@MainActor
final class HomeCatalogLoader: ObservableObject {
    var hasPerformedInitialLoad = false
    var hasLoadedPublicFeed = false
}

/// Header chrome only. Home itself does not read this, so a scroll
/// does not rebuild the feed.
@MainActor
final class HomeChromeOffset: ObservableObject {
    @Published private(set) var showsBarBackground = false

    func update(_ raw: CGFloat) {
        let shows = raw > 50
        if shows != showsBarBackground {
            showsBarBackground = shows
        }
    }
}
