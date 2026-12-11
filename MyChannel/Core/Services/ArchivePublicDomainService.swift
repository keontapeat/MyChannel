import Foundation

/// Full-length public-domain features from the Internet Archive.
/// Items must carry a public-domain license URL and a feature-length mp4
/// that is not a trailer. Description, year, director, and genres come from
/// the item's own metadata.
enum ArchivePublicDomainService {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = ["User-Agent": "MyChannel/1.0 (public-domain movie catalog)"]
        return URLSession(configuration: config)
    }()

    private static let baseQuery = "mediatype:movies AND collection:feature_films AND licenseurl:*publicdomain*"

    private struct CacheBox: Codable {
        var movies: [FreeMovie]
        var captions: [String: String]
        var fallbacks: [String: String]

        private enum CodingKeys: String, CodingKey { case movies, captions, fallbacks }

        init(movies: [FreeMovie], captions: [String: String], fallbacks: [String: String]) {
            self.movies = movies
            self.captions = captions
            self.fallbacks = fallbacks
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            movies = try container.decode([FreeMovie].self, forKey: .movies)
            captions = try container.decodeIfPresent([String: String].self, forKey: .captions) ?? [:]
            fallbacks = try container.decodeIfPresent([String: String].self, forKey: .fallbacks) ?? [:]
        }
    }

    private static let captionLock = NSLock()
    private static var captionMap: [String: String] = loadSidecars().captions
    private static var fallbackMap: [String: String] = loadSidecars().fallbacks

    static func captionURL(for movieID: String) -> String? {
        captionLock.lock()
        defer { captionLock.unlock() }
        return captionMap[movieID]
    }

    /// Smaller full-length encode used when the preferred file fails to play.
    static func fallbackStreamURL(for movieID: String) -> String? {
        captionLock.lock()
        defer { captionLock.unlock() }
        return fallbackMap[movieID]
    }

    static func cachedFilms() -> [FreeMovie] {
        guard let data = try? Data(contentsOf: cacheURL) else { return [] }
        if let box = try? JSONDecoder().decode(CacheBox.self, from: data) {
            return box.movies
        }
        return (try? JSONDecoder().decode([FreeMovie].self, from: data)) ?? []
    }

    static func store(_ movies: [FreeMovie]) {
        captionLock.lock()
        let captions = captionMap
        let fallbacks = fallbackMap
        captionLock.unlock()
        let box = CacheBox(movies: movies, captions: captions, fallbacks: fallbacks)
        guard let data = try? JSONEncoder().encode(box) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }

    private static func loadSidecars() -> (captions: [String: String], fallbacks: [String: String]) {
        guard let data = try? Data(contentsOf: cacheURL),
              let box = try? JSONDecoder().decode(CacheBox.self, from: data) else { return ([:], [:]) }
        return (box.captions, box.fallbacks)
    }

    private static func rememberCaption(movieID: String, url: String?) {
        guard let url, !url.isEmpty else { return }
        captionLock.lock()
        captionMap[movieID] = url
        captionLock.unlock()
    }

    private static func rememberFallback(movieID: String, url: String?) {
        guard let url, !url.isEmpty else { return }
        captionLock.lock()
        fallbackMap[movieID] = url
        captionLock.unlock()
    }

    /// One Archive search page, resolved to playable feature films.
    static func fetchPage(_ page: Int, limit: Int = 16) async -> [FreeMovie] {
        await fetchSorted(sort: "downloads desc", page: page, limit: limit)
    }

    static func fetchFeatureFilms(limit: Int = 36) async -> [FreeMovie] {
        async let popular = fetchSorted(sort: "downloads desc", page: 1, limit: 16)
        async let popularNext = fetchSorted(sort: "downloads desc", page: 2, limit: 12)
        async let newest = fetchSorted(sort: "date desc", page: 1, limit: 12)
        let merged = await dedupe(popular + newest + popularNext)
        return Array(merged.prefix(limit))
    }

    private static func fetchSorted(sort: String, page: Int, limit: Int) async -> [FreeMovie] {
        guard AppConfig.Features.enablePublicDomainMovies, page >= 1 else { return [] }
        guard let docs = await searchDocs(query: baseQuery, rows: max(limit + 8, 20), page: page, sort: sort) else { return [] }
        return await resolve(docs, limit: limit)
    }

    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("mychannel-public-domain-movies.json")
    }

    private static func dedupe(_ movies: [FreeMovie]) -> [FreeMovie] {
        var seen = Set<String>()
        return movies.filter { seen.insert($0.id).inserted }
    }

    static func search(query: String, limit: Int = 10) async -> [FreeMovie] {
        guard AppConfig.Features.enablePublicDomainMovies else { return [] }
        let terms = query
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
            .prefix(6)
        guard !terms.isEmpty else { return [] }
        let clause = terms.map { "title:\($0) OR description:\($0)" }.joined(separator: " OR ")
        let q = "(\(baseQuery)) AND (\(clause))"
        guard let docs = await searchDocs(query: q, rows: max(limit * 2, 12), page: 1) else { return [] }
        return await resolve(docs, limit: limit)
    }

    private static func resolve(_ docs: [SearchDoc], limit: Int) async -> [FreeMovie] {
        var movies: [FreeMovie] = []
        movies.reserveCapacity(limit)
        var index = 0
        let batchSize = 6
        while movies.count < limit && index < docs.count {
            let end = min(index + batchSize, docs.count)
            let batch = Array(docs[index..<end])
            index = end
            let resolved = await withTaskGroup(of: (Int, FreeMovie)?.self) { group in
                for (offset, doc) in batch.enumerated() {
                    group.addTask { await movie(from: doc).map { (offset, $0) } }
                }
                var found: [(Int, FreeMovie)] = []
                for await item in group {
                    if let item { found.append(item) }
                }
                return found.sorted { $0.0 < $1.0 }.map(\.1)
            }
            for movie in resolved where movies.count < limit && !movies.contains(where: { $0.id == movie.id }) {
                movies.append(movie)
            }
        }
        return movies
    }

    private struct SearchDoc: Decodable, Sendable {
        let identifier: String
        let title: String
        let year: FlexText?
    }

    private struct SearchResponse: Decodable {
        struct Response: Decodable { let docs: [SearchDoc] }
        let response: Response
    }

    /// Archive fields arrive as either a string or an array of strings.
    private struct FlexText: Decodable, Sendable {
        let values: [String]

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                values = [string]
            } else if let list = try? container.decode([String].self) {
                values = list
            } else if let number = try? container.decode(Int.self) {
                values = [String(number)]
            } else {
                values = []
            }
        }

        var first: String { values.first ?? "" }
    }

    private static func searchDocs(query: String, rows: Int, page: Int, sort: String = "downloads desc") async -> [SearchDoc]? {
        var components = URLComponents(string: "https://archive.org/advancedsearch.php")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "year"),
            URLQueryItem(name: "sort[]", value: sort),
            URLQueryItem(name: "rows", value: String(rows)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "output", value: "json")
        ]
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return try JSONDecoder().decode(SearchResponse.self, from: data).response.docs
        } catch {
            return nil
        }
    }

    private struct MetadataFile: Decodable {
        let name: String
        let format: String?
        let length: String?
        let size: String?
    }

    private struct MetadataResponse: Decodable {
        struct Item: Decodable {
            let title: FlexText?
            let description: FlexText?
            let subject: FlexText?
            let creator: FlexText?
            let date: FlexText?
            let year: FlexText?
        }
        let metadata: Item?
        let files: [MetadataFile]?
    }

    private static func movie(from doc: SearchDoc) async -> FreeMovie? {
        let identifier = doc.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, !isAdultTitle(doc.title, identifier: identifier) else { return nil }
        let encodedID = identifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? identifier
        guard let metaURL = URL(string: "https://archive.org/metadata/\(encodedID)") else { return nil }
        do {
            let (data, response) = try await session.data(from: metaURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            let payload = try JSONDecoder().decode(MetadataResponse.self, from: data)
            let files = payload.files ?? []
            guard let file = bestFeatureFile(in: files) else { return nil }
            let encodedName = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.name
            let stream = "https://archive.org/download/\(encodedID)/\(encodedName)"
            let caption = captionFileURL(in: files, identifier: encodedID)
            let fallback = fallbackStreamURL(in: files, identifier: encodedID, excluding: file.name)
            let poster = "https://archive.org/services/img/\(encodedID)"
            let runtime = Int((Double(file.length ?? "") ?? 0) / 60)
            guard runtime >= 45 else { return nil }

            let meta = payload.metadata
            let title = cleanedTitle(meta?.title?.first ?? doc.title)
            guard !title.isEmpty, !isAdultTitle(title, identifier: identifier) else { return nil }
            let overview = cleanedOverview(meta?.description?.values.joined(separator: "\n") ?? "")
            let director = cleanedTitle(meta?.creator?.first ?? "")
            let year = yearValue(meta?.year?.first) ?? yearValue(meta?.date?.first) ?? yearValue(doc.year?.first) ?? 0
            let overviewSource = meta?.description?.values.joined(separator: "\n") ?? ""
            let cast = castNames(from: overviewSource)
            rememberCaption(movieID: "ia-pd-\(identifier)", url: caption)
            rememberFallback(movieID: "ia-pd-\(identifier)", url: fallback)
            let genres = genres(from: meta?.subject?.values ?? [])
            let subjectBlob = (meta?.subject?.values ?? []).joined(separator: " ")
            if isAdultTitle(subjectBlob, identifier: identifier) { return nil }

            return FreeMovie(
                id: "ia-pd-\(identifier)",
                title: title,
                posterURL: poster,
                backdropURL: poster,
                overview: overview.isEmpty
                    ? "Public-domain feature from the Internet Archive. Full film, free to play."
                    : overview,
                releaseDate: year > 0 ? "\(year)-01-01" : "",
                runtime: runtime,
                genre: genres,
                rating: "NR",
                imdbRating: 0,
                streamingSource: .internetArchive,
                streamURL: stream,
                trailerURL: nil,
                cast: cast,
                director: director.caseInsensitiveCompare("none") == .orderedSame ? "" : director,
                year: year,
                language: "English",
                country: "US",
                isAvailable: true
            )
        } catch {
            return nil
        }
    }

    private static func bestFeatureFile(in files: [MetadataFile]) -> MetadataFile? {
        let candidates = files.filter { file in
            let name = file.name.lowercased()
            guard name.hasSuffix(".mp4") else { return false }
            if name.contains("trailer") || name.contains("sample") || name.contains("clip") || name.contains("preview") || name.contains("thumb") {
                return false
            }
            let seconds = Double(file.length ?? "") ?? 0
            return seconds >= 45 * 60
        }
        return candidates.min { playbackRank($0) < playbackRank($1) }
    }

    private static func fallbackStreamURL(in files: [MetadataFile], identifier: String, excluding chosen: String) -> String? {
        let candidates = files.filter { file in
            let name = file.name.lowercased()
            guard name.hasSuffix(".mp4"), file.name != chosen else { return false }
            if name.contains("trailer") || name.contains("sample") || name.contains("clip") || name.contains("preview") || name.contains("thumb") {
                return false
            }
            return (Double(file.length ?? "") ?? 0) >= 45 * 60
        }
        guard let file = candidates.min(by: { (Int($0.size ?? "") ?? Int.max) < (Int($1.size ?? "") ?? Int.max) }) else { return nil }
        let encodedName = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.name
        return "https://archive.org/download/\(identifier)/\(encodedName)"
    }

    private static func captionFileURL(in files: [MetadataFile], identifier: String) -> String? {
        let match = files.first { file in
            let name = file.name.lowercased()
            guard name.hasSuffix(".vtt") else { return false }
            return !name.contains("trailer") && !name.contains("thumb")
        }
        guard let match else { return nil }
        let encodedName = match.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? match.name
        return "https://archive.org/download/\(identifier)/\(encodedName)"
    }

    /// Prefer a mid-size H.264 file. The smallest 512kb encode is a full film,
    /// but it looks soft on a phone. Files over ~700MB are skipped when a
    /// smaller H.264 exists.
    private static func playbackRank(_ file: MetadataFile) -> Int {
        let size = Int(file.size ?? "") ?? Int.max
        let h264 = file.format?.lowercased().contains("h.264") == true
            || file.name.lowercased().contains("h264")
        if h264 && size >= 40_000_000 && size <= 700_000_000 {
            return size
        }
        if h264 {
            return 800_000_000 + min(size, 700_000_000)
        }
        return 2_000_000_000 + min(size, 900_000_000)
    }

    private static func genres(from subjects: [String]) -> [FreeMovie.MovieGenre] {
        let blob = subjects.joined(separator: " ").lowercased()
        var matched: [FreeMovie.MovieGenre] = []
        let pairs: [(String, FreeMovie.MovieGenre)] = [
            ("horror", .horror),
            ("comedy", .comedy),
            ("romance", .romance),
            ("romantic", .romance),
            ("western", .western),
            ("war", .war),
            ("crime", .crime),
            ("noir", .crime),
            ("mystery", .mystery),
            ("science fiction", .scifi),
            ("sci-fi", .scifi),
            ("scifi", .scifi),
            ("thriller", .thriller),
            ("documentary", .documentary),
            ("animation", .animation),
            ("cartoon", .animation),
            ("musical", .musical),
            ("adventure", .adventure),
            ("action", .action),
            ("fantasy", .fantasy),
            ("family", .family)
        ]
        for (needle, genre) in pairs where blob.contains(needle) && !matched.contains(genre) {
            matched.append(genre)
        }
        return matched.isEmpty ? [.drama] : matched
    }

    private static func yearValue(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let digits = raw.prefix(4)
        guard let year = Int(digits), year > 1880, year < 2100 else { return nil }
        return year
    }

    private static func cleanedTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pulls "starring Cary Grant and Rosalind Russell" out of Archive descriptions.
    private static func castNames(from raw: String) -> [String] {
        let plain = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        guard let range = plain.range(of: "starring ", options: .caseInsensitive) else { return [] }
        let rest = plain[range.upperBound...]
        let sentence = rest.prefix { $0 != "." && $0 != ";" }
        let parts = sentence
            .replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
            .split(separator: ",")
            .map { cleanedTitle(String($0)) }
            .filter { $0.count >= 3 && $0.count < 40 }
        var seen = Set<String>()
        return parts.filter { seen.insert($0.lowercased()).inserted }.prefix(6).map { $0 }
    }

    private static func cleanedOverview(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 420 {
            text = String(text.prefix(417)) + "..."
        }
        return text
    }

    private static func isAdultTitle(_ title: String, identifier: String) -> Bool {
        let blob = "\(title) \(identifier)".lowercased()
        let blocked = ["sex", "porn", "xxx", "nude", "erotic"]
        return blocked.contains { blob.contains($0) }
    }
}
