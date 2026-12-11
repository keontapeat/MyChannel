//
//  NativePiPController.swift
//  MyChannel
//
//  🔥🔥🔥 THERMONUCLEAR PERFORMANCE: Native iOS PiP
//  Target: <50ms PiP start time (YouTube-level performance)
//

import AVKit
import SwiftUI
import UIKit

@MainActor
class NativePiPController: NSObject, ObservableObject {
    static let shared = NativePiPController()
    
    @Published var isPiPActive = false
    private var pipController: AVPictureInPictureController?
    private var pipPossibleObservation: NSKeyValueObservation?
    private var playerLayer: AVPlayerLayer?  // 🔥 PERF: Keep reference for reuse
    private var lastPlayer: AVPlayer?  // 🔥 PERF: Track player to avoid redundant setup
    private weak var exclusivePlayer: AVPlayer?
    private var isPiPPossible = false  // 🔥 PERF: Cache state for instant checks
    private var retryTask: Task<Void, Never>?  // 🔥 PERF: Cancel previous retry tasks
    private var startWaiter: ((Bool) -> Void)?
    private var startTimeout: Task<Void, Never>?
    private var isRestoringInterface = false
    
    private override init() {
        super.init()
        print("🎬 [NativePiP] THERMONUCLEAR Initialized")
    }
    
    /// 🔥 THERMONUCLEAR: Setup PiP controller with instant readiness
    func setup(with player: AVPlayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            return  // 🔥 PERF: Silent fail for unsupported devices
        }
        // The on-screen player already has a layer. A second one draws the broken-video glyph.
        if PiPPlayerManager.shared.onScreenPlayerLayer()?.player === player {
            return
        }
        
        // 🔥 PERF: Skip redundant setup if same player
        if lastPlayer === player && pipController != nil {
            attachLayerToWindowIfNeeded()
            print("⚡ [NativePiP] Reusing existing controller (same player)")
            return
        }
        
        // 🔥 PERF: Cancel any pending retry tasks
        retryTask?.cancel()
        
        // 🔥 PERF: Reuse player layer if possible
        if playerLayer == nil {
            playerLayer = AVPlayerLayer()
        }
        playerLayer?.player = player
        lastPlayer = player

        attachLayerToWindowIfNeeded()

        // 🔥 PERF: Setup controller immediately without async
        if let controller = AVPictureInPictureController(playerLayer: playerLayer!) {
            // 🔥 PERF: Invalidate old observer before creating new one
            pipPossibleObservation?.invalidate()
            
            controller.delegate = self
            controller.canStartPictureInPictureAutomaticallyFromInline = true
            
            // 🔥 Phase 31: Enable custom skipping controls and synchronize state
            if #available(iOS 15.0, *) {
                controller.requiresLinearPlayback = false
            }
            
            pipController = controller
            
            // 🔥 PERF: Cache initial state
            isPiPPossible = controller.isPictureInPicturePossible
            
            // 🔥 PERF: Direct KVO with immediate state sync
            pipPossibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] controller, _ in
                Task { @MainActor in
                    self?.isPiPPossible = controller.isPictureInPicturePossible
                }
            }
            
            print("✅ [NativePiP] Controller ready, possible: \(isPiPPossible)")
        }
    }
    
    /// True while this controller is the only layer allowed to render `player`.
    /// Inline players must drop the same instance or iOS draws the broken-video glyph.
    func claims(_ player: AVPlayer) -> Bool {
        exclusivePlayer === player
    }

    /// Move playback onto the single window-hosted layer and open the system PiP window.
    func startExclusive(with player: AVPlayer) async -> Bool {
        PlaybackAudioSession.shared.activate()
        if player.timeControlStatus != .playing {
            player.play()
        }
        if PiPPlayerManager.shared.currentPlayerViewController != nil {
            let started = await PiPPlayerManager.shared.startSystemPictureInPicture(for: player)
            if started {
                PiPPlayerManager.shared.retainVisibleControllerForSystemPiP()
                return true
            }
        }
        exclusivePlayer = player
        PiPPlayerManager.shared.releaseInlinePlayback()
        setup(with: player)

        guard let controller = pipController else {
            exclusivePlayer = nil
            return false
        }
        if controller.isPictureInPictureActive {
            return true
        }

        return await withCheckedContinuation { continuation in
            startWaiter?(false)
            startWaiter = { continuation.resume(returning: $0) }
            startPiP()
            startTimeout?.cancel()
            startTimeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard !Task.isCancelled else { return }
                self.finishStart(self.isActive)
            }
        }
    }

    private func finishStart(_ success: Bool) {
        startTimeout?.cancel()
        startTimeout = nil
        if !success, !isPiPActive {
            exclusivePlayer = nil
        }
        let waiter = startWaiter
        startWaiter = nil
        waiter?(success)
    }

    private func attachLayerToWindowIfNeeded() {
        guard let layer = playerLayer, let window = Self.keyWindow else { return }
        layer.videoGravity = .resizeAspect
        layer.frame = window.bounds
        layer.isHidden = false
        if layer.superlayer == nil {
            window.layer.insertSublayer(layer, at: 0)
        }
    }

    /// 🔥 THERMONUCLEAR: Start PiP with <50ms target
    func startPiP() {
        guard let pipController = pipController else {
            return  // 🔥 PERF: Silent fail
        }
        
        // 🔥 PERF: Fast path check using cached state
        guard !pipController.isPictureInPictureActive else {
            return  // Already active
        }
        
        // 🔥 PERF: Immediate start if possible
        if isPiPPossible {
            pipController.startPictureInPicture()
            print("⚡ [NativePiP] Started PiP INSTANTLY")
            return
        }
        
        // 🔥 PERF: Aggressive retry with shorter delay (100ms instead of 500ms)
        retryTask?.cancel()
        retryTask = Task { @MainActor in
            // 🔥 PERF: Try every 100ms up to 1 second
            for _ in 0..<10 {
                try? await Task.sleep(nanoseconds: 100_000_000)  // 0.1 seconds
                
                guard !Task.isCancelled else { return }
                
                if pipController.isPictureInPicturePossible {
                    pipController.startPictureInPicture()
                    print("✅ [NativePiP] Started PiP after retry")
                    return
                }
            }
            print("⚠️ [NativePiP] PiP not possible after retries")
        }
    }
    
    /// 🔥 THERMONUCLEAR: Stop PiP instantly
    func stopPiP() {
        retryTask?.cancel()
        
        guard let pipController = pipController,
              pipController.isPictureInPictureActive else {
            return  // 🔥 PERF: Silent fail
        }
        
        pipController.stopPictureInPicture()
    }
    
    /// 🔥 PERF: Fast check using cached state
    var isActive: Bool {
        pipController?.isPictureInPictureActive ?? false
    }
    
    /// 🔥 PERF: Check if PiP can start immediately
    var canStartImmediately: Bool {
        isPiPPossible && !(pipController?.isPictureInPictureActive ?? true)
    }
    
    /// Cleanup
    func cleanup() {
        retryTask?.cancel()
        retryTask = nil
        finishStart(false)
        stopPiP()
        pipPossibleObservation?.invalidate()
        pipPossibleObservation = nil
        pipController = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        lastPlayer = nil
        exclusivePlayer = nil
        isPiPPossible = false
        isRestoringInterface = false
    }

    /// The app's foreground key window — needed to host the PiP source layer in
    /// the live view hierarchy so `isPictureInPicturePossible` can become true.
    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }
}

// MARK: - AVPictureInPictureControllerDelegate (THERMONUCLEAR OPTIMIZED)
extension NativePiPController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.isPiPActive = true
        }
    }
    
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.isPiPActive = true
            self?.finishStart(true)
            print("✅ [NativePiP] PiP STARTED")
        }
    }
    
    nonisolated func pictureInPictureControllerWillStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        // 🔥 PERF: No-op for will stop (state change happens in didStop)
    }
    
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPiPActive = false
            self.finishStart(false)
            if self.isRestoringInterface {
                self.isRestoringInterface = false
                print("✅ [NativePiP] PiP stopped to restore the video")
                return
            }
            self.exclusivePlayer = nil
            GlobalVideoPlayerManager.shared.systemPictureInPictureDidClose()
            print("✅ [NativePiP] PiP STOPPED")
        }
    }
    
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            self?.isPiPActive = false
            self?.exclusivePlayer = nil
            self?.finishStart(false)
            print("❌ [NativePiP] Failed: \(error.localizedDescription)")
        }
    }
    
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        // 🔥 THERMONUCLEAR: Instant UI restore without delay
        Task { @MainActor [weak self] in
            self?.isRestoringInterface = true
            self?.isPiPActive = false
            
            // 🔥 PERF: Post notification immediately
            NotificationCenter.default.post(
                name: NSNotification.Name("ExpandFromNativePiP"),
                object: nil
            )
            
            // 🔥 PERF: Complete immediately - no artificial delay
            completionHandler(true)
            print("⚡ [NativePiP] UI restored INSTANTLY")
        }
    }
}

