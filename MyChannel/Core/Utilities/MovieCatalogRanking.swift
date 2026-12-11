import Foundation

// MARK: - Movie discovery ordering (Home + Movies hub)
/// Single source of truth for pinning, deduping, and ranking movie titles so
/// modern blockbusters surface ahead of Archive.org classics.
enum MovieCatalogRanking {

    /// First tiles on the Home "Movies" row — modern hits before catalog tail.
    static let homePinnedMovieIDs: [String] = [
        "yt-oppenheimer-2023",
        "yt-barbie-2023",
        "yt-top-gun-maverick-2022",
        "yt-avatar-way-of-water-2022",
        "yt-the-batman-2022",
        "yt-spider-man-no-way-home-2021",
        "yt-dune-2021",
        "yt-john-wick-4-2023",
        "yt-avengers-endgame-2019",
        "yt-inception-2010",
        "yt-interstellar-2014",
        "yt-joker-2019",
        "yt-obsession-2025",
        "yt-jeepers-creepers-2-2003",
        "yt-dead-silence-2007"
    ]

    static func referenceYear() -> Int {
        Calendar.current.component(.year, from: Date())
    }

    /// Higher = more likely to appear in hero / trending rows.
    static func discoveryScore(for movie: FreeMovie, referenceYear: Int? = nil) -> Double {
        let ref = referenceYear ?? Self.referenceYear()
        var score: Double = 0

        if movie.year > 0 {
            let age = ref - movie.year
            switch age {
            case ..<0: score += 45
            case 0...2: score += 50
            case 3...5: score += 40
            case 6...10: score += 28
            case 11...20: score += 15
            default: score += 5
            }
        }

        score += min(movie.imdbRating * 3.0, 30)

        if movie.isApprovalSafePreview { score += 12 }
        if movie.id.hasPrefix("tmdb-") { score += 8 }
        if !(movie.trailerURL?.isEmpty ?? true) { score += 4 }

        return score
    }

    static func deduped(_ movies: [FreeMovie]) -> [FreeMovie] {
        var seen = Set<String>()
        return movies.filter { movie in
            let key = "\(movie.id)|\(movie.title.lowercased())"
            guard movie.isAvailable, !movie.streamURL.isEmpty, !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    static func sortedForDiscovery(_ movies: [FreeMovie]) -> [FreeMovie] {
        let ref = referenceYear()
        return deduped(movies).sorted { lhs, rhs in
            let ls = discoveryScore(for: lhs, referenceYear: ref)
            let rs = discoveryScore(for: rhs, referenceYear: ref)
            if ls != rs { return ls > rs }
            if lhs.year != rhs.year { return lhs.year > rhs.year }
            return lhs.imdbRating > rhs.imdbRating
        }
    }

    /// Curated yt-* blockbusters with pins first (App Review safe trailers).
    static func orderedApprovalSafeBlockbusters() -> [FreeMovie] {
        let catalog = FreeMovie.approvalSafeBlockbusters
        var ordered: [FreeMovie] = []
        for pin in homePinnedMovieIDs {
            if let match = catalog.first(where: { $0.id == pin }) {
                ordered.append(match)
            }
        }
        let pinned = Set(homePinnedMovieIDs)
        let tail = catalog
            .filter { !pinned.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.year != rhs.year { return lhs.year > rhs.year }
                return lhs.imdbRating > rhs.imdbRating
            }
        ordered.append(contentsOf: tail)
        return deduped(ordered)
    }

    static func homeSpotlightCatalog() -> [FreeMovie] {
        orderedApprovalSafeBlockbusters()
    }

    /// Remote TMDB / Cloud Run titles first, then blockbusters, then archive library.
    static func mergeMoviesHubCatalog(remote: [FreeMovie], bundledSamples: [FreeMovie]) -> [FreeMovie] {
        let blockbusters = orderedApprovalSafeBlockbusters()
        let blockbusterIDs = Set(blockbusters.map(\.id))
        let archiveTail = bundledSamples.filter { !blockbusterIDs.contains($0.id) && !$0.isApprovalSafePreview }
        let sortedRemote = sortedForDiscovery(remote)
        let sortedArchive = sortedForDiscovery(archiveTail)
        return deduped(sortedRemote + blockbusters + sortedArchive)
    }

    static func pinnedMovies(from catalog: [FreeMovie]) -> [FreeMovie] {
        homePinnedMovieIDs.compactMap { id in
            catalog.first { $0.id == id }
        }
    }
}