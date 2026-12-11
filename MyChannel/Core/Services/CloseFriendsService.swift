//
//  CloseFriendsService.swift
//  MyChannel
//
//  Instagram-style close friends story visibility.
//  Membership: /close_friends/{creatorId}/members/{memberId}
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class CloseFriendsService {
    static let shared = CloseFriendsService()

    private var viewerIsMemberForCreator: Set<String> = []

    private init() {}

    private func cacheKey(creatorId: String, viewerId: String) -> String {
        "\(creatorId)_\(viewerId)"
    }

    func canViewCloseFriendsStory(creatorId: String, viewerId: String) -> Bool {
        if creatorId == viewerId { return true }
        return viewerIsMemberForCreator.contains(cacheKey(creatorId: creatorId, viewerId: viewerId))
    }

    /// Prefetch membership for followed creators (parallel doc lookups).
    func preloadViewerMemberships(creatorIds: Set<String>, viewerId: String) async {
        guard !viewerId.isEmpty, !creatorIds.isEmpty else { return }
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        await withTaskGroup(of: (String, Bool).self) { group in
            for creatorId in creatorIds where creatorId != viewerId {
                group.addTask {
                    let ref = db.collection("close_friends")
                        .document(creatorId)
                        .collection("members")
                        .document(viewerId)
                    let exists = (try? await ref.getDocument())?.exists ?? false
                    return (creatorId, exists)
                }
            }
            for await (creatorId, isMember) in group where isMember {
                viewerIsMemberForCreator.insert(cacheKey(creatorId: creatorId, viewerId: viewerId))
            }
        }
        #endif
    }

    func clearCache() {
        viewerIsMemberForCreator.removeAll()
    }

    func listMemberIds(creatorId: String) async -> [String] {
        #if canImport(FirebaseFirestore)
        do {
            let snap = try await Firestore.firestore()
                .collection("close_friends")
                .document(creatorId)
                .collection("members")
                .getDocuments()
            return snap.documents.map(\.documentID)
        } catch {
            print("🚨 [CloseFriendsService] list failed: \(error.localizedDescription)")
            return []
        }
        #else
        return []
        #endif
    }

    func addMember(creatorId: String, memberId: String) async throws {
        #if canImport(FirebaseFirestore)
        try await Firestore.firestore()
            .collection("close_friends")
            .document(creatorId)
            .collection("members")
            .document(memberId)
            .setData([
                "userId": memberId,
                "addedAt": FieldValue.serverTimestamp()
            ], merge: true)
        viewerIsMemberForCreator.insert(cacheKey(creatorId: creatorId, viewerId: memberId))
        #endif
    }

    func removeMember(creatorId: String, memberId: String) async throws {
        #if canImport(FirebaseFirestore)
        try await Firestore.firestore()
            .collection("close_friends")
            .document(creatorId)
            .collection("members")
            .document(memberId)
            .delete()
        viewerIsMemberForCreator.remove(cacheKey(creatorId: creatorId, viewerId: memberId))
        #endif
    }
}