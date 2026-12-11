//
//  MusicDiscoveryFeedService.swift
//  MyChannel
//
//  Firestore listener for artist-uploaded tracks.
//  Populates newDrops (recent uploads) and trendingUploads (top by streamCount).
//

import Foundation
import SwiftUI
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

// MARK: - Uploaded Track Model

struct UploadedTrack: Identifiable {
    let id: String
    let title: String
    let artistId: String
    let artistName: String
    let genre: String
    let artworkURL: String?
    let playbackURL: URL
    let streamCount: Int
    let likeCount: Int
    let uploadedAt: Date
    let isExplicit: Bool

    var isNew: Bool {
        Date().timeIntervalSince(uploadedAt) < 7 * 24 * 3600
    }
}

// MARK: - Service

@MainActor
final class MusicDiscoveryFeedService: ObservableObject {
    static let shared = MusicDiscoveryFeedService()
    private init() {}

    @Published var newDrops: [UploadedTrack] = []
    @Published var trendingUploads: [UploadedTrack] = []
    @Published var isLoading: Bool = false
    /// User-safe error copy for Music Hub (never raw Firestore messages).
    @Published private(set) var userFacingError: String?

    #if canImport(FirebaseFirestore)
    private var newDropsListener: ListenerRegistration?
    private var trendingListener: ListenerRegistration?
    private var preferFallbackQueries = false
    #endif

    func fetchAll() async {
        isLoading = true
        userFacingError = nil
        #if canImport(FirebaseFirestore)
        if preferFallbackQueries {
            await fetchAllFallback()
            isLoading = false
            return
        }
        #endif
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.listenNewDrops() }
            group.addTask { await self.listenTrending() }
        }
        isLoading = false
    }

    #if canImport(FirebaseFirestore)
    private func listenNewDrops() async {
        let db = Firestore.firestore()
        newDropsListener?.remove()
        newDropsListener = db.collection("music_tracks")
            .whereField("isPublished", isEqualTo: true)
            .whereField("status", isEqualTo: "published")
            .order(by: "uploadedAt", descending: true)
            .limit(to: 20)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                Task { @MainActor in
                    if let error {
                        if Self.shouldUseFallback(for: error) {
                            self.preferFallbackQueries = true
                            await self.fetchNewDropsFallback()
                            return
                        }
                        self.userFacingError = FirestoreUserFacingError.message(for: error, context: "new music")
                        return
                    }
                    self.newDrops = snapshot?.documents.compactMap { Self.track(from: $0) } ?? []
                    if !self.newDrops.isEmpty { self.userFacingError = nil }
                }
            }
    }

    private func listenTrending() async {
        let db = Firestore.firestore()
        trendingListener?.remove()
        trendingListener = db.collection("music_tracks")
            .whereField("isPublished", isEqualTo: true)
            .whereField("status", isEqualTo: "published")
            .order(by: "streamCount", descending: true)
            .limit(to: 20)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                Task { @MainActor in
                    if let error {
                        if Self.shouldUseFallback(for: error) {
                            self.preferFallbackQueries = true
                            await self.fetchTrendingFallback()
                            return
                        }
                        self.userFacingError = FirestoreUserFacingError.message(for: error, context: "trending music")
                        return
                    }
                    self.trendingUploads = snapshot?.documents.compactMap { Self.track(from: $0) } ?? []
                    if !self.trendingUploads.isEmpty { self.userFacingError = nil }
                }
            }
    }

    private func fetchAllFallback() async {
        await fetchNewDropsFallback()
        await fetchTrendingFallback()
    }

    private func fetchNewDropsFallback() async {
        let db = Firestore.firestore()
        newDropsListener?.remove()
        newDropsListener = nil
        do {
            let snap = try await db.collection("music_tracks")
                .whereField("isPublished", isEqualTo: true)
                .order(by: "uploadedAt", descending: true)
                .limit(to: 40)
                .getDocuments()
            let tracks = snap.documents
                .filter(Self.isPublishedDocument)
                .compactMap { Self.track(from: $0) }
            newDrops = Array(tracks.prefix(20))
            if !newDrops.isEmpty { userFacingError = nil }
        } catch {
            userFacingError = FirestoreUserFacingError.message(for: error, context: "new music")
        }
    }

    private func fetchTrendingFallback() async {
        let db = Firestore.firestore()
        trendingListener?.remove()
        trendingListener = nil
        do {
            let snap = try await db.collection("music_tracks")
                .whereField("isPublished", isEqualTo: true)
                .order(by: "streamCount", descending: true)
                .limit(to: 40)
                .getDocuments()
            let tracks = snap.documents
                .filter(Self.isPublishedDocument)
                .compactMap { Self.track(from: $0) }
            trendingUploads = Array(tracks.prefix(20))
            if !trendingUploads.isEmpty { userFacingError = nil }
        } catch {
            userFacingError = FirestoreUserFacingError.message(for: error, context: "trending music")
        }
    }

    private static func shouldUseFallback(for error: Error) -> Bool {
        let raw = error.localizedDescription.lowercased()
        return raw.contains("requires an index") || raw.contains("failed_precondition")
    }

    private static func isPublishedDocument(_ doc: QueryDocumentSnapshot) -> Bool {
        let d = doc.data()
        let published = (d["isPublished"] as? Bool) == true
        let status = (d["status"] as? String)?.lowercased() ?? ""
        return published && (status.isEmpty || status == "published")
    }

    private static func track(from doc: QueryDocumentSnapshot) -> UploadedTrack? {
        let d = doc.data()
        let renditions = d["renditions"] as? [String: Any]
        let playbackURL = MusicAPIClient.publicPlaybackURL(from: [
            renditions?["hls"] as? String,
            d["hlsURL"] as? String,
            d["streamURL"] as? String,
            renditions?["mp3"] as? String,
            d["mp3URL"] as? String
        ])
        guard
            let title = d["title"] as? String,
            let artistId = d["artistId"] as? String,
            let artistName = d["artistName"] as? String,
            let playbackURL
        else { return nil }

        let ts = (d["uploadedAt"] as? Timestamp)?.dateValue() ?? Date()
        return UploadedTrack(
            id: doc.documentID,
            title: title,
            artistId: artistId,
            artistName: artistName,
            genre: d["genre"] as? String ?? "Music",
            artworkURL: d["artworkURL"] as? String,
            playbackURL: playbackURL,
            streamCount: d["streamCount"] as? Int ?? 0,
            likeCount: d["likeCount"] as? Int ?? 0,
            uploadedAt: ts,
            isExplicit: d["isExplicit"] as? Bool ?? false
        )
    }

    func stopListening() {
        newDropsListener?.remove()
        trendingListener?.remove()
        newDropsListener = nil
        trendingListener = nil
    }
    #endif
}