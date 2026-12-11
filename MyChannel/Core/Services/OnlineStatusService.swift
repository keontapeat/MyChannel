//
//  OnlineStatusService.swift
//  MyChannel
//
//  Publishes "active now" only when that account turned Show Online Status on.
//  Leaving the app or turning the switch off clears it for every viewer.
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@MainActor
final class OnlineStatusService {
    static let shared = OnlineStatusService()
    static let freshInterval: TimeInterval = 90

    private var timer: Timer?
    private var userId: String?
    private var isVisible = false

    private init() {}

    func sync(userId: String?, showOnlineStatus: Bool, appIsActive: Bool) {
        guard let userId, !userId.isEmpty else {
            let previous = self.userId
            stopTimer()
            self.userId = nil
            isVisible = false
            if let previous {
                Task { await setOnline(false, userId: previous) }
            }
            return
        }

        let previousId = self.userId
        let shouldShow = showOnlineStatus && appIsActive
        let changed = previousId != userId || shouldShow != isVisible
        self.userId = userId
        isVisible = shouldShow

        if let previousId, previousId != userId {
            Task { await setOnline(false, userId: previousId) }
        }
        if changed {
            Task { await setOnline(shouldShow, userId: userId) }
        }
        if shouldShow {
            startTimer()
        } else {
            stopTimer()
        }
    }

    func goOffline() async {
        stopTimer()
        isVisible = false
        guard let userId else { return }
        await setOnline(false, userId: userId)
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 40, repeats: true) { _ in
            Task { @MainActor in
                let service = OnlineStatusService.shared
                guard service.isVisible, let userId = service.userId else { return }
                await service.setOnline(true, userId: userId)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func setOnline(_ online: Bool, userId: String) async {
        #if canImport(FirebaseFirestore)
        let ref = Firestore.firestore().collection("users").document(userId)
        let payload: [String: Any] = online
            ? ["lastActiveAt": FieldValue.serverTimestamp()]
            : ["lastActiveAt": FieldValue.delete()]
        try? await ref.setData(payload, merge: true)
        #endif
    }
}

@MainActor
final class OnlinePresenceMonitor: ObservableObject {
    @Published private(set) var isOnline = false
    #if canImport(FirebaseFirestore)
    private var listener: ListenerRegistration?
    #endif
    private var freshnessTimer: Timer?
    private var watchingId: String?
    private var showsStatus = false
    private var lastActiveAt: Date?

    func watch(userId: String) {
        guard watchingId != userId else { return }
        stop()
        watchingId = userId
        #if canImport(FirebaseFirestore)
        listener = Firestore.firestore().collection("users").document(userId)
            .addSnapshotListener { [weak self] snapshot, _ in
                let data = snapshot?.data()
                let shows = data?["showOnlineStatus"] as? Bool ?? false
                let lastActive = (data?["lastActiveAt"] as? Timestamp)?.dateValue()
                Task { @MainActor in
                    guard let self, self.watchingId == userId else { return }
                    self.showsStatus = shows
                    self.lastActiveAt = lastActive
                    self.recompute()
                }
            }
        #endif
        freshnessTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.recompute()
            }
        }
    }

    func stop() {
        #if canImport(FirebaseFirestore)
        listener?.remove()
        listener = nil
        #endif
        freshnessTimer?.invalidate()
        freshnessTimer = nil
        watchingId = nil
        showsStatus = false
        lastActiveAt = nil
        isOnline = false
    }

    private func recompute() {
        guard showsStatus, let lastActiveAt else {
            isOnline = false
            return
        }
        let age = Date().timeIntervalSince(lastActiveAt)
        isOnline = age > -45 && age < OnlineStatusService.freshInterval
    }
}
