import Foundation

// MARK: - TMDB Service
// Uses TMDB for discovery and watch-provider availability. Requires TMDB_API_KEY in environment.
// Note: TMDB does not provide direct stream URLs. We surface provider deep links for external playback.
final class TMDBService {
    // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
    static let shared = TMDBService()
    private init() {}

    private struct Config {
        static var apiKey: String { AppSecrets.tmdbAPIKey }
        static let base = URL(string: "https://api.themoviedb.org/3")!
        static let imageBase = "https://image.tmdb.org/t/p"
    }

    struct TMDBMovie: Decodable {
        let id: Int
        let title: String?
        let name: String?
        let overview: String?
        let release_date: String?
        let poster_path: String?
        let backdrop_path: String?
        let original_language: String?
        let vote_average: Double?
    }

    struct DiscoverResponse: Decodable { let results: [TMDBMovie] }

    struct ProvidersResponse: Decodable {
        let results: [String: CountryAvailability]
        struct CountryAvailability: Decodable {
            let link: String?
            let flatrate: [Provider]?
            let free: [Provider]?
            let ads: [Provider]?
        }
        struct Provider: Decodable { let provider_id: Int; let provider_name: String }
    }

    struct MovieDetails: Decodable { let runtime: Int?; let genres: [Genre]?; struct Genre: Decodable { let name: String } }
    struct CreditsResponse: Decodable {
        let cast: [CastMember]?
        let crew: [CrewMember]?
        struct CastMember: Decodable { let name: String?; let order: Int? }
        struct CrewMember: Decodable { let name: String?; let job: String? }
    }
    struct SearchResponse: Decodable { let results: [TMDBMovie] }
    struct VideosResponse: Decodable { let results: [Video]; struct Video: Decodable { let key: String; let name: String?; let site: String; let type: String; let official: Bool? } }

    // Common US free providers worth surfacing
    private let preferredFreeProviders: Set<String> = [
        "Tubi", "The Roku Channel", "Freevee", "Pluto TV", "Plex", "Crackle", "Peacock", "Peacock Premium"
    ]

    private func makeRequest(path: String, query: [URLQueryItem]) throws -> URLRequest {
        guard !Config.apiKey.isEmpty else { throw URLError(.userAuthenticationRequired) }
        var comps = URLComponents(url: Config.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        comps.queryItems = ([URLQueryItem(name: "api_key", value: Config.apiKey)] + query)
        let url = comps.url!
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        return req
    }

    // Fetch popular/recent movies, then filter by US free/ads providers
    func fetchFreeWithAdsMoviesUS(page: Int = 1, limit: Int = 20) async throws -> [FreeMovie] {
        // Use discover to prefer newer/popular titles
        let discoverReq = try makeRequest(
            path: "discover/movie",
            query: [
                URLQueryItem(name: "sort_by", value: "popularity.desc"),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "with_release_type", value: "3|2|4|5"), // theatrical/digital/physical/TV
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: discoverReq.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let discover = try JSONDecoder().decode(DiscoverResponse.self, from: data)

        var results: [FreeMovie] = []
        for movie in discover.results.prefix(limit) {
            let providerInfo = try await providersFor(movieID: movie.id)
            guard let us = providerInfo.results["US"] else { continue }

            // merge free and ads buckets and filter to preferred providers
            let candidates = (us.free ?? []) + (us.ads ?? []) + (us.flatrate ?? [])
            let match = candidates.first { preferredFreeProviders.contains($0.provider_name) }
            guard let provider = match else { continue }

            // fetch details for runtime and genres (optional)
            let details = try await detailsFor(movieID: movie.id)
            let runtime = details?.runtime ?? 0
            let genres: [FreeMovie.MovieGenre] = details?.genres?.compactMap { genre in
                FreeMovie.MovieGenre(rawValue: genre.name.lowercased())
            } ?? []

            // Build FreeMovie. streamURL will use TMDB provider page link (external), not a direct mp4/hls.
            let title = movie.title ?? movie.name ?? ""
            let posterURL = movie.poster_path.map { "\(Config.imageBase)/w500\($0)" } ?? ""
            let backdropURL = movie.backdrop_path.map { "\(Config.imageBase)/w1280\($0)" }
            let overview = movie.overview ?? ""
            let releaseDate = movie.release_date ?? ""
            let year = Int(releaseDate.prefix(4)) ?? 0
            // Prefer modern titles only
            if year > 0 && year < 2012 { continue }
            let language = movie.original_language?.uppercased() ?? ""
            let imdbRating = (movie.vote_average ?? 0)

            let fm = FreeMovie(
                id: "tmdb-\(movie.id)",
                title: title,
                posterURL: posterURL,
                backdropURL: backdropURL,
                overview: overview,
                releaseDate: releaseDate,
                runtime: runtime,
                genre: genres,
                rating: "PG-13",
                imdbRating: imdbRating,
                streamingSource: mapProviderNameToSource(provider.provider_name),
                streamURL: us.link ?? "https://www.themoviedb.org/movie/\(movie.id)",
                trailerURL: nil,
                cast: [],
                director: "",
                year: year,
                language: language,
                country: "US",
                isAvailable: true
            )
            results.append(fm)
        }
        return results
    }

    // Fetch popular blockbusters and attach their official YouTube trailers. No provider filtering; intended for trailer playback only.
    func fetchPopularWithTrailersUS(page: Int = 1, limit: Int = 30) async throws -> [FreeMovie] {
        let discoverReq = try makeRequest(
            path: "discover/movie",
            query: [
                URLQueryItem(name: "sort_by", value: "popularity.desc"),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "with_release_type", value: "3|2|4|5"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: discoverReq.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let discover = try JSONDecoder().decode(DiscoverResponse.self, from: data)

        var results: [FreeMovie] = []
        for movie in discover.results.prefix(limit) {
            // details (optional)
            let details = try await detailsFor(movieID: movie.id)
            let runtime = details?.runtime ?? 0
            let genres: [FreeMovie.MovieGenre] = details?.genres?.compactMap { genre in
                FreeMovie.MovieGenre(rawValue: genre.name.lowercased())
            } ?? []

            let title = movie.title ?? movie.name ?? ""
            let posterURL = movie.poster_path.map { "\(Config.imageBase)/w500\($0)" } ?? ""
            let backdropURL = movie.backdrop_path.map { "\(Config.imageBase)/w1280\($0)" }
            let overview = movie.overview ?? ""
            let releaseDate = movie.release_date ?? ""
            let year = Int(releaseDate.prefix(4)) ?? 0
            let language = movie.original_language?.uppercased() ?? ""
            let imdbRating = (movie.vote_average ?? 0)

            // Trailer lookup
            let youTubeTrailer = try await officialYouTubeTrailerKey(movieID: movie.id)
            let trailerURL = youTubeTrailer.map { "https://www.youtube.com/watch?v=\($0)" }

            let fm = FreeMovie(
                id: "tmdb-\(movie.id)",
                title: title,
                posterURL: posterURL,
                backdropURL: backdropURL,
                overview: overview,
                releaseDate: releaseDate,
                runtime: runtime,
                genre: genres,
                rating: "PG-13",
                imdbRating: imdbRating,
                streamingSource: .youtube,
                streamURL: trailerURL ?? "https://www.themoviedb.org/movie/\(movie.id)",
                trailerURL: trailerURL,
                cast: [],
                director: "",
                year: year,
                language: language,
                country: "US",
                isAvailable: true
            )
            results.append(fm)
        }
        return results
    }

    /// Search movies by title (US, no adult).
    func searchMoviesUS(query: String, limit: Int = 20) async throws -> [FreeMovie] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let req = try makeRequest(
            path: "search/movie",
            query: [
                URLQueryItem(name: "query", value: trimmed),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return try await mapMovies(Array(response.results.prefix(limit)), attachTrailers: true)
    }

    /// Similar titles for detail-page "More Like This".
    func fetchSimilarMovies(movieID: Int, limit: Int = 12) async throws -> [FreeMovie] {
        let req = try makeRequest(
            path: "movie/\(movieID)/similar",
            query: [URLQueryItem(name: "page", value: "1")]
        )
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let response = try JSONDecoder().decode(DiscoverResponse.self, from: data)
        return try await mapMovies(Array(response.results.prefix(limit)), attachTrailers: true)
    }

    /// Hydrate cast / director / runtime when the catalog row is sparse.
    func enrichMovieMetadata(_ movie: FreeMovie) async -> FreeMovie? {
        guard let tmdbID = movie.tmdbNumericID else { return nil }
        let needsCast = movie.cast.isEmpty
        let needsDirector = movie.director.isEmpty
        let needsRuntime = movie.runtime == 0
        let needsGenre = movie.genre.isEmpty
        guard needsCast || needsDirector || needsRuntime || needsGenre else { return nil }

        let detail = try? await detailsFor(movieID: tmdbID)
        let credit = (try? await fetchCredits(movieID: tmdbID)) ?? (cast: [String](), director: "")

        var trailer: String? = nil
        if (movie.trailerURL?.isEmpty ?? true),
           let key = try? await officialYouTubeTrailerKey(movieID: tmdbID) {
            trailer = "https://www.youtube.com/watch?v=\(key)"
        }

        let genres: [FreeMovie.MovieGenre] = detail?.genres?.compactMap { genre in
            FreeMovie.MovieGenre(rawValue: genre.name.lowercased())
        } ?? []

        return movie.withMetadata(
            cast: needsCast ? credit.cast : nil,
            director: needsDirector ? credit.director : nil,
            runtime: needsRuntime ? detail?.runtime : nil,
            genre: needsGenre ? genres : nil,
            trailerURL: trailer
        )
    }

    func fetchCredits(movieID: Int) async throws -> (cast: [String], director: String) {
        let req = try makeRequest(path: "movie/\(movieID)/credits", query: [])
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let credits = try JSONDecoder().decode(CreditsResponse.self, from: data)
        let cast = (credits.cast ?? [])
            .sorted { ($0.order ?? 99) < ($1.order ?? 99) }
            .compactMap { $0.name }
            .prefix(12)
            .map { $0 }
        let director = credits.crew?
            .first { ($0.job ?? "").lowercased() == "director" }?
            .name ?? ""
        return (Array(cast), director)
    }

    /// Trending movies (day window) with official YouTube trailers when available.
    func fetchTrendingMoviesWithTrailersUS(limit: Int = 20) async throws -> [FreeMovie] {
        let req = try makeRequest(
            path: "trending/movie/day",
            query: [URLQueryItem(name: "page", value: "1")]
        )
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        let discover = try JSONDecoder().decode(DiscoverResponse.self, from: data)

        var results: [FreeMovie] = []
        for movie in discover.results.prefix(limit) {
            let details = try await detailsFor(movieID: movie.id)
            let runtime = details?.runtime ?? 0
            let genres: [FreeMovie.MovieGenre] = details?.genres?.compactMap { genre in
                FreeMovie.MovieGenre(rawValue: genre.name.lowercased())
            } ?? []

            let title = movie.title ?? movie.name ?? ""
            let posterURL = movie.poster_path.map { "\(Config.imageBase)/w500\($0)" } ?? ""
            let backdropURL = movie.backdrop_path.map { "\(Config.imageBase)/w1280\($0)" }
            let overview = movie.overview ?? ""
            let releaseDate = movie.release_date ?? ""
            let year = Int(releaseDate.prefix(4)) ?? 0
            let language = movie.original_language?.uppercased() ?? ""
            let imdbRating = movie.vote_average ?? 0

            let youTubeTrailer = try await officialYouTubeTrailerKey(movieID: movie.id)
            let trailerURL = youTubeTrailer.map { "https://www.youtube.com/watch?v=\($0)" }

            let fm = FreeMovie(
                id: "tmdb-\(movie.id)",
                title: title,
                posterURL: posterURL,
                backdropURL: backdropURL,
                overview: overview,
                releaseDate: releaseDate,
                runtime: runtime,
                genre: genres,
                rating: "PG-13",
                imdbRating: imdbRating,
                streamingSource: .youtube,
                streamURL: trailerURL ?? "https://www.themoviedb.org/movie/\(movie.id)",
                trailerURL: trailerURL,
                cast: [],
                director: "",
                year: year,
                language: language,
                country: "US",
                isAvailable: true
            )
            results.append(fm)
        }
        return results
    }

    private func providersFor(movieID: Int) async throws -> ProvidersResponse {
        let req = try makeRequest(path: "movie/\(movieID)/watch/providers", query: [])
        // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        return try JSONDecoder().decode(ProvidersResponse.self, from: data)
    }

    private func detailsFor(movieID: Int) async throws -> MovieDetails? {
        let req = try makeRequest(path: "movie/\(movieID)", query: [])
        // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        return try? JSONDecoder().decode(MovieDetails.self, from: data)
    }

    private func videosFor(movieID: Int) async throws -> VideosResponse {
        let req = try makeRequest(path: "movie/\(movieID)/videos", query: [])
        // ⚡ PERFORMANCE: Use NetworkOptimizer for caching and deduplication
        let data = try await NetworkOptimizer.shared.optimizedRequest(
            for: req.url!,
            priority: .normal,
            cachePolicy: .returnCacheDataElseLoad
        )
        return try JSONDecoder().decode(VideosResponse.self, from: data)
    }

    private func officialYouTubeTrailerKey(movieID: Int) async throws -> String? {
        let vids = try await videosFor(movieID: movieID).results
        // Prefer official trailer on YouTube
        if let o = vids.first(where: { ($0.official ?? false) && $0.site.lowercased() == "youtube" && $0.type.lowercased() == "trailer" }) {
            return o.key
        }
        // Fallback to any YouTube trailer
        if let y = vids.first(where: { $0.site.lowercased() == "youtube" && $0.type.lowercased() == "trailer" }) {
            return y.key
        }
        return nil
    }

    // MARK: - People (cast headshots)
    struct PersonSearchResponse: Decodable {
        let results: [Person]
        struct Person: Decodable {
            let profile_path: String?
            let popularity: Double?
        }
    }

    /// Resolves an actor name to a TMDB profile image URL string, or nil when the
    /// key is missing / no headshot exists. Picks the most popular matching person.
    func personProfileURLString(name: String, size: String = "w185") async -> String? {
        guard !Config.apiKey.isEmpty else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            let req = try makeRequest(
                path: "search/person",
                query: [
                    URLQueryItem(name: "query", value: trimmed),
                    URLQueryItem(name: "include_adult", value: "false")
                ]
            )
            let data = try await NetworkOptimizer.shared.optimizedRequest(
                for: req.url!,
                priority: .normal,
                cachePolicy: .returnCacheDataElseLoad
            )
            let resp = try JSONDecoder().decode(PersonSearchResponse.self, from: data)
            let best = resp.results
                .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
                .first { $0.profile_path != nil }
            guard let path = best?.profile_path else { return nil }
            return "\(Config.imageBase)/\(size)\(path)"
        } catch {
            return nil
        }
    }

    private func mapMovies(_ items: [TMDBMovie], attachTrailers: Bool) async throws -> [FreeMovie] {
        var results: [FreeMovie] = []
        for item in items {
            let details = try await detailsFor(movieID: item.id)
            let runtime = details?.runtime ?? 0
            let genres: [FreeMovie.MovieGenre] = details?.genres?.compactMap { genre in
                FreeMovie.MovieGenre(rawValue: genre.name.lowercased())
            } ?? []
            let title = item.title ?? item.name ?? ""
            let posterURL = item.poster_path.map { "\(Config.imageBase)/w500\($0)" } ?? ""
            let backdropURL = item.backdrop_path.map { "\(Config.imageBase)/w1280\($0)" }
            let overview = item.overview ?? ""
            let releaseDate = item.release_date ?? ""
            let year = Int(releaseDate.prefix(4)) ?? 0
            let language = item.original_language?.uppercased() ?? ""
            let imdbRating = item.vote_average ?? 0

            var trailerURL: String? = nil
            if attachTrailers,
               let key = try await officialYouTubeTrailerKey(movieID: item.id) {
                trailerURL = "https://www.youtube.com/watch?v=\(key)"
            }

            results.append(
                FreeMovie(
                    id: "tmdb-\(item.id)",
                    title: title,
                    posterURL: posterURL,
                    backdropURL: backdropURL,
                    overview: overview,
                    releaseDate: releaseDate,
                    runtime: runtime,
                    genre: genres,
                    rating: "PG-13",
                    imdbRating: imdbRating,
                    streamingSource: .youtube,
                    streamURL: trailerURL ?? "https://www.themoviedb.org/movie/\(item.id)",
                    trailerURL: trailerURL,
                    cast: [],
                    director: "",
                    year: year,
                    language: language,
                    country: "US",
                    isAvailable: true
                )
            )
        }
        return results
    }

    private func mapProviderNameToSource(_ name: String) -> FreeMovie.StreamingSource {
        switch name.lowercased() {
        case let s where s.contains("tubi"): return .tubi
        case let s where s.contains("roku"): return .rokuChannel
        case let s where s.contains("plex"): return .plexFree
        case let s where s.contains("crackle"): return .crackle
        case let s where s.contains("freevee") || s.contains("imdb"): return .imdbTV
        // Fallbacks for others not modeled explicitly
        default: return .youtube
        }
    }
}
