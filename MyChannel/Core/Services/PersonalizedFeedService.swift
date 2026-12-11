import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class PersonalizedFeedService: ObservableObject {
    static let shared = PersonalizedFeedService()
    private init() {}

    #if canImport(FirebaseFirestore)
    private var db: Firestore { Firestore.firestore() }
    #endif

    // MARK: - Helper: Resolve creator user from Firestore
    #if canImport(FirebaseFirestore)
    private func resolveCreator(from data: [String: Any]) async -> User {
        // Prefer explicit userId stored on the video
        let creatorId = data["userId"] as? String ?? ""
        
        // If we have a creatorId, try to fetch the real user document
        if !creatorId.isEmpty {
            do {
                let userDoc = try await db.collection("users").document(creatorId).getDocument()
                if let userData = userDoc.data() {
                    return User(
                        id: creatorId,
                        username: userData["username"] as? String ?? "user",
                        displayName: userData["displayName"] as? String ?? "Creator",
                        email: userData["email"] as? String ?? "",
                        profileImageURL: userData["profileImageURL"] as? String ?? userData["profileImageUrl"] as? String,
                        bannerImageURL: userData["bannerImageURL"] as? String ?? userData["bannerImageUrl"] as? String,
                        bio: userData["bio"] as? String,
                        subscriberCount: (userData["subscriberCount"] as? Int) ?? 0,
                        videoCount: (userData["videoCount"] as? Int) ?? 0,
                        isVerified: (userData["isVerified"] as? Bool) ?? false,
                        isCreator: true,
                        createdAt: (userData["createdAt"] as? Timestamp)?.dateValue() ?? Date()
                    )
                }
            } catch {
                print("⚠️ [PersonalizedFeedService] Failed to resolve creator for video: \(error)")
            }
        }
        
        // Fallback: use current user if available, otherwise defaultUser
        return AppState.shared.currentUser ?? User.defaultUser
    }
    #endif

    func generateForYou(userId: String, limit: Int = 20) async -> [Video] {
        // 1. Fetch user's history + likes for signals
        let history = await HistoryService.shared.fetch(userId: userId, limit: 50)
        let likedCategories = history.compactMap { VideoCategory(rawValue: $0.contentType.rawValue) }.uniqued()
        let likedCreators = history.map { $0.creatorId }.uniqued()

        // 2. Fetch candidates from Firestore based on signals
        var candidates: [Video] = []

        #if canImport(FirebaseFirestore)
        do {
            // Fetch from liked categories
            for category in likedCategories.prefix(3) {
                let snap = try await db.collection("videos")
                    .whereField("category", isEqualTo: category.rawValue)
                    .whereField("visibility", isEqualTo: "public")
                    .order(by: "createdAt", descending: true)
                    .limit(to: 10)
                    .getDocuments()
                
                for doc in snap.documents {
                    let d = doc.data()
                    let creator = await resolveCreator(from: d)
                    let video = Video(
                        id: doc.documentID,
                        title: d["title"] as? String ?? "",
                        description: d["description"] as? String ?? "",
                        thumbnailURL: d["thumbnailUrl"] as? String ?? "",
                        videoURL: d["videoUrl"] as? String ?? "",
                        duration: (d["duration"] as? Double) ?? 0,
                        viewCount: (d["viewCount"] as? Int) ?? 0,
                        likeCount: (d["likeCount"] as? Int) ?? 0,
                        creator: creator,
                        category: category
                    )
                    candidates.append(video)
                }
            }

            // Fetch from subscribed creators
            for creatorId in likedCreators.prefix(5) {
                let snap = try await db.collection("videos")
                    .whereField("ownerUid", isEqualTo: creatorId)
                    .whereField("visibility", isEqualTo: "public")
                    .order(by: "createdAt", descending: true)
                    .limit(to: 5)
                    .getDocuments()
                
                for doc in snap.documents {
                    let d = doc.data()
                    let creator = await resolveCreator(from: d)
                    let video = Video(
                        id: doc.documentID,
                        title: d["title"] as? String ?? "",
                        description: d["description"] as? String ?? "",
                        thumbnailURL: d["thumbnailUrl"] as? String ?? "",
                        videoURL: d["videoUrl"] as? String ?? "",
                        duration: (d["duration"] as? Double) ?? 0,
                        viewCount: (d["viewCount"] as? Int) ?? 0,
                        likeCount: (d["likeCount"] as? Int) ?? 0,
                        creator: creator,
                        category: .entertainment
                    )
                    candidates.append(video)
                }
            }
        } catch { }
        #endif

        // 3. Fallback to Firestore public videos if empty
        if candidates.isEmpty {
            let fetched = await VideoFirestoreService.shared.fetchAllPublicVideos(limit: limit)
            candidates = fetched.filter { vid in
                likedCategories.contains(vid.category) || likedCreators.contains(vid.creator.id)
            }
            if candidates.isEmpty { candidates = Array(fetched.shuffled().prefix(limit)) }
        }

        // 4. Score and rank — apply RealUserRankingGate so real uploads
        //    naturally surface above seed content as the platform grows.
        //    Seed data is NEVER deleted; it just earns a lower multiplier.
        await RealUserRankingGate.shared.refreshIfNeeded()

        let scored = candidates.map { vid -> (Video, Double) in
            var score = 0.0
            if likedCategories.contains(vid.category) { score += 0.3 }
            if likedCreators.contains(vid.creator.id) { score += 0.4 }
            score += min(Double(vid.viewCount) / 1_000_000, 0.2) // popularity
            let daysSince = Date().timeIntervalSince(vid.createdAt) / (24 * 3600)
            score += max(0, 0.1 - daysSince / 30.0) // recency
            // 🏆 Fair ranking: real user uploads rise, seed content falls back
            score = RealUserRankingGate.shared.adjustedScore(rawScore: score, for: vid)
            return (vid, score)
        }

        return scored.sorted { $0.1 > $1.1 }.map { $0.0 }.prefix(limit).map { $0 }
    }
    
    func generateHomeFeed(limit: Int = 20) async -> [Video] {
        // Generate a general home feed that includes all uploaded content
        var videos: [Video] = []
        
        #if canImport(FirebaseFirestore)
        do {
            // 🔥 PRIORITY: Fetch all uploaded videos from Firestore
            let snap = try await db.collection("videos")
                .whereField("visibility", isEqualTo: "public")
                .order(by: "createdAt", descending: true)
                .limit(to: limit)
                .getDocuments()
            
            for doc in snap.documents {
                let d = doc.data()
                let creator = await resolveCreator(from: d)
                let video = Video(
                    id: doc.documentID,
                    title: d["title"] as? String ?? "",
                    description: d["description"] as? String ?? "",
                    thumbnailURL: d["thumbnailUrl"] as? String ?? "",
                    videoURL: d["videoUrl"] as? String ?? "",
                    duration: (d["duration"] as? Double) ?? 0,
                    viewCount: (d["viewCount"] as? Int) ?? 0,
                    likeCount: (d["likeCount"] as? Int) ?? 0,
                    creator: creator,
                    category: VideoCategory(rawValue: d["category"] as? String ?? "entertainment") ?? .entertainment
                )
                videos.append(video)
            }
        } catch {
            print("Error fetching home feed videos: \(error)")
        }
        #endif
        
        // Fill remaining slots with seed catalog content if needed
        let remainingSlots = max(0, limit - videos.count)
        if remainingSlots > 0 {
            let filler: [Video] = AppConfig.Features.enableMockData && AppConfig.Features.enableThirdPartyCatalog
                ? SeedCatalogService.shared.seedVideos
                : SeedCatalogService.shared.freeCatalogVideos
            videos.append(contentsOf: filler.shuffled().prefix(remainingSlots))
        }

        // 🔥 SAFETY FILTER: Block legacy/test content from the feed.
        //
        // Two important behaviors:
        // 1. We never exclude the *current* signed-in user's own uploads — when
        //    the platform's only creator is the signed-in user, doing so leaves
        //    the For You feed permanently empty. (Owner sees own content.)
        // 2. We still drop a small list of legacy test titles ("cooking with kya",
        //    "screen recording 2025") that were posted as dev sanity checks.
        let blockedTitleSubstrings = ["cooking with kya", "screen recording 2025"]
        let currentUserId = AppState.shared.currentUser?.id ?? ""
        let currentUsername = (AppState.shared.currentUser?.username ?? "").lowercased()

        videos = videos.filter { video in
            // Always keep videos uploaded by the current user.
            if !currentUserId.isEmpty, video.creator.id == currentUserId { return true }
            if !currentUsername.isEmpty, video.creator.username.lowercased() == currentUsername { return true }

            let titleLower = video.title.lowercased()
            let hasBlockedTitle = blockedTitleSubstrings.contains { titleLower.contains($0) }
            if hasBlockedTitle {
                print("🚫 [PersonalizedFeedService] Filtering out legacy test title: '\(video.title)'")
                return false
            }
            if !AppConfig.Features.enableThirdPartyCatalog {
                let url = video.videoURL.lowercased()
                if video.contentSource == .youtube || url.contains("youtube.com") || url.contains("youtu.be") || url.contains("example.com") {
                    return false
                }
            }
            return true
        }

        // 🏆 FAIR RANKING: refresh real-user count, then re-sort so real uploads
        //    naturally rise above seed content as the platform grows.
        //    Seed/friend content stays — it just earns a lower score multiplier.
        await RealUserRankingGate.shared.refreshIfNeeded()
        videos = RealUserRankingGate.shared.ranked(videos)

        print("🏆 [PersonalizedFeedService] Phase: \(RealUserRankingGate.shared.phaseName) | " +
              "Real users: \(RealUserRankingGate.shared.realUserCount) | " +
              "Seed multiplier: \(RealUserRankingGate.shared.seedContentMultiplier)")

        return Array(videos.prefix(limit))
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

