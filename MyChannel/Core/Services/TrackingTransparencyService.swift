//
//  TrackingTransparencyService.swift
//  MyChannel
//
//  App Tracking Transparency (ATT) request management,
//  authorization status tracking, and consent persistence.
//

import Foundation
import AppTrackingTransparency
import AdSupport

@MainActor
final class TrackingTransparencyService: ObservableObject {
    static let shared = TrackingTransparencyService()

    private init() {
        // Sync real system status immediately so shouldPrompt is accurate on first query.
        // Without this, authorizationStatus defaults to .notDetermined even if the user
        // already responded — causing requestAuthorization to silently no-op on repeat launches.
        checkStatus()
    }

    @Published private(set) var authorizationStatus: ATTrackingManager.AuthorizationStatus = .notDetermined
    @Published private(set) var idfa: String = ""

    func requestAuthorization() async -> ATTrackingManager.AuthorizationStatus {
        let status = await ATTrackingManager.requestTrackingAuthorization()
        applyResolvedStatus(status)
        await AdMobManager.shared.initializeAfterTrackingDetermined(status)
        return status
    }

    func checkStatus() {
        applyResolvedStatus(ATTrackingManager.trackingAuthorizationStatus)
    }

    /// Call when ATT is already resolved (returning user) so ads still initialize in compliance order.
    func finalizeAdsIfNeeded() async {
        guard authorizationStatus != .notDetermined else { return }
        await AdMobManager.shared.initializeAfterTrackingDetermined(authorizationStatus)
    }

    private func applyResolvedStatus(_ status: ATTrackingManager.AuthorizationStatus) {
        authorizationStatus = status
        if status == .authorized {
            idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString
        } else {
            idfa = ""
        }
    }

    var canTrack: Bool { authorizationStatus == .authorized }
    var shouldPrompt: Bool { authorizationStatus == .notDetermined }
}
