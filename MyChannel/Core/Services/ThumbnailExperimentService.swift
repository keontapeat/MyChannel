//
//  ThumbnailExperimentService.swift
//  MyChannel
//
//  Records one impression and one click per viewer for an active thumbnail test.
//  Scores are folded by the thumbnailSignals Cloud Function.
//

import Foundation
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

actor ThumbnailExperimentService {
    static let shared = ThumbnailExperimentService()

    private var impressedVideoIds = Set<String>()
    private var clickedVideoIds = Set<String>()
    private var pendingClicks = Set<String>()

    private init() {}

    func noteImpression(videoId: String, variant: String) {
        guard variant == "A" || variant == "B", !videoId.isEmpty else { return }
        guard impressedVideoIds.insert(videoId).inserted else { return }
        Task { [weak self] in
            await self?.commitImpression(videoId: videoId, variant: variant)
        }
    }

    func noteClick(videoId: String) async {
        guard !videoId.isEmpty else { return }
        guard clickedVideoIds.insert(videoId).inserted else { return }
        pendingClicks.insert(videoId)
        guard impressedVideoIds.contains(videoId) else { return }
        await writeClick(videoId: videoId)
    }

    private func commitImpression(videoId: String, variant: String) async {
        await writeImpression(videoId: videoId, variant: variant)
        guard pendingClicks.contains(videoId) else { return }
        await writeClick(videoId: videoId)
    }

    private func writeImpression(videoId: String, variant: String) async {
        #if canImport(FirebaseAuth) && canImport(FirebaseFirestore)
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else { return }
        let ref = Firestore.firestore()
            .collection("videos").document(videoId)
            .collection("thumbnailSignals").document(uid)
        do {
            try await ref.setData([
                "userId": uid,
                "variant": variant,
                "createdAt": FieldValue.serverTimestamp()
            ])
        } catch {
            // The viewer already has a signal. A later click updates it.
        }
        #endif
    }

    private func writeClick(videoId: String) async {
        #if canImport(FirebaseAuth) && canImport(FirebaseFirestore)
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else { return }
        let ref = Firestore.firestore()
            .collection("videos").document(videoId)
            .collection("thumbnailSignals").document(uid)
        do {
            try await ref.updateData(["clickedAt": FieldValue.serverTimestamp()])
        } catch {
            // No impression yet, or the click was already stored.
        }
        #endif
    }
}
