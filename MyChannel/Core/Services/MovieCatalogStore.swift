import Foundation
import Combine

// MARK: - Shared merged catalog (Movies hub + detail related rows)
@MainActor
final class MovieCatalogStore: ObservableObject {
    static let shared = MovieCatalogStore()

    @Published private(set) var mergedCatalog: [FreeMovie] = FreeMovie.sampleMovies
    /// Playable public-domain features. Separate from the trailer catalog.
    @Published private(set) var publicDomainFilms: [FreeMovie] = ArchivePublicDomainService.cachedFilms()

    private init() {
        refresh(remote: [])
    }

    func replacePublicDomain(_ movies: [FreeMovie]) {
        guard !movies.isEmpty else { return }
        publicDomainFilms = movies
    }

    func refresh(remote: [FreeMovie]) {
        mergedCatalog = MovieCatalogRanking.mergeMoviesHubCatalog(
            remote: remote,
            bundledSamples: FreeMovie.sampleMovies
        )
    }

    /// Titles eligible for "More Like This" and genre-aware recommendations.
    var browseCatalog: [FreeMovie] {
        if AppConfig.Features.enableThirdPartyCatalog {
            return mergedCatalog
        }
        return MovieCatalogRanking.orderedApprovalSafeBlockbusters()
    }
}