import Foundation

// MARK: - Related title resolution (local catalog + TMDB similar)
enum MovieRelatedEngine {

    @MainActor
    static func related(to movie: FreeMovie, limit: Int = 12) async -> [FreeMovie] {
        if movie.id.hasPrefix("ia-pd-") {
            let catalog = MovieCatalogStore.shared.publicDomainFilms
            let sameDirector = catalog.filter { candidate in
                candidate.id != movie.id
                    && !movie.director.isEmpty
                    && candidate.director.caseInsensitiveCompare(movie.director) == .orderedSame
            }
            let byGenre = genreMatches(for: movie, in: catalog, limit: limit)
            return MovieCatalogRanking.deduped(sameDirector + byGenre)
                .filter { $0.id != movie.id }
                .prefix(limit)
                .map { $0 }
        }

        let catalog = MovieCatalogStore.shared.browseCatalog
        var results: [FreeMovie] = []

        if let tmdbID = movie.tmdbNumericID,
           !AppSecrets.tmdbAPIKey.isEmpty {
            if let similar = try? await TMDBService.shared.fetchSimilarMovies(movieID: tmdbID, limit: limit) {
                results.append(contentsOf: similar)
            }
        }

        results.append(contentsOf: genreMatches(for: movie, in: catalog, limit: limit))
        return MovieCatalogRanking.deduped(results)
            .filter { $0.id != movie.id }
            .prefix(limit)
            .map { $0 }
    }

    private static func genreMatches(for movie: FreeMovie, in catalog: [FreeMovie], limit: Int) -> [FreeMovie] {
        let currentGenres = Set(movie.genre)
        guard !currentGenres.isEmpty else { return [] }

        return catalog
            .compactMap { candidate -> (FreeMovie, Int)? in
                guard candidate.id != movie.id else { return nil }
                let shared = currentGenres.intersection(Set(candidate.genre)).count
                guard shared > 0 else { return nil }
                return (candidate, shared)
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return MovieCatalogRanking.discoveryScore(for: lhs.0) > MovieCatalogRanking.discoveryScore(for: rhs.0)
            }
            .prefix(limit)
            .map(\.0)
    }
}