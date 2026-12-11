//
//  PlaybackAudioSession.swift
//  MyChannel
//
//  Single owner of the app's *playback* AVAudioSession configuration.
//
//  Video playback previously configured the audio session in three separate
//  places — MyChannelApp launch, GlobalPlayerAudioLifecycle, and
//  VideoPlayerManager — each with a *different* option set. That produced
//  repeated setCategory/setActive churn and OSStatus -50 (paramErr) errors in
//  the logs (one of which was `setActive(true, options: .notifyOthersOnDeactivation)`,
//  an invalid combination — that option is only valid when deactivating).
//
//  Routing every playback consumer through this idempotent owner removes the
//  conflict and gives us one canonical category.
//
//  NOTE: Recording features (VoiceSearch `.record`, WatchParty `.playAndRecord`)
//  are intentionally NOT routed here — they own the session while active. They
//  should call `PlaybackAudioSession.shared.reactivate()` when they finish so
//  playback audio is restored cleanly.
//

import AVFoundation

final class PlaybackAudioSession {
    static let shared = PlaybackAudioSession()
    private init() {}

    private var isConfigured = false
    private var isSessionActive = false

    /// Idempotently applies a playback category and activates the session.
    /// Picture in Picture stays impossible until this succeeds.
    @discardableResult
    func activate() -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        if !Thread.isMainThread {
            return DispatchQueue.main.sync { activate() }
        }
        let session = AVAudioSession.sharedInstance()
        do {
            if !isConfigured || session.category != .playback {
                try applyPlaybackCategory(to: session)
                isConfigured = true
            }
            if !isSessionActive {
                // No options here: `.notifyOthersOnDeactivation` is only valid
                // when deactivating and passing it to setActive(true) yields -50.
                try session.setActive(true)
                isSessionActive = true
            }
            return true
        } catch {
            isConfigured = false
            isSessionActive = false
            #if DEBUG
            print("⚠️ [PlaybackAudioSession] activate failed: \(error.localizedDescription)")
            #endif
            return false
        }
        #endif
    }

    /// `.moviePlayback` plus Bluetooth options returns OSStatus -50 on this OS.
    /// Picture in Picture only requires an active `.playback` session, so fall
    /// back until one configuration is accepted.
    private func applyPlaybackCategory(to session: AVAudioSession) throws {
        let attempts: [(AVAudioSession.Mode, AVAudioSession.CategoryOptions)] = [
            (.moviePlayback, [.allowAirPlay, .allowBluetoothA2DP]),
            (.moviePlayback, [.allowAirPlay]),
            (.moviePlayback, []),
            (.default, [])
        ]
        var lastError: Error?
        for (mode, options) in attempts {
            do {
                try session.setCategory(.playback, mode: mode, options: options)
                return
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: NSOSStatusErrorDomain, code: -50)
    }

    /// Forces the next `activate()` to re-apply the category and re-activate.
    /// Call after an interruption/route change, or when a recording consumer
    /// hands the session back.
    func reactivate() {
        isConfigured = false
        isSessionActive = false
        activate()
    }
}
