import Foundation

extension Video {

    // MARK: - Thumbnail URL Sanitization

    /// Returns `true` if `url` is safe to use as a video thumbnail.
    /// Rejects local sandbox paths, picsum, pravatar, and anything that
    /// isn't a real remote image URL.
    static func isValidThumbnailURL(_ url: String) -> Bool {
        guard !url.isEmpty else { return false }
        let lower = url.lowercased()
        // Block device-local paths — they break on other devices or after reinstall
        if lower.hasPrefix("file://") { return false }
        // Block placeholder/dummy image services
        if lower.contains("picsum.photos") { return false }
        if lower.contains("pravatar.cc") { return false }
        // Must be a remote HTTPS URL
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://") else { return false }
        return true
    }

    /// Returns `url` unchanged if valid, otherwise returns `""`.
    static func sanitizedThumbnailURL(_ url: String) -> String {
        isValidThumbnailURL(url) ? url : ""
    }

    /// Bundled poster for Shot By Keonta intro — never the creator profile photo.
    static let ownerIntroThumbnailAsset = "asset://ShotByKeontaThumbnail"

    var isOwnerIntroVideo: Bool {
        id == FeaturedStore.ownerIntroVideoId
            || id == "shot_by_keonta_intro"
            || title.trimmingCharacters(in: .whitespacesAndNewlines)
                .compare("Shot By Keonta Intro", options: .caseInsensitive) == .orderedSame
    }

    /// Keeps intro artwork fixed when profile photo changes.
    func preservingOwnerIntroThumbnail() -> Video {
        guard isOwnerIntroVideo else { return self }
        var copy = self
        copy.thumbnailURL = Self.ownerIntroThumbnailAsset
        return copy
    }

    var posterCandidates: [URL] {
        var urls: [URL] = []
        var seen = Set<String>()

        func add(_ s: String) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if trimmed.lowercased().hasPrefix("asset://"), let u = URL(string: trimmed), seen.insert(trimmed).inserted {
                urls.append(u)
                return
            }
            // Remote URLs — blocks file://, picsum, pravatar, and empty strings.
            guard Video.isValidThumbnailURL(trimmed) else { return }
            if seen.insert(trimmed).inserted, let u = URL(string: trimmed) {
                urls.append(u)
            }
        }

        if isOwnerIntroVideo {
            add(Self.ownerIntroThumbnailAsset)
            return urls
        }

        // 1) Use provided thumbnail if present (picsum/pravatar filtered out above)
        add(thumbnailURL)

        // 2) Prefer YouTube covers when applicable
        if contentSource == .youtube {
            let yid = externalID.flatMap { $0.isEmpty ? nil : $0 } ?? id
            // High-to-low quality custom thumbnails
            add("https://i.ytimg.com/vi/\(yid)/maxresdefault.jpg")
            add("https://i.ytimg.com/vi/\(yid)/sddefault.jpg")
            add("https://i.ytimg.com/vi/\(yid)/hqdefault.jpg")
            add("https://img.youtube.com/vi/\(yid)/maxresdefault.jpg")
            add("https://img.youtube.com/vi/\(yid)/sddefault.jpg")
            add("https://img.youtube.com/vi/\(yid)/hqdefault.jpg")
            // Auto-generated frames — always real video content, never the silhouette placeholder.
            // Try these after hqdefault so they catch the case where hqdefault returned the
            // generic YouTube "no thumbnail" placeholder (detected and skipped by MultiSourceAsyncImage).
            add("https://i.ytimg.com/vi/\(yid)/0.jpg")
            add("https://img.youtube.com/vi/\(yid)/0.jpg")
            add("https://i.ytimg.com/vi/\(yid)/1.jpg")
            add("https://i.ytimg.com/vi/\(yid)/2.jpg")
            add("https://i.ytimg.com/vi/\(yid)/3.jpg")
            // WEBP variants
            add("https://i.ytimg.com/vi_webp/\(yid)/maxresdefault.webp")
            add("https://i.ytimg.com/vi_webp/\(yid)/sddefault.webp")
            add("https://i.ytimg.com/vi_webp/\(yid)/hqdefault.webp")
        }

        // 3) Creator profile image — last resort only (not a substitute for video thumbnails).
        //    Never for owner intro; profile updates must not change that poster.
        if !isOwnerIntroVideo {
            add(creator.profileImageURL ?? "")
        }

        return urls
    }
}
