import SwiftUI
import Foundation

// MARK: - Free Movie Model
// Free catalog: Archive.org + Pluto TV fallbacks via FreeCatalogService when TMDB
// key is empty. Pluto streams use approved CDN logos (ytimg.com) per image URL rules.
struct FreeMovie: Identifiable, Codable {
    let id: String
    let title: String
    let posterURL: String
    let backdropURL: String?
    let overview: String
    let releaseDate: String
    let runtime: Int
    let genre: [MovieGenre]
    let rating: String
    let imdbRating: Double
    let streamingSource: StreamingSource
    let streamURL: String
    let trailerURL: String?
    let cast: [String]
    let director: String
    let year: Int
    let language: String
    let country: String
    let isAvailable: Bool
    
    
    
    var formattedRuntime: String {
        let hours = runtime / 60
        let minutes = runtime % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
    
    var genreString: String {
        genre.map { $0.rawValue.capitalized }.joined(separator: ", ")
    }

    /// Studio titles shipped for App Review: posters + official YouTube trailer only.
    /// Full movie files require `AppConfig.Features.enableThirdPartyCatalog`.
    var isApprovalSafePreview: Bool {
        id.hasPrefix("yt-") && !(trailerURL?.isEmpty ?? true)
    }

    /// Parses `tmdb-12345` style ids from the catalog.
    var tmdbNumericID: Int? {
        if id.hasPrefix("tmdb-") { return Int(id.dropFirst(5)) }
        return nil
    }

    /// Patch sparse remote rows after TMDB credits / details load.
    func withMetadata(
        cast: [String]? = nil,
        director: String? = nil,
        runtime: Int? = nil,
        genre: [MovieGenre]? = nil,
        trailerURL: String? = nil
    ) -> FreeMovie {
        FreeMovie(
            id: id,
            title: title,
            posterURL: posterURL,
            backdropURL: backdropURL,
            overview: overview,
            releaseDate: releaseDate,
            runtime: runtime ?? self.runtime,
            genre: genre ?? self.genre,
            rating: rating,
            imdbRating: imdbRating,
            streamingSource: streamingSource,
            streamURL: streamURL,
            trailerURL: trailerURL ?? self.trailerURL,
            cast: cast ?? self.cast,
            director: {
                if let director, !director.isEmpty { return director }
                return self.director
            }(),
            year: year,
            language: language,
            country: country,
            isAvailable: isAvailable
        )
    }

    /// Curated blockbuster rows (Home hero, Movies hub) while licensing is pending.
    static var approvalSafeBlockbusters: [FreeMovie] {
        var seen = Set<String>()
        return sampleMovies.filter { movie in
            guard movie.isApprovalSafePreview, movie.isAvailable else { return false }
            return seen.insert(movie.id).inserted
        }
    }
}


// MARK: - Multi-source poster fallbacks
extension FreeMovie {
    /// Archive.org identifier parsed from the actual stream URL's `/download/<id>/`
    /// path. This is the canonical identifier for the item and the most reliable
    /// source for its cover image.
    var archiveStreamIdentifier: String? {
        guard let range = streamURL.range(of: "/download/") else { return nil }
        let rest = streamURL[range.upperBound...]
        let identifier: Substring
        if let slash = rest.firstIndex(of: "/") {
            identifier = rest[..<slash]
        } else {
            identifier = rest
        }
        return identifier.removingPercentEncoding ?? String(identifier)
    }

    /// Legacy identifier derived from the model `id` (e.g. `ia-the-kid-1921`).
    /// Kept only as a low-priority fallback because these slugs do not always
    /// match a real archive.org item.
    var archiveIdentifier: String? {
        if id.hasPrefix("ia-") {
            return String(id.dropFirst(3))
        }
        return archiveStreamIdentifier
    }
    
    /// YouTube video ids to try for in-app trailer playback (primary trailer first).
    var trailerPlaybackVideoIDs: [String] {
        var ids: [String] = []
        func appendID(from urlString: String?) {
            guard let urlString,
                  let id = Self.youtubeID(from: urlString),
                  !ids.contains(id) else { return }
            ids.append(id)
        }
        appendID(from: trailerURL)
        if streamURL != trailerURL {
            appendID(from: streamURL)
        }
        return ids
    }

    var posterCandidates: [URL] {
        var urls: [URL] = []

        // Studio blockbusters — TMDB poster only; skip archive/IA fallbacks.
        if id.hasPrefix("yt-") {
            if !posterURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let u = URL(string: posterURL),
               PosterURLValidator.isAllowed(posterURL) {
                urls.append(u)
            }
            if let t = trailerURL,
               let vid = Self.youtubeID(from: t),
               let u = URL(string: "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg") {
                urls.append(u)
            }
            var seen = Set<String>()
            return urls.filter { seen.insert($0.absoluteString).inserted }
        }

        // 1) Internet Archive cover derived from the REAL identifier embedded in the
        //    stream URL (e.g. /download/CC_1921_02_06_TheKid/...). This is the most
        //    reliable source for our catalog, so it goes first. Many of the hardcoded
        //    TMDB poster hashes in sample data are stale/404, so we no longer trust
        //    posterURL blindly ahead of the archive cover.
        if let ia = archiveStreamIdentifier,
           let u = URL(string: "https://archive.org/services/img/\(ia)") {
            urls.append(u)
        }

        // 2) Explicit poster URL (TMDB image.tmdb.org or YouTube ytimg.com only).
        //    Never use wikipedia.org / wikimedia.org — blocked by AsyncImage/CORS.
        //    Kept as a strong candidate, but after the archive cover since TMDB hashes here
        //    are frequently invalid.
        if !posterURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let u = URL(string: posterURL) {
            urls.append(u)
        }

        // 3) Archive cover derived from the id slug (legacy fallback).
        if let ia = archiveIdentifier,
           let u = URL(string: "https://archive.org/services/img/\(ia)") {
            urls.append(u)
        }

        // 4) YouTube trailer thumbnail as a last resort.
        if let t = trailerURL,
           let vid = Self.youtubeID(from: t),
           let u = URL(string: "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg") {
            urls.append(u)
        }

        var seen = Set<String>()
        return urls.filter { seen.insert($0.absoluteString).inserted }
    }
    
    private static func youtubeID(from urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        if url.host?.contains("youtu.be") == true {
            return url.lastPathComponent
        }
        if url.host?.contains("youtube.com") == true {
            if let query = url.query {
                for pair in query.components(separatedBy: "&") {
                    let kv = pair.components(separatedBy: "=")
                    if kv.count == 2, kv[0] == "v" { return kv[1] }
                }
            }
            let comps = url.pathComponents
            if let idx = comps.firstIndex(of: "embed"), idx + 1 < comps.count {
                return comps[idx + 1]
            }
        }
        return nil
    }
}

#Preview {
    VStack {
        ForEach(FreeMovie.sampleMovies.prefix(2)) { movie in
            HStack {
                AsyncImage(url: URL(string: movie.posterURL)) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } placeholder: {
                    Rectangle().fill(.gray)
                }
                .frame(width: 60, height: 90)
                .cornerRadius(8)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(movie.title)
                        .font(.headline)
                    Text(movie.streamingSource.displayName)
                        .font(.caption)
                        .foregroundColor(movie.streamingSource.color)
                    Text("⭐ \(movie.imdbRating, specifier: "%.1f")")
                        .font(.caption)
                }
                Spacer()
            }
            .padding()
        }
    }
}