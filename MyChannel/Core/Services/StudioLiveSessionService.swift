//
//  StudioLiveSessionService.swift
//  MyChannel
//
//  Firestore-backed live-session lifecycle for the Creator Studio "Live" tab.
//  Persists a document in `live_streams/{id}` so a creator's go-live state,
//  title, stream key, and past broadcasts survive app restarts and are visible
//  to viewers. Matches the existing `live_streams` security rule (owner-only
//  write via the streamerId field).
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class StudioLiveSessionService: ObservableObject {
    static let shared = StudioLiveSessionService()
    private init() {}

    #if canImport(FirebaseFirestore)
    private var db: Firestore { Firestore.firestore() }
    #endif

    @Published var isLoading = false

    struct StudioLiveSession: Identifiable, Equatable {
        let id: String
        var title: String
        var description: String
        var streamerId: String
        var status: String        // "live" | "ended"
        var viewerCount: Int
        var startedAt: Date
        var endedAt: Date?
    }

    struct LiveStartResult: Equatable {
        let id: String
        let streamKey: String
        let rtmpURL: String
    }

    /// Start a broadcast through the live-control service. That service writes
    /// `live_streams` with the Admin SDK. Clients cannot set `status: live` or
    /// store a stream key under the security rules.
    func startSession(streamerId: String, title: String, description: String) async throws -> LiveStartResult {
        guard !streamerId.isEmpty else {
            throw NSError(domain: "Live", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sign in required to go live"])
        }
        isLoading = true
        defer { isLoading = false }
        let response = try await LiveControlService.shared.startLive(
            LiveControlService.StartRequest(
                title: title,
                description: description,
                category: "live",
                isPublic: true,
                enableChat: true,
                saveReplay: true,
                userId: streamerId
            )
        )
        return LiveStartResult(id: response.id, streamKey: response.streamKey, rtmpURL: response.rtmpUrl)
    }

    /// Mark a session ended via the same server, which is allowed to change status.
    func endSession(streamId: String) async throws {
        guard !streamId.isEmpty else {
            throw NSError(domain: "Live", code: 400, userInfo: [NSLocalizedDescriptionKey: "Missing stream id"])
        }
        try await LiveControlService.shared.endLive(id: streamId)
    }

    /// Past broadcasts for this creator, newest first.
    func fetchPastSessions(streamerId: String, limit: Int = 20) async throws -> [StudioLiveSession] {
        #if canImport(FirebaseFirestore)
        guard !streamerId.isEmpty else { return [] }
        isLoading = true; defer { isLoading = false }
        async let byUser = db.collection("live_streams")
            .whereField("userId", isEqualTo: streamerId)
            .limit(to: limit)
            .getDocuments()
        async let byStreamer = db.collection("live_streams")
            .whereField("streamerId", isEqualTo: streamerId)
            .limit(to: limit)
            .getDocuments()
        let userSnap = try await byUser
        let streamerSnap = (try? await byStreamer) ?? userSnap
        var seen = Set<String>()
        let snapDocuments = (userSnap.documents + streamerSnap.documents).filter { seen.insert($0.documentID).inserted }
        return snapDocuments.map { doc in
            let d = doc.data()
            return StudioLiveSession(
                id: doc.documentID,
                title: d["title"] as? String ?? "Untitled stream",
                description: d["description"] as? String ?? "",
                streamerId: (d["streamerId"] as? String) ?? (d["userId"] as? String) ?? streamerId,
                status: d["status"] as? String ?? "ended",
                viewerCount: d["viewerCount"] as? Int ?? 0,
                startedAt: (d["startedAt"] as? Timestamp)?.dateValue() ?? Date(),
                endedAt: (d["endedAt"] as? Timestamp)?.dateValue()
            )
        }
        .sorted { $0.startedAt > $1.startedAt }
        #else
        return []
        #endif
    }
}
