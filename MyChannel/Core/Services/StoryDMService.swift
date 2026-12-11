//
//  StoryDMService.swift
//  MyChannel
//
//  Mirrors story replies into dm_threads (Instagram Direct parity).
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class StoryDMService {
    static let shared = StoryDMService()
    private init() {}

    static func threadId(participantA: String, participantB: String) -> String {
        [participantA, participantB].sorted().joined(separator: "_")
    }

    func sendStoryReply(
        senderId: String,
        creatorId: String,
        text: String,
        storyId: String,
        storyMediaURL: String?
    ) async {
        guard senderId != creatorId else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        let threadId = Self.threadId(participantA: senderId, participantB: creatorId)
        let threadRef = db.collection("dm_threads").document(threadId)
        let messageRef = threadRef.collection("messages").document()

        do {
            let threadSnap = try await threadRef.getDocument()
            if !threadSnap.exists {
                try await threadRef.setData([
                    "id": threadId,
                    "participants": [senderId, creatorId],
                    "createdAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(),
                    "lastMessage": trimmed.prefix(100),
                    "lastMessageAt": FieldValue.serverTimestamp(),
                    "unreadCount": [creatorId: 1, senderId: 0]
                ])
            } else {
                try await threadRef.setData([
                    "lastMessage": String(trimmed.prefix(100)),
                    "lastMessageAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(),
                    "unreadCount.\(creatorId)": FieldValue.increment(Int64(1))
                ], merge: true)
            }

            var payload: [String: Any] = [
                "id": messageRef.documentID,
                "senderId": senderId,
                "recipientId": creatorId,
                "text": trimmed,
                "read": false,
                "createdAt": FieldValue.serverTimestamp(),
                "storyId": storyId,
                "messageType": "story_reply"
            ]
            if let storyMediaURL, !storyMediaURL.isEmpty {
                payload["storyMediaURL"] = storyMediaURL
            }
            try await messageRef.setData(payload)
        } catch {
            print("🚨 [StoryDMService] Failed to mirror story reply to DM: \(error.localizedDescription)")
        }
        #endif
    }
}