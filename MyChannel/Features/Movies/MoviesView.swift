import SwiftUI

// MARK: - 🎬 MOVIES (Netflix / Hulu parity)
// Featured hero carousel • Continue Watching • My List • category filter •
// working "View All" • per-card action menu • live search. Backed by Firebase
// via MovieLibraryService + WatchProgressService.
struct MoviesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @StateObject private var library = MovieLibraryService.shared
    @ObservedObject private var publicDomainPlayback = PublicDomainAutoplay.shared

    @State private var selectedFilter: MovieFilter = .all
    @State private var searchText: String = ""
    @State private var debouncedSearchText: String = ""
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var selectedMovie: FreeMovie? = nil
    @State private var remoteMovies: [FreeMovie] = []
    @State private var isFetching: Bool = false
    @State private var showSearch: Bool = false
    @State private var heroIndex: Int = 0
    @State private var viewAll: ViewAllContext? = nil
    @State private var tmdbCatalogUnavailable = false
    @State private var remoteSearchHits: [FreeMovie] = []
    @State private var publicDomainMovies: [FreeMovie] = []
    @State private var publicDomainPage = 0
    @State private var isLoadingMorePublicDomain = false
    @State private var isSearchingRemote = false
    @State private var heroAdvanceTask: Task<Void, Never>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isTMDBConfigured: Bool {
        !AppSecrets.tmdbAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Memoized merged catalog (remote + sample). Rebuilt only when `remoteMovies`
    /// changes — never recomputed inline during `body`, since `sampleMovies`
    /// re-concatenates 8 arrays on every access.
    @State private var allMovies: [FreeMovie] = FreeMovie.sampleMovies

    private func rebuildCatalog() {
        allMovies = MovieCatalogRanking.mergeMoviesHubCatalog(
            remote: remoteMovies,
            bundledSamples: FreeMovie.sampleMovies
        )
        MovieCatalogStore.shared.refresh(remote: remoteMovies)
    }

    /// Movies matching the active category filter.
    private var filteredMovies: [FreeMovie] {
        switch selectedFilter {
        case .all:
            return allMovies
        case .fullFilms:
            return publicDomainMovies
        case .unwatched:
            return unwatchedPublicDomainMovies
        case .genre(let g):
            let full = publicDomainMovies.filter { $0.genre.contains(g) }
            let rest = allMovies.filter { $0.genre.contains(g) }
            return mergePublicDomain(full, with: rest)
        }
    }

    private var featuredMovies: [FreeMovie] {
        let blockbusters = approvalSafeTrailers
        if !blockbusters.isEmpty {
            return Array(blockbusters.prefix(8))
        }
        return allMovies
            .filter { $0.runtime >= 60 && $0.imdbRating >= 7.0 }
            .sorted { $0.imdbRating > $1.imdbRating }
            .prefix(5)
            .map { $0 }
    }

    /// Official-trailer blockbusters (App Review catalog) — full streams gated separately.
    private var approvalSafeTrailers: [FreeMovie] {
        MovieCatalogRanking.sortedForDiscovery(allMovies.filter(\.isApprovalSafePreview))
    }

    private var freeStreamingMovies: [FreeMovie] {
        guard AppConfig.Features.enableThirdPartyCatalog else { return [] }
        return MovieCatalogRanking.sortedForDiscovery(
            allMovies.filter { candidate in
                switch candidate.streamingSource {
                case .tubi, .rokuChannel, .plexFree, .crackle, .imdbTV:
                    return true
                default:
                    return MoviePlaybackResolver.externalWatchURL(for: candidate) != nil
                }
            }
        ).prefix(16).map { $0 }
    }

    private var continueWatching: [MovieResumeEntry] { library.continueWatching }
    private var myList: [FreeMovie] { library.myListMovies(from: allMovies) }

    private func movies(in genre: FreeMovie.MovieGenre) -> [FreeMovie] {
        allMovies.filter { $0.genre.contains(genre) }
            .sorted { $0.imdbRating > $1.imdbRating }
    }

    private var topRatedMovies: [FreeMovie] {
        allMovies.filter { $0.imdbRating >= 7.5 }.sorted { $0.imdbRating > $1.imdbRating }
    }

    private var trendingNowMovies: [FreeMovie] {
        let remote = allMovies.filter { $0.id.hasPrefix("tmdb-") }
        let ranked = MovieCatalogRanking.sortedForDiscovery(remote)
        return ranked.isEmpty ? Array(approvalSafeTrailers.prefix(12)) : Array(ranked.prefix(16))
    }

    private var newAndPopularMovies: [FreeMovie] {
        let cutoff = MovieCatalogRanking.referenceYear() - 3
        return MovieCatalogRanking.sortedForDiscovery(
            allMovies.filter { $0.year >= cutoff }
        ).prefix(18).map { $0 }
    }

    private var classicMovies: [FreeMovie] {
        allMovies.filter { $0.year > 0 && $0.year < 1980 }.sorted { $0.imdbRating > $1.imdbRating }
    }

    private var finishedPublicDomainMovies: [FreeMovie] {
        publicDomainMovies.filter { publicDomainPlayback.finishedIDs.contains($0.id) }
    }

    private var publicDomainDirectorRows: [(title: String, movies: [FreeMovie])] {
        let named = publicDomainMovies.filter { !$0.director.isEmpty && $0.director.caseInsensitiveCompare("unknown") != .orderedSame }
        let groups = Dictionary(grouping: named) { $0.director.lowercased() }
        return groups
            .filter { $0.value.count >= 2 }
            .sorted { $0.value.count > $1.value.count }
            .prefix(4)
            .map { pair in
                let name = pair.value.first?.director ?? "Director"
                return ("\(name) · Full Films", pair.value)
            }
    }

    private var publicDomainDecadeRows: [(title: String, movies: [FreeMovie])] {
        let spans: [(String, Range<Int>)] = [
            ("Silent Era · Full Films", 1880..<1930),
            ("1930s · Full Films", 1930..<1940),
            ("1940s · Full Films", 1940..<1950),
            ("1950s · Full Films", 1950..<1960),
            ("1960s and later · Full Films", 1960..<2100)
        ]
        return spans.compactMap { title, span in
            let list = publicDomainMovies.filter { span.contains($0.year) }
            guard list.count >= 2 else { return nil }
            return (title, list)
        }
    }

    private var fullFilmsContent: some View {
        LazyVStack(spacing: 24) {
            if publicDomainMovies.isEmpty {
                emptyState(text: "Full films are still loading")
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 12)],
                    spacing: 18
                ) {
                    ForEach(publicDomainMovies) { movie in
                        HuluMovieCard(
                            movie: movie,
                            isInMyList: library.isInMyList(movie.id),
                            onTap: { open(movie) },
                            onToggleList: { toggleList(movie) }
                        )
                    }
                }
                .padding(.horizontal, 16)
                loadMorePublicDomainButton
            }
        }
        .padding(.top, 8)
    }

    private var unwatchedPublicDomainMovies: [FreeMovie] {
        publicDomainMovies.filter { !publicDomainPlayback.finishedIDs.contains($0.id) }
    }

    private var unwatchedFilmsContent: some View {
        LazyVStack(spacing: 24) {
            if publicDomainMovies.isEmpty {
                emptyState(text: "Full films are still loading")
            } else if unwatchedPublicDomainMovies.isEmpty {
                emptyState(text: "You have finished every full film loaded so far")
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 12)],
                    spacing: 18
                ) {
                    ForEach(unwatchedPublicDomainMovies) { movie in
                        HuluMovieCard(
                            movie: movie,
                            isInMyList: library.isInMyList(movie.id),
                            onTap: { open(movie) },
                            onToggleList: { toggleList(movie) }
                        )
                    }
                }
                .padding(.horizontal, 16)
                loadMorePublicDomainButton
            }
        }
        .padding(.top, 8)
    }

    private var publicDomainGenreRows: [(title: String, movies: [FreeMovie])] {
        let genres: [FreeMovie.MovieGenre] = [
            .comedy, .horror, .romance, .crime, .mystery, .western, .scifi, .thriller, .war, .adventure
        ]
        return genres.compactMap { genre in
            let list = publicDomainMovies.filter { $0.genre.contains(genre) }
            guard list.count >= 2 else { return nil }
            return ("\(genre.rowTitle) · Full Films", list)
        }
    }

    private var localSearchResults: [FreeMovie] {
        guard !debouncedSearchText.isEmpty else { return [] }
        return (allMovies + publicDomainMovies).filter {
            $0.title.localizedCaseInsensitiveContains(debouncedSearchText) ||
            $0.director.localizedCaseInsensitiveContains(debouncedSearchText) ||
            $0.cast.joined(separator: " ").localizedCaseInsensitiveContains(debouncedSearchText) ||
            $0.genreString.localizedCaseInsensitiveContains(debouncedSearchText) ||
            $0.overview.localizedCaseInsensitiveContains(debouncedSearchText)
        }
    }

    private var searchResults: [FreeMovie] {
        MovieCatalogRanking.deduped(localSearchResults + remoteSearchHits)
    }

    // MARK: - Body

    var body: some View {
        // Posters and trailer previews. Full streams stay gated on enableThirdPartyCatalog.
        if AppConfig.Features.enableMoviePreviews || AppConfig.Features.enableThirdPartyCatalog {
            moviesContent
        } else {
            UnavailableFullScreenView(
                title: "Movies are coming soon",
                message: "We're finalising licensing for our movie catalog. Check back soon!",
                systemImage: "film",
                onClose: { dismiss() }
            )
        }
    }

    @ViewBuilder
    private var moviesContent: some View {
        NavigationStack {
            ZStack {
                Color(red: 13/255, green: 14/255, blue: 17/255).ignoresSafeArea()

                if showSearch {
                    searchView
                } else {
                    mainContent
                }
            }
            .navigationBarHidden(true)
        }
        .fullScreenCover(item: $selectedMovie) { mv in
            MovieDetailView(movie: mv)
                .environmentObject(appState)
        }
        .sheet(item: $viewAll) { ctx in
            ViewAllGrid(title: ctx.title, movies: ctx.movies) { movie in
                viewAll = nil
                // Defer presenting the detail cover until the sheet has dismissed,
                // otherwise SwiftUI can drop the second presentation.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    selectedMovie = movie
                }
            }
            .environmentObject(appState)
        }
        .task {
            rebuildCatalog()
            async let publicDomain: Void = loadPublicDomainMovies()
            if remoteMovies.isEmpty { await initialFetch() }
            await publicDomain
            bindLibrary()
        }
        .onChange(of: appState.currentUser?.id) { _ in bindLibrary() }
        .onChange(of: searchText) { newValue in
            searchDebounceTask?.cancel()
            searchDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                debouncedSearchText = newValue
            }
        }
        .onChange(of: debouncedSearchText) { query in
            Task { await performRemoteSearch(query: query) }
        }
        .onDisappear {
            heroAdvanceTask?.cancel()
        }
    }

    // MARK: - Main Content

    private var mainContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                header
                categoryBar

                switch selectedFilter {
                case .all:
                    allTabContent
                case .fullFilms:
                    fullFilmsContent
                case .unwatched:
                    unwatchedFilmsContent
                case .genre(let g):
                    genreGrid(for: g)
                }
            }
            .padding(.bottom, 90)
        }
    }

    private var allTabContent: some View {
        LazyVStack(spacing: 30) {
            if tmdbCatalogUnavailable {
                tmdbUnavailableBanner
            }

            if featuredMovies.isEmpty && continueWatching.isEmpty && myList.isEmpty && topRatedMovies.isEmpty {
                emptyState(text: "No movies yet — check back soon")
            }

            if !featuredMovies.isEmpty {
                heroCarousel
            }

            if !continueWatching.isEmpty {
                continueWatchingRow
            }

            if !publicDomainMovies.isEmpty {
                movieRow(title: "Full Movies · Public Domain", movies: publicDomainMovies)
            }

            if !finishedPublicDomainMovies.isEmpty {
                movieRow(title: "Finished Full Films", movies: finishedPublicDomainMovies)
            }

            ForEach(publicDomainGenreRows, id: \.title) { row in
                movieRow(title: row.title, movies: row.movies)
            }

            ForEach(publicDomainDecadeRows, id: \.title) { row in
                movieRow(title: row.title, movies: row.movies)
            }

            ForEach(publicDomainDirectorRows, id: \.title) { row in
                movieRow(title: row.title, movies: row.movies)
            }

            if !publicDomainMovies.isEmpty {
                loadMorePublicDomainButton
            }

            if !myList.isEmpty {
                movieRow(title: "My List", movies: myList)
            }

            if !trendingNowMovies.isEmpty {
                movieRow(title: "Trending Now", movies: trendingNowMovies)
            }

            if !newAndPopularMovies.isEmpty {
                movieRow(title: "New & Popular", movies: newAndPopularMovies)
            }

            if !freeStreamingMovies.isEmpty {
                movieRow(title: "Free to Stream", movies: freeStreamingMovies)
            }

            if !topRatedMovies.isEmpty {
                movieRow(title: "Top Rated", movies: topRatedMovies)
            }

            if !approvalSafeTrailers.isEmpty {
                movieRow(title: "Blockbuster Trailers", movies: approvalSafeTrailers)
            }

            ForEach(MovieFilter.featuredGenres, id: \.self) { genre in
                let list = movies(in: genre)
                if !list.isEmpty {
                    movieRow(title: genre.rowTitle, movies: list)
                }
            }

            if !classicMovies.isEmpty {
                movieRow(title: "Classic Cinema", movies: classicMovies)
            }

            movieCatalogAttribution
        }
        .padding(.top, 8)
    }

    private var movieCatalogAttribution: some View {
        Text("Blockbuster rows are official trailers. Full Movies · Public Domain plays complete films the Internet Archive marks as public domain. Other movie information may include TMDB metadata. This product uses the TMDB API but is not endorsed or certified by TMDB.")
            .font(.system(size: 11))
            .foregroundColor(.white.opacity(0.45))
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 20)
            .accessibilityLabel("Movie catalog attribution for TMDB and YouTube trailers")
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(PlainButtonStyle())

            Spacer()

            Text("Movies")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)

            Spacer()

            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showSearch = true }
                HapticManager.shared.impact(style: .light)
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    // MARK: - Category Bar (functional filter)

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MovieFilter.allFilters, id: \.self) { filter in
                    let isSelected = filter == selectedFilter
                    Button {
                        withAnimation(.spring(response: 0.3)) { selectedFilter = filter }
                        HapticManager.shared.impact(style: isSelected ? .light : .medium)
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(isSelected ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(isSelected ? Color.white : Color.clear))
                            .overlay(Capsule().stroke(Color.white.opacity(isSelected ? 0 : 0.3), lineWidth: 1))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    /// Fail-closed banner when TMDB_API_KEY is missing — catalog stays on bundled samples.
    private var tmdbUnavailableBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "film.slash")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Live movie catalog unavailable")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text("Add TMDB_API_KEY to Info.plist or environment to load trending titles. Showing bundled classics.")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live movie catalog unavailable. Add TMDB API key to load trending titles.")
    }

    // MARK: - Hero Carousel

    private var heroCarousel: some View {
        TabView(selection: $heroIndex) {
            ForEach(Array(featuredMovies.enumerated()), id: \.element.id) { idx, movie in
                FeaturedMovieHeroCard(
                    movie: movie,
                    isInMyList: library.isInMyList(movie.id),
                    onPlay: { open(movie) },
                    onToggleList: { toggleList(movie) },
                    onInfo: { open(movie) }
                )
                .tag(idx)
            }
        }
        .frame(height: 470)
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(0..<featuredMovies.count, id: \.self) { i in
                    Capsule()
                        .fill(i == heroIndex ? Color.white : Color.white.opacity(0.35))
                        .frame(width: i == heroIndex ? 18 : 6, height: 6)
                        .animation(.spring(response: 0.3), value: heroIndex)
                }
            }
            .padding(.bottom, 8)
        }
        .onAppear { restartHeroAutoAdvance() }
        .onChange(of: heroIndex) { _ in restartHeroAutoAdvance() }
        .onChange(of: featuredMovies.count) { _ in restartHeroAutoAdvance() }
    }

    // MARK: - Continue Watching Row

    private var continueWatchingRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue Watching")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(continueWatching) { entry in
                        ContinueWatchingMovieCard(entry: entry) { open(entry.movie) }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Generic Movie Row

    private func movieRow(title: String, movies: [FreeMovie]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)

                Spacer()

                Button {
                    viewAll = ViewAllContext(title: title, movies: movies)
                    HapticManager.shared.impact(style: .light)
                } label: {
                    Text("VIEW ALL")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .tracking(1.0)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(movies.prefix(40)) { movie in
                        HuluMovieCard(
                            movie: movie,
                            isInMyList: library.isInMyList(movie.id),
                            onTap: { open(movie) },
                            onToggleList: { toggleList(movie) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Genre Grid (filter selected)

    private func genreGrid(for genre: FreeMovie.MovieGenre) -> some View {
        let list = filteredMovies
        return Group {
            if list.isEmpty {
                emptyState(text: "No \(genre.rowTitle.lowercased()) yet")
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 12)],
                    spacing: 18
                ) {
                    ForEach(list) { movie in
                        HuluMovieCard(
                            movie: movie,
                            isInMyList: library.isInMyList(movie.id),
                            onTap: { open(movie) },
                            onToggleList: { toggleList(movie) }
                        )
                    }
                }
                .padding(16)
            }
        }
    }

    private func emptyState(text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 44))
                .foregroundColor(.white.opacity(0.25))
            Text(text)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    // MARK: - Search

    private var searchView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    withAnimation { showSearch = false; searchText = "" }
                } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
                .buttonStyle(PressableScaleStyle())

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16))
                        .foregroundColor(.gray)

                    TextField("Search movies, actors, directors...", text: $searchText)
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Search movies")

                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if searchText.isEmpty {
                searchSuggestions
            } else if searchResults.isEmpty && !isSearchingRemote {
                emptyState(text: "No results for \u{201C}\(debouncedSearchText.isEmpty ? searchText : debouncedSearchText)\u{201D}")
                Spacer()
            } else {
                if isSearchingRemote && searchResults.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Searching catalog…")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .padding(.top, 24)
                }
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 12)],
                        spacing: 16
                    ) {
                        ForEach(searchResults) { movie in
                            HuluMovieCard(
                                movie: movie,
                                isInMyList: library.isInMyList(movie.id),
                                onTap: { open(movie) },
                                onToggleList: { toggleList(movie) }
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private var searchSuggestions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Browse by Genre")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(MovieFilter.featuredGenres, id: \.self) { genre in
                        Button {
                            withAnimation { showSearch = false; selectedFilter = .genre(genre) }
                        } label: {
                            Text(genre.rowTitle)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 18)
                                .background(
                                    LinearGradient(
                                        colors: [AppTheme.Colors.primary.opacity(0.35), Color.white.opacity(0.05)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 12)
                                )
                        }
                        .buttonStyle(PressableScaleStyle(scale: 0.97))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Actions

    private func open(_ movie: FreeMovie) {
        selectedMovie = movie
        HapticManager.shared.impact(style: .medium)
    }

    private func toggleList(_ movie: FreeMovie) {
        library.toggleMyList(movie, userId: appState.currentUser?.id)
        HapticManager.shared.impact(style: .light)
    }

    private var watchCatalog: [FreeMovie] { allMovies + publicDomainMovies }

    private var loadMorePublicDomainButton: some View {
        Button {
            HapticManager.shared.impact(style: .medium)
            Task { await loadMorePublicDomainMovies() }
        } label: {
            HStack(spacing: 8) {
                if isLoadingMorePublicDomain {
                    ProgressView().tint(.white)
                }
                Text(isLoadingMorePublicDomain ? "Loading films" : "Load more full films")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(isLoadingMorePublicDomain)
        .padding(.horizontal, 16)
        .accessibilityLabel("Load more public domain films")
    }

    private func bindLibrary() {
        if let userId = appState.currentUser?.id {
            library.bind(userId: userId)
            Task { await library.hydrateContinueWatching(userId: userId, catalog: watchCatalog) }
        } else {
            library.refreshContinueWatching(from: watchCatalog)
        }
    }

    private func restartHeroAutoAdvance() {
        heroAdvanceTask?.cancel()
        guard !reduceMotion, featuredMovies.count > 1, !showSearch else { return }
        heroAdvanceTask = Task { [featuredCount = featuredMovies.count] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { break }
                await MainActor.run {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) {
                        heroIndex = (heroIndex + 1) % max(1, featuredCount)
                    }
                }
            }
        }
    }

    private func performRemoteSearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            await MainActor.run { remoteSearchHits = [] }
            return
        }

        await MainActor.run { isSearchingRemote = true }
        defer { Task { @MainActor in isSearchingRemote = false } }

        async let archiveHits = ArchivePublicDomainService.search(query: trimmed, limit: 8)
        try? await FreeCatalogService.shared.search(query: trimmed)
        var hits = FreeCatalogService.shared.searchResults.map(\.toFreeMovie)
        hits.append(contentsOf: await archiveHits)

        if hits.count < 8, isTMDBConfigured {
            let tmdb = (try? await TMDBService.shared.searchMoviesUS(query: trimmed, limit: 24)) ?? []
            hits.append(contentsOf: tmdb)
        }

        let ranked = MovieCatalogRanking.sortedForDiscovery(hits)
        let fullFilms = ranked.filter { $0.id.hasPrefix("ia-pd-") }
        let other = ranked.filter { !$0.id.hasPrefix("ia-pd-") }
        await MainActor.run {
            remoteSearchHits = fullFilms + other
        }
    }

    // MARK: - Data Fetching

    private func loadPublicDomainMovies() async {
        let cached = ArchivePublicDomainService.cachedFilms()
        if !cached.isEmpty {
            await MainActor.run {
                publicDomainMovies = cached
                publicDomainPage = 2
            }
        }
        let fresh = await ArchivePublicDomainService.fetchFeatureFilms(limit: 32)
        guard !fresh.isEmpty else { return }
        await MainActor.run {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                publicDomainMovies = mergePublicDomain(publicDomainMovies, with: fresh)
                publicDomainPage = max(publicDomainPage, 2)
            }
            ArchivePublicDomainService.store(publicDomainMovies)
            MovieCatalogStore.shared.replacePublicDomain(publicDomainMovies)
            bindLibrary()
        }
    }

    private func loadMorePublicDomainMovies() async {
        let nextPage = publicDomainPage + 1
        guard nextPage <= 12 else { return }
        await MainActor.run { isLoadingMorePublicDomain = true }
        let page = await ArchivePublicDomainService.fetchPage(nextPage, limit: 16)
        await MainActor.run {
            isLoadingMorePublicDomain = false
            publicDomainPage = nextPage
            guard !page.isEmpty else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                publicDomainMovies = mergePublicDomain(publicDomainMovies, with: page)
            }
            ArchivePublicDomainService.store(publicDomainMovies)
            MovieCatalogStore.shared.replacePublicDomain(publicDomainMovies)
            bindLibrary()
        }
    }

    private func mergePublicDomain(_ current: [FreeMovie], with incoming: [FreeMovie]) -> [FreeMovie] {
        var seen = Set(current.map(\.id))
        return current + incoming.filter { seen.insert($0.id).inserted }
    }

    private func initialFetch() async {
        guard isTMDBConfigured else {
            await MainActor.run { tmdbCatalogUnavailable = true }
            return
        }
        isFetching = true
        defer { isFetching = false }
        // Use the purpose-built trending browse endpoint (empty-string search was
        // fragile and not what the catalog service is designed for).
        let svc = FreeCatalogService.shared
        // Pluto TV / Archive.org titles in FreeCatalogService provide fallback rows when
        // TMDB is unavailable — sampleMovies always ships as last-resort offline catalog.
        try? await svc.fetchTrending()
        var mapped = svc.trending.map { $0.toFreeMovie }

        if mapped.isEmpty, isTMDBConfigured {
            async let trending = TMDBService.shared.fetchTrendingMoviesWithTrailersUS(limit: 16)
            async let popular = TMDBService.shared.fetchPopularWithTrailersUS(page: 1, limit: 20)
            let fallback = (try? await trending) ?? []
            let popularList = (try? await popular) ?? []
            mapped = MovieCatalogRanking.deduped(fallback + popularList)
        }

        await MainActor.run {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                remoteMovies = MovieCatalogRanking.sortedForDiscovery(mapped)
            }
            rebuildCatalog()
            library.refreshContinueWatching(from: allMovies)
        }
    }
}

// MARK: - Movie Filter

enum MovieFilter: Hashable {
    case all
    case fullFilms
    case unwatched
    case genre(FreeMovie.MovieGenre)

    var title: String {
        switch self {
        case .all: return "All"
        case .fullFilms: return "Full Films"
        case .unwatched: return "Unwatched"
        case .genre(let g): return g.shortTitle
        }
    }

    /// Genres surfaced as filter chips and as home rows, in priority order.
    static let featuredGenres: [FreeMovie.MovieGenre] = [
        .action, .scifi, .horror, .comedy, .drama, .thriller, .animation, .family, .romance, .western
    ]

    static var allFilters: [MovieFilter] {
        [.all, .fullFilms, .unwatched] + featuredGenres.map { .genre($0) }
    }
}

extension FreeMovie.MovieGenre {
    var shortTitle: String {
        switch self {
        case .scifi: return "Sci-Fi"
        default: return rawValue.capitalized
        }
    }

    var rowTitle: String {
        switch self {
        case .action: return "Action & Adventure"
        case .scifi: return "Sci-Fi & Fantasy"
        case .horror: return "Horror"
        case .comedy: return "Comedy"
        case .drama: return "Drama"
        case .thriller: return "Thrillers"
        case .animation: return "Animation"
        case .family: return "Family"
        case .romance: return "Romance"
        case .western: return "Westerns"
        default: return shortTitle
        }
    }
}

// MARK: - View All context

struct ViewAllContext: Identifiable {
    let id = UUID()
    let title: String
    let movies: [FreeMovie]
}

#Preview("Movies") {
    MoviesView()
        .environmentObject(AppState())
}
