//
//  StorySubscriberAccessService.swift
//  Stories with audience "followers" — viewer must subscribe to the creator.
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class StorySubscriberAccessService {
    static let shared = StorySubscriberAccessService()

    private var subscribedCreatorIds: Set<String> = []

    private init() {}

    func isSubscriber(to creatorId: String, viewerId: String, appSubscriptions: Set<String>) -> Bool {
        if creatorId == viewerId { return true }
        if appSubscriptions.contains(creatorId) { return true }
        return subscribedCreatorIds.contains(creatorId)
    }

    func preload(creatorIds: Set<String>, viewerId: String) async {
        subscribedCreatorIds.removeAll()
        guard !viewerId.isEmpty else { return }
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        await withTaskGroup(of: (String, Bool).self) { group in
            for creatorId in creatorIds where creatorId != viewerId {
                group.addTask {
                    let ref = db.collection("users")
                        .document(creatorId)
                        .collection("subscribers")
                        .document(viewerId)
                    let exists = (try? await ref.getDocument())?.exists ?? false
                    return (creatorId, exists)
                }
            }
            for await (creatorId, ok) in group where ok {
                subscribedCreatorIds.insert(creatorId)
            }
        }
        #endif
    }

    func clearCache() {
        subscribedCreatorIds.removeAll()
    }
}