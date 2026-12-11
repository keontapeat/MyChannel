import Foundation
import SwiftUI
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

extension HomeViewModel {
    private static let storiesLogPrefix = "📖 [HomeViewModel+Stories]"
    #if canImport(FirebaseFirestore)
    private static var storiesRealtimeListeners: [ListenerRegistration] = []
    private static var storiesReloadDebounce: Task<Void, Never>?
    #endif

    func startStoriesRealtimeSync(appState: AppState) {
        #if canImport(FirebaseFirestore)
        stopStoriesRealtimeSync()
        guard appState.isAuthenticated, let uid = appState.currentUser?.id else { return }

        let db = Firestore.firestore()
        var creatorIds = Set(appState.subscriptions)
        creatorIds.insert(uid)

        let idList = Array(creatorIds)
        let chunks = stride(from: 0, to: idList.count, by: 30).map {
            Array(idList[$0..<min($0 + 30, idList.count)])
        }

        var listeners: [ListenerRegistration] = []
        for chunk in chunks where !chunk.isEmpty {
            let reg = db.collection("stories")
                .whereField("creatorId", in: chunk)
                .addSnapshotListener { [weak self] _, error in
                    guard error == nil else { return }
                    guard let self else { return }
                    Self.scheduleStoriesReload(viewModel: self, appState: appState)
                }
            listeners.append(reg)
        }

        Self.storiesRealtimeListeners = listeners
        #endif
    }

    func stopStoriesRealtimeSync() {
        #if canImport(FirebaseFirestore)
        for reg in Self.storiesRealtimeListeners {
            reg.remove()
        }
        Self.storiesRealtimeListeners.removeAll()
        Self.storiesReloadDebounce?.cancel()
        Self.storiesReloadDebounce = nil
        #endif
    }

    #if canImport(FirebaseFirestore)
    private static func scheduleStoriesReload(viewModel: HomeViewModel, appState: AppState) {
        storiesReloadDebounce?.cancel()
        storiesReloadDebounce = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            viewModel.loadUserStories(appState: appState)
        }
    }
    #endif

    func loadUserStories(appState: AppState) {
        guard appState.isAuthenticated, let currentUser = appState.currentUser else {
            assetStories = []
            allAssetStories = []
            return
        }

        let token = UUID()
        storiesLoadToken = token

        Task { @MainActor in
            print("\(Self.storiesLogPrefix) load started for user: \(currentUser.username) (id: \(currentUser.id))")
            try? await StorySeenTracker.shared.fetchSeen(userId: currentUser.id)
            try? await StorySeenTracker.shared.clearExpired(userId: currentUser.id)
            var creatorsForCloseFriends = Set(appState.subscriptions)
            creatorsForCloseFriends.insert(currentUser.id)
            CloseFriendsService.shared.clearCache()
            StorySubscriberAccessService.shared.clearCache()
            await CloseFriendsService.shared.preloadViewerMemberships(
                creatorIds: creatorsForCloseFriends,
                viewerId: currentUser.id
            )
            await StorySubscriberAccessService.shared.preload(
                creatorIds: creatorsForCloseFriends,
                viewerId: currentUser.id
            )
            var collected: [AssetStory] = []
            let blockedUserIds = await loadBlockedUserIds(for: currentUser.id)

            if let mine = try? await DatabaseService.shared.fetchStoriesByCreator(creatorId: currentUser.id), !mine.isEmpty {
                let mapped = mine.map { s -> AssetStory in
                    let media: AssetMedia = (s.mediaType == .video) ? .video(s.mediaURL) : .image(s.mediaURL)
                    return AssetStory(
                        media: media,
                        username: currentUser.username,
                        authorImageName: currentUser.profileImageURL ?? "",
                        creatorId: currentUser.id,
                        originalStoryId: s.id,
                        isCloseFriends: s.isCloseFriends,
                        createdAt: s.createdAt
                    )
                }
                collected.append(contentsOf: mapped)
            }

            if !appState.subscriptions.isEmpty {
                let followed = Array(appState.subscriptions)
                if let stories = try? await DatabaseService.shared.fetchActiveStoriesForCreators(followed), !stories.isEmpty {
                    collected.append(
                        contentsOf: await mapStories(
                            stories.filter { shouldIncludeStory($0, currentUserId: currentUser.id, appState: appState, blockedUserIds: blockedUserIds) }
                        )
                    )
                }
            }

            let hasOtherStories = collected.contains { $0.username.lowercased() != currentUser.username.lowercased() }
            if !hasOtherStories {
                if let allStories = try? await DatabaseService.shared.fetchAllActiveStories(limit: 24), !allStories.isEmpty {
                    collected.append(
                        contentsOf: await mapStories(
                            allStories.filter { shouldIncludeStory($0, currentUserId: currentUser.id, appState: appState, blockedUserIds: blockedUserIds) }
                        )
                    )
                }
            }

            guard storiesLoadToken == token else {
                print("\(Self.storiesLogPrefix) load abandoned (stale)")
                return
            }

            collected = orderedStoriesForTray(collected, currentUserId: currentUser.id)
            allAssetStories = collected
            assetStories = uniqueStoriesPerUser(collected)
            print("✅ \(Self.storiesLogPrefix) complete — \(allAssetStories.count) total, \(assetStories.count) bubbles")
        }
    }

    func resolveVideoForPlayback(_ video: Video) async -> Video {
        let trimmed = video.videoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else { return video }
        if let full = try? await VideoFirestoreService.shared.fetchMultipleVideos(videoIds: [video.id]).first {
            return full
        }
        return video
    }

    private func mapStories(_ stories: [Story]) async -> [AssetStory] {
        let creatorIds = Set(stories.map(\.creatorId))
        let userMap: [String: User] = await withTaskGroup(of: (String, User?).self) { group in
            for cid in creatorIds {
                group.addTask { (cid, try? await UserFirestoreService.shared.fetchUser(id: cid)) }
            }
            var result: [String: User] = [:]
            for await (cid, user) in group { result[cid] = user }
            return result
        }
        return stories.map { s in
            let media: AssetMedia = (s.mediaType == .video) ? .video(s.mediaURL) : .image(s.mediaURL)
            let user = userMap[s.creatorId]
            return AssetStory(
                media: media,
                username: user?.username ?? s.creatorId,
                authorImageName: user?.profileImageURL ?? "",
                creatorId: s.creatorId,
                originalStoryId: s.id,
                isCloseFriends: s.isCloseFriends,
                createdAt: s.createdAt
            )
        }
    }

    private func uniqueStoriesPerUser(_ input: [AssetStory]) -> [AssetStory] {
        var latestByCreator: [String: AssetStory] = [:]
        for story in input {
            let key = story.creatorId.isEmpty ? story.username.lowercased() : story.creatorId
            if let existing = latestByCreator[key] {
                if story.createdAt > existing.createdAt {
                    latestByCreator[key] = story
                }
            } else {
                latestByCreator[key] = story
            }
        }
        return Array(latestByCreator.values)
    }

    private func orderedStoriesForTray(_ stories: [AssetStory], currentUserId: String) -> [AssetStory] {
        let deduped = dedupeStories(stories)
        let seen = StorySeenTracker.shared.seenStoryIds
        return deduped.sorted { lhs, rhs in
            let lhsOwn = lhs.creatorId == currentUserId
            let rhsOwn = rhs.creatorId == currentUserId
            if lhsOwn != rhsOwn { return lhsOwn }

            let lhsSeen = seen.contains(lhs.stableStoryId)
            let rhsSeen = seen.contains(rhs.stableStoryId)
            if lhsSeen != rhsSeen { return !lhsSeen }

            return lhs.username.localizedCaseInsensitiveCompare(rhs.username) == .orderedAscending
        }
    }

    private func dedupeStories(_ stories: [AssetStory]) -> [AssetStory] {
        var seenIds = Set<String>()
        return stories.filter { seenIds.insert($0.stableStoryId).inserted }
    }

    private func shouldIncludeStory(
        _ story: Story,
        currentUserId: String,
        appState: AppState,
        blockedUserIds: Set<String>
    ) -> Bool {
        guard !story.isExpired else { return false }
        guard !blockedUserIds.contains(story.creatorId) else { return false }

        if story.creatorId == currentUserId { return true }

        if story.isCloseFriends {
            return CloseFriendsService.shared.canViewCloseFriendsStory(
                creatorId: story.creatorId,
                viewerId: currentUserId
            )
        }

        let audience = (story.audience ?? "public").lowercased()

        switch audience {
        case "public":
            return true
        case "friends":
            return appState.subscriptions.contains(story.creatorId)
        case "followers":
            return StorySubscriberAccessService.shared.isSubscriber(
                to: story.creatorId,
                viewerId: currentUserId,
                appSubscriptions: appState.subscriptions
            )
        case "close", "closefriends", "close_friends":
            return CloseFriendsService.shared.canViewCloseFriendsStory(
                creatorId: story.creatorId,
                viewerId: currentUserId
            )
        case "hidden_from":
            return false
        default:
            return audience.isEmpty || audience == "public"
        }
    }

    private func loadBlockedUserIds(for userId: String) async -> Set<String> {
        #if canImport(FirebaseFirestore)
        do {
            let snapshot = try await Firestore.firestore()
                .collection("users")
                .document(userId)
                .collection("blockedUsers")
                .getDocuments()
            return Set(snapshot.documents.map(\.documentID))
        } catch {
            print("⚠️ \(Self.storiesLogPrefix) blocked users fetch failed: \(error.localizedDescription)")
        }
        #endif
        return []
    }
}