//
//  PiPEnabledVideoPlayer.swift
//  MyChannel
//
//  🔥🔥🔥 THERMONUCLEAR PERFORMANCE: SwiftUI VideoPlayer with native iOS PiP
//  Target: ZERO-DELAY PiP setup and instant start
//

import SwiftUI
import AVKit

/// 🔥 THERMONUCLEAR: Global PiP manager with zero-delay setup
class PiPPlayerManager: NSObject, AVPictureInPictureControllerDelegate, AVPlayerViewControllerDelegate {
    static let shared = PiPPlayerManager()
    
    weak var currentPlayerViewController: AVPlayerViewController?
    var pipController: AVPictureInPictureController?
    private var pipPossibleObservation: NSKeyValueObservation?
    private var playerLayer: AVPlayerLayer?  // 🔥 PERF: Reusable layer
    private var lastPlayer: AVPlayer?  // 🔥 PERF: Track for skip redundant setup
    var isPiPPossible = false  // 🔥 PERF: Cached state (internal access for chevron check)
    private var isRestoringInterface = false
    /// While this date is in the future, a PiP stop is the app leaving, not the user closing the window.
    private var keepAliveUntil: Date?
    private var retryTask: Task<Void, Never>?  // 🔥 PERF: Cancellable retry
    private var pendingClose: Task<Void, Never>?
    var onPiPStarted: (() -> Void)?  // 🔥 Callback fired when PiP actually begins
    var onPiPFailed: (() -> Void)?   // 🔥 Callback fired when PiP fails
    
    private override init() {
        super.init()
    }
    
    private var retainedController: AVPlayerViewController?

    /// The layer already showing the video. A second layer on the same player draws the broken-video glyph.
    func onScreenPlayerLayer() -> AVPlayerLayer? {
        guard let root = currentPlayerViewController?.view else { return nil }
        return Self.findPlayerLayer(in: root)
    }

    /// Keep the player view in the window after the detail screen closes so system PiP stays alive.
    func retainVisibleControllerForSystemPiP() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.retainVisibleControllerForSystemPiP()
            }
            return
        }
        guard let controller = currentPlayerViewController ?? retainedController else { return }
        retainedController = controller
        guard let host = controller.view else { return }
        guard let window = Self.keyWindow else { return }
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        host.isUserInteractionEnabled = false
        if host.superview !== window {
            window.insertSubview(host, at: 0)
        }
        let width = max(window.bounds.width, 160)
        host.frame = CGRect(x: 0, y: 0, width: width, height: width * 9 / 16)
    }

    func releaseRetainedController() {
        retainedController?.view.removeFromSuperview()
        retainedController = nil
    }

    private static func findPlayerLayer(in view: UIView) -> AVPlayerLayer? {
        if let layer = view.layer as? AVPlayerLayer {
            return layer
        }
        if let found = findPlayerLayer(in: view.layer) {
            return found
        }
        for subview in view.subviews {
            if let found = findPlayerLayer(in: subview) {
                return found
            }
        }
        return nil
    }

    private static func findPlayerLayer(in layer: CALayer) -> AVPlayerLayer? {
        if let playerLayer = layer as? AVPlayerLayer {
            return playerLayer
        }
        for sublayer in layer.sublayers ?? [] {
            if let found = findPlayerLayer(in: sublayer) {
                return found
            }
        }
        return nil
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    /// 🔥 THERMONUCLEAR: Zero-delay PiP setup
    func setupPiP(for playerViewController: AVPlayerViewController, player: AVPlayer) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.setupPiP(for: playerViewController, player: player)
            }
            return
        }
        currentPlayerViewController = playerViewController

        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            return
        }
        guard let visibleLayer = Self.findPlayerLayer(in: playerViewController.view) else {
            return
        }
        if lastPlayer === player, pipController != nil, playerLayer === visibleLayer {
            return
        }

        lastPlayer = player
        retryTask?.cancel()
        playerLayer = visibleLayer
        if visibleLayer.player !== player {
            visibleLayer.player = player
        }

        // 🔥 PERF: Setup controller without delay
        if let controller = AVPictureInPictureController(playerLayer: visibleLayer) {
            // Clean up old observer first
            pipPossibleObservation?.invalidate()
            
            pipController = controller
            controller.delegate = self
            
            // 🔥 PERF: Immediate state sync
            isPiPPossible = controller.isPictureInPicturePossible
            
            // 🔥 PERF: KVO with cached state
            pipPossibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] controller, _ in
                Task { @MainActor [weak self] in
                    self?.isPiPPossible = controller.isPictureInPicturePossible
                }
            }
            
            print("✅ [PiPPlayerManager] Ready, possible: \(isPiPPossible)")
        }
    }
    
    /// Start native iOS PiP. onStarted fires when PiP bubble appears; onFailed fires if it can't start.
    func startPiP(onStarted: (() -> Void)? = nil, onFailed: (() -> Void)? = nil) {
        onPiPStarted = onStarted
        onPiPFailed = onFailed
        
        guard let pipController = pipController else {
            print("⚠️ [PiPPlayerManager] No pipController — PiP not set up")
            onFailed?()
            return
        }
        guard !pipController.isPictureInPictureActive else { return }
        
        if isPiPPossible {
            pipController.startPictureInPicture()
            print("⚡ [PiPPlayerManager] PiP started INSTANTLY")
            return
        }
        
        retryTask?.cancel()
        var retryCount = 0
        let maxRetries = 10
        
        func tryStart() {
            guard retryCount < maxRetries else {
                print("⚠️ [PiPPlayerManager] PiP not possible after retries")
                Task { @MainActor in onFailed?() }
                return
            }
            self.retryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self = self,
                      let controller = self.pipController,
                      !controller.isPictureInPictureActive,
                      !Task.isCancelled else { return }
                if controller.isPictureInPicturePossible {
                    controller.startPictureInPicture()
                    print("✅ [PiPPlayerManager] PiP started after \(retryCount) retries")
                } else {
                    retryCount += 1
                    tryStart()
                }
            }
        }
        tryStart()
    }

    /// Start the system Picture in Picture window from the layer the user is watching.
    /// UIKit and AVPictureInPictureController must run on the main thread. The
    /// swipe handler awaits this, and a bare `Task.sleep` resumes off main.
    func startSystemPictureInPicture(for player: AVPlayer) async -> Bool {
        var ready = await MainActor.run { prepareSystemPictureInPicture(for: player) }
        if !ready {
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 50_000_000)
                ready = await MainActor.run { prepareSystemPictureInPicture(for: player) }
                if ready { break }
            }
        }

        return await withCheckedContinuation { continuation in
            Task { @MainActor in
                guard self.pipController != nil else {
                    continuation.resume(returning: false)
                    return
                }
                if self.pipController?.isPictureInPictureActive == true {
                    continuation.resume(returning: true)
                    return
                }
                var finished = false
                let finish: (Bool) -> Void = { value in
                    guard !finished else { return }
                    finished = true
                    continuation.resume(returning: value)
                }
                self.startPiP(onStarted: { finish(true) }, onFailed: { finish(false) })
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    finish(self.pipController?.isPictureInPictureActive == true)
                }
            }
        }
    }

    @discardableResult
    private func prepareSystemPictureInPicture(for player: AVPlayer) -> Bool {
        if let controller = currentPlayerViewController {
            setupPiP(for: controller, player: player)
        }
        return pipController != nil
    }
    
    /// The expand button is about to stop Picture in Picture. Don't treat that stop as leaving the app.
    var isRestoringFullscreen: Bool { isRestoringInterface }

    func prepareForFullscreenRestore() {
        keepAliveUntil = nil
        isRestoringInterface = true
        pendingClose?.cancel()
        pendingClose = nil
    }

    func beginFullscreenRestore(completionHandler: @escaping (Bool) -> Void) {
        prepareForFullscreenRestore()
        Task { @MainActor in
            GlobalVideoPlayerManager.shared.expandPlayer()
            completionHandler(true)
        }
        print("⚡ [PiPPlayerManager] Restoring video detail")
    }

    /// Leaving the app pauses the inline player and iOS then closes Picture in Picture.
    /// Treat that stop as a handoff and bring the system window back.
    func noteLeavingApp() {
        guard pipController?.isPictureInPictureActive == true else { return }
        keepAliveUntil = Date().addingTimeInterval(2)
        if lastPlayer?.rate == 0 {
            lastPlayer?.play()
        }
    }

    /// 🔥 PERF: Stop with cleanup
    func stopPiP() {
        retryTask?.cancel()
        pipController?.stopPictureInPicture()
    }
    
    func cleanup() {
        releaseInlinePlayback()
    }

    /// Drop every inline layer on this player so the system PiP window is the only renderer.
    func releaseInlinePlayback() {
        retryTask?.cancel()
        retryTask = nil
        onPiPStarted = nil
        onPiPFailed = nil
        currentPlayerViewController?.allowsPictureInPicturePlayback = false
        currentPlayerViewController?.player = nil
        currentPlayerViewController = nil
        pipPossibleObservation?.invalidate()
        pipPossibleObservation = nil
        pipController?.delegate = nil
        pipController = nil
        playerLayer = nil
        lastPlayer = nil
        isPiPPossible = false
    }
    
    // MARK: - AVPictureInPictureControllerDelegate (THERMONUCLEAR)
    
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        print("✅ [PiPPlayerManager] PiP STARTED")
        let cb = onPiPStarted
        onPiPStarted = nil
        onPiPFailed = nil
        cb?()
    }
    
    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        let restoring = isRestoringInterface
        isRestoringInterface = false
        let keepAlive = keepAliveUntil.map { $0 > Date() } ?? false
        keepAliveUntil = nil
        let appInBackground = UIApplication.shared.applicationState == .background
        Task { @MainActor in
            if keepAlive, !restoring, appInBackground {
                self.lastPlayer?.play()
                if self.pipController?.isPictureInPictureActive != true {
                    self.pipController?.startPictureInPicture()
                }
                return
            }
            if restoring {
                self.releaseRetainedController()
                return
            }
            // The expand button stops Picture in Picture just before its restore
            // callback. Closing here drops the user on Home.
            if !appInBackground {
                self.pendingClose?.cancel()
                self.pendingClose = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard !Task.isCancelled, !self.isRestoringInterface else { return }
                    if GlobalVideoPlayerManager.shared.pictureInPictureRestoreToken != nil { return }
                    print("✅ [PiPPlayerManager] PiP STOPPED")
                    self.releaseRetainedController()
                    GlobalVideoPlayerManager.shared.systemPictureInPictureDidClose()
                }
                return
            }
            print("✅ [PiPPlayerManager] PiP STOPPED")
            self.releaseRetainedController()
            GlobalVideoPlayerManager.shared.systemPictureInPictureDidClose()
        }
    }
    
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        print("❌ [PiPPlayerManager] Failed: \(error.localizedDescription)")
        let cb = onPiPFailed
        onPiPStarted = nil
        onPiPFailed = nil
        cb?()
    }
    
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        beginFullscreenRestore(completionHandler: completionHandler)
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        beginFullscreenRestore(completionHandler: completionHandler)
    }
}

/// Keeps playback going when the system Picture in Picture window is up.
/// AVPlayerViewController pauses itself as the app leaves, which closes that window.
final class InlinePiPPlayerViewController: AVPlayerViewController {
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard PiPPlayerManager.shared.pipController?.isPictureInPictureActive == true else { return }
        player?.play()
    }
}

/// 🔥 THERMONUCLEAR: VideoPlayer with PiP and zero-delay setup
struct PiPEnabledVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer?
    
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = InlinePiPPlayerViewController()
        if let player, NativePiPController.shared.claims(player) {
            controller.player = nil
        } else {
            controller.player = player
        }
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspectFill
        controller.delegate = PiPPlayerManager.shared
        
        // 🔥 ENABLE Picture-in-Picture
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        
        // Disable auto-fullscreen
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        
        // 🔥 THERMONUCLEAR: Immediate PiP setup (no delay!)
        if let player = player, !NativePiPController.shared.claims(player) {
            PiPPlayerManager.shared.setupPiP(for: controller, player: player)
        }
        
        return controller
    }
    
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if let player, NativePiPController.shared.claims(player) {
            controller.allowsPictureInPicturePlayback = false
            if controller.player != nil {
                controller.player = nil
            }
            return
        }
        if controller.delegate !== PiPPlayerManager.shared {
            controller.delegate = PiPPlayerManager.shared
        }
        if controller.videoGravity != .resizeAspectFill {
            controller.videoGravity = .resizeAspectFill
        }
        if controller.player !== player {
            controller.player = player
        }
        if let player {
            PiPPlayerManager.shared.setupPiP(for: controller, player: player)
        }
        
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
    }
}

