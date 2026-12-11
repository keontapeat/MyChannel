import SwiftUI
import WebKit
import AVFoundation

struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    var autoplay: Bool = true
    var startTime: Int = 0
    var muted: Bool = false
    var showControls: Bool = true
    /// Muted hero previews on movie detail; off for fullscreen trailers.
    var loopsVideo: Bool = false
    /// Direct `/embed` load fixes YouTube 152 (missing app Referer) on WKWebView.
    var preferDirectEmbed: Bool = true
    /// Fired when YouTube's IFrame player reports it cannot play the video
    /// (e.g. embedding disabled, removed, or region/age restricted). The `Int`
    /// is the raw IFrame API error code: 2 (bad param), 5 (HTML5 error),
    /// 100 (not found/private), 101 & 150 (embedding disabled by owner).
    /// Callers use this to show a graceful fallback instead of YouTube's own
    /// "This video is unavailable. Error code: 152-4" error screen.
    var onError: ((Int) -> Void)? = nil
    /// 🔒 PERMANENT THUMBNAIL FIX: WKWebView manages its own CALayer tree outside
    /// SwiftUI's normal render pipeline, so a parent `.clipShape(RoundedRectangle)`
    /// does NOT reliably mask its corners (it can visibly bulge square during
    /// scrolling/compositing). Rounding the UIKit layer itself is the only fix
    /// that always holds — never remove this in favor of a SwiftUI-only clipShape.
    var cornerRadius: CGFloat = 0

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "ytHandler")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.backgroundColor = .black
        webView.isOpaque = false
        webView.scrollView.isScrollEnabled = false
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        applyCornerRadius(to: webView)

        context.coordinator.webView = webView
        context.coordinator.loadIfNeeded(
            for: videoID,
            autoplay: autoplay,
            startTime: startTime,
            muted: muted,
            showControls: showControls,
            loopsVideo: loopsVideo,
            preferDirectEmbed: preferDirectEmbed
        )
        return webView
    }

    private func applyCornerRadius(to webView: WKWebView) {
        guard cornerRadius > 0 else { return }
        webView.layer.cornerRadius = cornerRadius
        webView.layer.masksToBounds = true
        webView.clipsToBounds = true
        // The internal scroll view's content layer can also escape the mask.
        webView.scrollView.layer.cornerRadius = cornerRadius
        webView.scrollView.layer.masksToBounds = true
        webView.scrollView.clipsToBounds = true
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        // Break the WKUserContentController -> Coordinator strong reference so
        // the coordinator (and its notification observer) can deallocate cleanly.
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "ytHandler")
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        applyCornerRadius(to: webView)

        if context.coordinator.loadedVideoID != videoID {
            context.coordinator.loadIfNeeded(
                for: videoID,
                autoplay: autoplay,
                startTime: startTime,
                muted: muted,
                showControls: showControls,
                loopsVideo: loopsVideo,
                preferDirectEmbed: preferDirectEmbed
            )
            return
        }

        // Keep player state in sync without reloads
        let js = """
        (function(){
            if (window.player && window.player.getPlayerState) {
                \(muted ? "try{player.mute();}catch(e){}" : "try{player.unMute();}catch(e){}")
                \(autoplay ? "try{player.playVideo();}catch(e){}" : "try{player.pauseVideo();}catch(e){}")
            }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: YouTubePlayerView
        weak var webView: WKWebView?
        var loadedVideoID: String?
        private var pauseFlicksObserver: NSObjectProtocol?

        init(_ parent: YouTubePlayerView) {
            self.parent = parent
            super.init()
            pauseFlicksObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name("PauseFlicksPlayback"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.pausePlayback()
            }
        }

        deinit {
            if let o = pauseFlicksObserver {
                NotificationCenter.default.removeObserver(o)
            }
        }

        private func pausePlayback() {
            let js = "try { if (window.player && player.pauseVideo) { player.pauseVideo(); player.mute(); } } catch(e) {}"
            webView?.evaluateJavaScript(js, completionHandler: nil)
        }

        // MARK: WKScriptMessageHandler
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "ytHandler",
                  let body = message.body as? [String: Any],
                  let event = body["event"] as? String else { return }
            if event == "error" {
                // e.data arrives as a JS number -> NSNumber; default to -1 if absent.
                let code = (body["code"] as? NSNumber)?.intValue ?? -1
                let handler = parent.onError
                DispatchQueue.main.async { handler?(code) }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let host = url.host?.lowercased() ?? ""
            // Keep playback inside the app — don't hand off to Safari or the YouTube app.
            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                return
            }
            if host.contains("youtube.com") || host.contains("youtube-nocookie.com") {
                if url.path.hasPrefix("/watch") && navigationAction.navigationType == .linkActivated {
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            if host == "itunes.apple.com" || host.contains("apps.apple.com") {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Ensure autoplay/mute applied when load completes
            let js = """
            (function(){
                if (window.player && window.player.getPlayerState) {
                    \(parent.muted ? "try{player.mute();}catch(e){}" : "try{player.unMute();}catch(e){}")
                    \(parent.autoplay ? "try{player.playVideo();}catch(e){}" : "")
                }
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func loadIfNeeded(
            for videoID: String,
            autoplay: Bool,
            startTime: Int,
            muted: Bool,
            showControls: Bool,
            loopsVideo: Bool,
            preferDirectEmbed: Bool
        ) {
            guard let webView else { return }
            loadedVideoID = videoID

            ensureAudioSessionIfNeeded(autoplay: autoplay, muted: muted, showControls: showControls)

            let origin = YouTubeEmbedConfiguration.embedderOrigin
            let start = max(0, startTime)

            if preferDirectEmbed {
                let embedURL = YouTubeEmbedConfiguration.embedURL(
                    videoID: videoID,
                    autoplay: autoplay,
                    startTime: start,
                    muted: muted || (autoplay && !showControls),
                    showControls: showControls,
                    loops: loopsVideo
                )
                webView.load(YouTubeEmbedConfiguration.loadRequest(for: embedURL))
                return
            }

            // IFrame API path — hero loops and JS-driven mute/unmute.
            let controls = showControls ? 1 : 0
            let loop = loopsVideo ? 1 : 0
            let playsinline = 1
            let fs = 0
            let modest = 1
            let rel = 0
            let auto = autoplay ? 1 : 0
            let initialMuteJS = muted ? "try{player.mute();}catch(e){}" : "try{player.unMute();}catch(e){}"
            let initialPlayJS = autoplay ? "try{player.playVideo();}catch(e){}" : ""
            let playlistLine = loopsVideo ? "'playlist': '\(videoID)'," : ""

            let html = """
            <!DOCTYPE html>
            <html>
            <head>
              <meta name="viewport" content="initial-scale=1, maximum-scale=1, user-scalable=no, width=device-width">
              <meta name="referrer" content="strict-origin-when-cross-origin">
              <style>
                html, body { margin:0; padding:0; background-color:#000; height:100%; overflow:hidden; }
                #player { position:absolute; top:0; left:0; width:100%; height:100%; }
              </style>
            </head>
            <body>
              <div id="player"></div>
              <script>
                var tag = document.createElement('script');
                tag.src = "https://www.youtube.com/iframe_api";
                var firstScriptTag = document.getElementsByTagName('script')[0];
                firstScriptTag.parentNode.insertBefore(tag, firstScriptTag);
                var player;
                function onYouTubeIframeAPIReady() {
                  player = new YT.Player('player', {
                    height: '100%',
                    width: '100%',
                    videoId: '\(videoID)',
                    playerVars: {
                      'playsinline': \(playsinline),
                      'autoplay': \(auto),
                      'controls': \(controls),
                      'rel': \(rel),
                      'fs': \(fs),
                      'modestbranding': \(modest),
                      'color': 'white',
                      'loop': \(loop),
                      \(playlistLine)
                      'start': \(start),
                      'origin': '\(origin)',
                      'enablejsapi': 1
                    },
                    events: {
                      'onReady': onPlayerReady,
                      'onError': onPlayerError
                    }
                  });
                }
                function onPlayerReady(event) {
                  \(initialMuteJS)
                  \(initialPlayJS)
                }
                function onPlayerError(event) {
                  try {
                    window.webkit.messageHandlers.ytHandler.postMessage({
                      event: 'error',
                      code: event.data
                    });
                  } catch (e) {}
                }
              </script>
            </body>
            </html>
            """

            webView.loadHTMLString(html, baseURL: YouTubeEmbedConfiguration.embedderBaseURL)
        }

        private func ensureAudioSessionIfNeeded(autoplay: Bool, muted: Bool, showControls: Bool) {
            // Only try to start audio session for cases that might need it (e.g. trailer with controls)
            guard autoplay, showControls, !muted else { return }
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                print("AudioSession activation failed: \(error)")
            }
        }
    }
}

#Preview("YouTubePlayerView - Trailer (Autoplay with Audio)") {
    YouTubePlayerView(videoID: "dQw4w9WgXcQ", autoplay: true, startTime: 0, muted: false, showControls: true)
        .frame(height: 260)
        .background(Color.black)
        .preferredColorScheme(.dark)
}

#Preview("YouTubePlayerView - Shorts (Muted Autoplay)") {
    YouTubePlayerView(videoID: "dQw4w9WgXcQ", autoplay: true, startTime: 0, muted: true, showControls: false)
        .frame(height: 260)
        .background(Color.black)
        .preferredColorScheme(.dark)
}