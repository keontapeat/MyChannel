import Foundation

/// YouTube embed identity for WKWebView (Required Minimum Functionality / error 152–4).
enum YouTubeEmbedConfiguration {
    /// HTTPS origin derived from the app bundle id — used as `baseURL` + `Referer`.
    static var embedderOrigin: String {
        let bundle = (Bundle.main.bundleIdentifier ?? "com.keontapeat.MyChannelApp")
            .lowercased()
        return "https://\(bundle)"
    }

    static var embedderBaseURL: URL {
        URL(string: embedderOrigin + "/")!
    }

    static func embedURL(
        videoID: String,
        autoplay: Bool,
        startTime: Int,
        muted: Bool,
        showControls: Bool,
        loops: Bool
    ) -> URL {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "playsinline", value: "1"),
            URLQueryItem(name: "autoplay", value: autoplay ? "1" : "0"),
            URLQueryItem(name: "controls", value: showControls ? "1" : "0"),
            URLQueryItem(name: "modestbranding", value: "1"),
            URLQueryItem(name: "rel", value: "0"),
            URLQueryItem(name: "fs", value: "0"),
            URLQueryItem(name: "enablejsapi", value: "1"),
            URLQueryItem(name: "origin", value: embedderOrigin),
            URLQueryItem(name: "mute", value: muted ? "1" : "0")
        ]
        if startTime > 0 {
            items.append(URLQueryItem(name: "start", value: "\(startTime)"))
        }
        if loops {
            items.append(URLQueryItem(name: "loop", value: "1"))
            items.append(URLQueryItem(name: "playlist", value: videoID))
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube.com"
        components.path = "/embed/\(videoID)"
        components.queryItems = items
        return components.url!
    }

    static func loadRequest(for embedURL: URL) -> URLRequest {
        var request = URLRequest(url: embedURL)
        request.setValue(embedderOrigin, forHTTPHeaderField: "Referer")
        return request
    }
}