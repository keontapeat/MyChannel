import SwiftUI
import AVFoundation

// MARK: - Discover Artist Card (horizontal scroll on home)

struct DiscoverArtistCard: View {
    let artist: CatalogArtist
    
    var body: some View {
        VStack(spacing: 10) {
            AppAsyncImage(url: URL(string: artist.artworkUrl ?? "")) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.red.opacity(0.7), Color.black],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Image(systemName: "music.mic")
                            .font(.system(size: 28))
                            .foregroundColor(.white.opacity(0.6))
                    )
            }
            .frame(width: 130, height: 130)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [Color.red, Color.red.opacity(0.3)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 2
                    )
            )
            .shadow(color: .red.opacity(0.3), radius: 8, x: 0, y: 4)
            
            Text(artist.name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.Colors.textPrimary)
                .lineLimit(1)
                .frame(width: 130)
        }
    }
}

private struct LiveTVHeroPhoto: View {
    let url: URL
    let reduceMotion: Bool
    @State private var glitching = false
    @State private var shift: CGFloat = 0
    @State private var tear: CGFloat = 0.4

    var body: some View {
        GeometryReader { geo in
            ZStack {
                photo
                    .frame(width: geo.size.width, height: geo.size.height)
                    .offset(x: glitching ? shift : 0)
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        let cycle = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 3.4)
                        TVScanlines()
                            .offset(y: CGFloat(cycle / 3.4) * 14)
                    }
                    .allowsHitTesting(false)
                    if glitching {
                        Rectangle()
                            .fill(Color.white.opacity(0.34))
                            .frame(height: 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .offset(y: geo.size.height * tear)
                            .allowsHitTesting(false)
                        Rectangle()
                            .fill(Color.white.opacity(0.1))
                            .frame(height: 16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .offset(y: geo.size.height * tear - 7)
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: url) { await glitchLoop() }
    }

    private var photo: some View {
        AppAsyncImage(url: url) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Color.black
        }
    }

    private func glitchLoop() async {
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            let wait = UInt64(Double.random(in: 2.6...5.4) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: wait)
            if Task.isCancelled { return }
            tear = CGFloat.random(in: 0.12...0.82)
            shift = CGFloat(Int.random(in: -16...16))
            glitching = true
            try? await Task.sleep(nanoseconds: 70_000_000)
            if Task.isCancelled { return }
            shift = CGFloat(Int.random(in: -7...7))
            try? await Task.sleep(nanoseconds: 55_000_000)
            glitching = false
            shift = 0
        }
    }
}

private struct TVScanlines: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = -16
            while y < size.height + 16 {
                let line = Path(CGRect(x: 0, y: y, width: size.width, height: 1))
                context.fill(line, with: .color(.black.opacity(0.42)))
                y += 4
            }
        }
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }
}

private struct FlickerOutNowLabel: View {
    let projectTitle: String
    let reduceMotion: Bool
    @State private var opacity: Double = 1
    @State private var boosted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("OUT NOW")
                .font(.system(size: 12, weight: .heavy))
                .tracking(1.6)
            Text(projectTitle)
                .font(.system(size: 13, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundColor(AppTheme.Colors.primary)
        .opacity(opacity)
        .brightness(boosted ? 0.5 : 0)
        .accessibilityLabel("\(projectTitle) out now")
        .task(id: projectTitle) { await flicker() }
    }

    private func flicker() async {
        opacity = 1
        boosted = false
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            let wait = UInt64(Double.random(in: 3.6...6.4) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: wait)
            if Task.isCancelled { return }
            let frames: [(Double, Bool)] = [
                (0.12, true), (1, false), (0.28, true), (1, false), (0.18, true), (1, false)
            ]
            for frame in frames {
                opacity = frame.0
                boosted = frame.1
                try? await Task.sleep(nanoseconds: 46_000_000)
                if Task.isCancelled { return }
            }
            opacity = 1
            boosted = false
        }
    }
}

// MARK: - Tag Pill

private struct TagPill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white.opacity(0.85))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.15)))
    }
}

// MARK: - Action Button

private struct ArtistActionButton: View {
    let icon: String
    let title: String
    var isPrimary: Bool = false
    var accentColor: Color = .red
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isPrimary ? accentColor : Color.white.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isPrimary ? Color.clear : Color.white.opacity(0.15), lineWidth: 1)
            )
        }
    }
}

// MARK: - Artist Profile View

// MARK: - Stable Track Row Data (cached to prevent re-render jitter)
private struct TrackRowData: Identifiable {
    let id: Int
    let track: CatalogSong
    let rank: Int
    let playCount: String
    let duration: String
    let isTrending: Bool
    let artworkURL: URL?
    var credit: String? = nil
}

// MARK: - Isolated Play Button (only this re-renders on playback state change)
private struct TrackPlayButton: View {
    let trackId: String
    let previewUrl: String?
    let title: String
    let artist: String
    let artworkURL: URL?
    
    @ObservedObject private var preview = AudioPreviewPlayer.shared
    
    private var isPlaying: Bool {
        preview.currentTrackId == trackId && preview.isPlaying
    }
    
    var body: some View {
        Button {
            if let p = previewUrl, let u = URL(string: p) {
                if isPlaying {
                    preview.pause()
                } else {
                    preview.play(url: u, trackId: trackId, title: title, artist: artist, artworkURL: artworkURL)
                }
                HapticManager.shared.selection()
            }
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 18))
                .foregroundColor(.white)
        }
    }
}

struct ArtistProfileView: View {
    let artist: CatalogArtist
    @State private var tracks: [CatalogSong] = []
    @State private var trackRowData: [TrackRowData] = []
    /// Newest first (by iTunes `releaseDate`) for Latest Drops + View All.
    @State private var latestTrackRowData: [TrackRowData] = []
    @State private var loading = true
    @State private var isFollowing = false
    @Environment(\.dismiss) private var dismiss
    @State private var heroImageURL: URL? = nil
    @State private var projects: [CatalogAlbum] = []
    @State private var spotlightRows: [TrackRowData] = []
    @State private var spotlightAlbumId: Int? = nil
    @State private var spotlightTitle = ""
    @State private var spotlightDetail = ""
    @State private var spotlightArtworkURL: URL? = nil
    @State private var showPlusPaywall = false
    @ObservedObject private var storeKit = StoreKitService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    private let accentRed = Color(red: 0.85, green: 0.15, blue: 0.15)
    private let darkGray = Color(white: 0.12)
    
    private var isKleanUpMan: Bool { artist.id == 1538452293 }

    /// Look up featured friend data if this artist is one of your friends
    private var featuredFriend: FeaturedFriendArtist? {
        FeaturedFriendArtist.friends.first { $0.appleMusicId == artist.id }
    }
    
    /// Hero: catalog artwork, else pinned friend profile image (avoids wrong collab covers).
    private var preferredHeroArtworkURL: URL? {
        if let url = allowedArtwork(artist.artworkUrl) { return url }
        if let ff = featuredFriend {
            return allowedArtwork(ff.profileImageURL)
        }
        return nil
    }

    private func allowedArtwork(_ raw: String?, musicCDNOnly: Bool = false) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.contains("wikipedia.org") || lower.contains("wikimedia.org") || lower.hasSuffix(".svg") {
            return nil
        }
        if lower.hasPrefix("asset://") {
            if musicCDNOnly { return nil }
            return URL(string: trimmed)
        }
        if musicCDNOnly && !lower.contains("mzstatic.com") { return nil }
        guard lower.hasPrefix("https://") else { return nil }
        return URL(string: trimmed)
    }

    private func releaseYear(_ raw: String?) -> String {
        guard let raw, raw.count >= 4 else { return "" }
        return String(raw.prefix(4))
    }
    
    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 0) {
                    heroSection
                    actionButtons.padding(.top, 20).padding(.horizontal, 20)
                    if !projects.isEmpty || !spotlightRows.isEmpty {
                        artistSpotlight.padding(.top, 28)
                    }
                    popularTracksSection.padding(.top, 32)
                    latestDropsSection.padding(.top, 32)
                    
                    // Extra padding for bottom stats bar
                    Spacer().frame(height: 120)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .ignoresSafeArea(edges: .top)
            .animation(nil, value: tracks.count) // Prevent layout animation glitches
            
            // Floating Stats Bar at bottom
            statsBar
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Circle())
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    Button { HapticManager.shared.impact(style: .light) } label: {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                    Button {
                        isFollowing.toggle()
                        HapticManager.shared.impact(style: .medium)
                    } label: {
                        Text(isFollowing ? "Following" : "Follow")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(accentRed.opacity(0.2))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(accentRed, lineWidth: 1)
                            )
                    }
                    Button { HapticManager.shared.impact(style: .light) } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                }
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if let url = preferredHeroArtworkURL {
                heroImageURL = url
            }
            await loadTracks()
        }
        .onDisappear {
            AudioPreviewPlayer.shared.stop()
        }
        .sheet(isPresented: $showPlusPaywall) {
            MyChannelPlusView()
        }
    }
    
    // MARK: - Hero

    private var headerVideoResource: String? {
        guard !reduceMotion else { return nil }
        // Header video is $haun Da Don only — never show on Baby Ju or other Apple Music artists.
        guard artist.id == FeaturedFriendArtist.shaunDaDonLocalId else { return nil }
        guard let name = featuredFriend?.headerVideoName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return ShaunHeaderVideo.bundleURL(named: name) == nil ? nil : name
    }

    private var outNowTitle: String? {
        if let title = projects.first?.title.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        let known = featuredFriend?.knownReleaseTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return known.isEmpty ? nil : known
    }

    private var audienceLine: String? {
        if let friend = featuredFriend {
            let fans = friend.followerCount.trimmingCharacters(in: .whitespacesAndNewlines)
            let plays = friend.playCount.trimmingCharacters(in: .whitespacesAndNewlines)
            if fans.isEmpty && plays.isEmpty { return nil }
            if fans.isEmpty { return "\(plays) Plays" }
            if plays.isEmpty { return "\(fans) Followers" }
            return "\(fans) Followers • \(plays) Plays"
        }
        return "\(formatCount(Int.random(in: 1_000_000...5_000_000))) Followers • \(formatCount(Int.random(in: 10_000_000...100_000_000))) Plays"
    }

    private func friendStat(_ value: String?, fallback: String) -> String? {
        if let value {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return fallback
    }

    private var heroSection: some View {
        Group {
            if let resource = headerVideoResource {
                ShaunHeaderVideo(resourceName: resource)
                    .overlay(alignment: .bottom) {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.15), .black.opacity(0.82), .black],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            heroTitles
                        }
                    }
                    .accessibilityElement(children: .combine)
            } else {
                stillHero
            }
        }
    }

    private var stillHero: some View {
        ZStack(alignment: .bottomLeading) {
            if let url = heroImageURL {
                LiveTVHeroPhoto(url: url, reduceMotion: reduceMotion)
                    .frame(height: 420)
                    .clipped()
                    .accessibilityLabel("Artist photo")
            } else {
                LinearGradient(
                    colors: [Color(red: 0.15, green: 0.05, blue: 0.05), .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 420)
            }

            LinearGradient(
                colors: [.clear, .black.opacity(0.2), .black.opacity(0.8), .black],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 420)

            heroTitles
        }
        .frame(height: 420)
    }

    private var heroTitles: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = outNowTitle {
                FlickerOutNowLabel(projectTitle: title, reduceMotion: reduceMotion)
            }
            HStack(alignment: .center, spacing: 12) {
                Text(isKleanUpMan ? "Klean Up Man" : artist.name)
                    .font(isKleanUpMan ? .system(size: 40, weight: .black) : .custom("SnellRoundhand-Bold", size: 48))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)

                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20))
                    .foregroundColor(Color(red: 0.7, green: 0.2, blue: 0.2))
                    .background(Circle().fill(.white).frame(width: 10, height: 10))
            }

            if let audienceLine {
                Text(audienceLine)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.8))
            }

            heroTags
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 0)
    }

    private var heroTags: some View {
        HStack(spacing: 12) {
            if let friend = featuredFriend {
                let location = friend.location.trimmingCharacters(in: .whitespacesAndNewlines)
                if !location.isEmpty {
                    TagPill(text: location)
                }
                let genres = friend.genres.joined(separator: " • ")
                if !genres.isEmpty {
                    TagPill(text: genres)
                }
            } else {
                TagPill(text: "Flint, MI")
                TagPill(text: "Hip-Hop • Underground")
            }
        }
        .padding(.top, 4)
    }
    
    // MARK: - Action Buttons
    
    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button(action: {
                let fallbackArt = URL(string: artist.artworkUrl ?? "")
                let spotlight = spotlightRows.map(\.track)
                let spotlightIds = Set(spotlight.map(\.id))
                let ordered = spotlight + tracks.filter { !spotlightIds.contains($0.id) }
                let items: [PreviewQueueItem] = ordered.compactMap { s in
                    guard let p = s.previewUrl, let u = URL(string: p) else { return nil }
                    let art = URL(string: s.artworkUrl ?? "") ?? fallbackArt
                    return PreviewQueueItem(trackId: String(s.id), url: u, title: s.title, artist: s.artist, artworkURL: art)
                }
                if !items.isEmpty { AudioPreviewPlayer.shared.queueAndPlay(items) }
                HapticManager.shared.impact(style: .medium)
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text("Play All")
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(
                            LinearGradient(
                                colors: [accentRed, Color(red: 0.6, green: 0.1, blue: 0.1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
            }
            
            Button(action: {
                isFollowing.toggle()
                HapticManager.shared.impact(style: .medium)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 14))
                    Text("Follow")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(darkGray))
            }
            
            Button(action: { HapticManager.shared.impact(style: .light) }) {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 14))
                        .foregroundColor(accentRed)
                    Text("Support")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(darkGray))
            }
            
            Button(action: { HapticManager.shared.impact(style: .light) }) {
                HStack(spacing: 6) {
                    Text("$")
                        .font(.system(size: 16, weight: .bold))
                    Text("Share")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 12).fill(darkGray))
            }
        }
    }
    
    // MARK: - Newest projects

    private var artistSpotlight: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !projects.isEmpty {
                Text("Projects")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(projects) { project in
                            let year = releaseYear(project.releaseDate)
                            Button {
                                HapticManager.shared.impact(style: .medium)
                                openProject(project)
                                Task { await loadSpotlightAlbum(project) }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    AppAsyncImage(url: allowedArtwork(project.artworkUrl, musicCDNOnly: true)) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: {
                                        RoundedRectangle(cornerRadius: 12).fill(darkGray)
                                    }
                                    .frame(width: 132, height: 132)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(spotlightAlbumId == project.id ? AppTheme.Colors.primary : Color.clear, lineWidth: 2)
                                    )
                                    Text(project.title)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if !year.isEmpty {
                                        Text(year)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(.white.opacity(0.55))
                                    }
                                }
                                .frame(width: 132, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(year.isEmpty ? project.title : "\(project.title), \(year)")
                        }
                    }
                    .padding(.horizontal, 20)
                }

                HStack(alignment: .center, spacing: 14) {
                    AppAsyncImage(url: spotlightArtworkURL) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 12).fill(darkGray)
                    }
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(spotlightTitle)
                            .font(.system(size: 22, weight: .black))
                            .foregroundColor(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Text(spotlightDetail)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .accessibilityElement(children: .combine)
            } else if !spotlightRows.isEmpty {
                Text("Latest")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
            }

            if spotlightRows.isEmpty && loading {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 12) {
                    ForEach(spotlightRows) { row in
                        ArtistProfileTrackRowView(row: row, accentRed: accentRed, darkGray: darkGray)
                    }
                }
            }
        }
    }

    // MARK: - Popular Tracks

    /// Local pages list every pinned track. Catalog pages keep the short preview.
    private var popularTrackRows: [TrackRowData] {
        if featuredFriend?.isLocalOnly == true {
            return trackRowData
        }
        return Array(trackRowData.prefix(5))
    }
    
    private var popularTracksSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Popular Tracks")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                NavigationLink {
                    ArtistProfileAllTracksListView(
                        rows: trackRowData,
                        navigationTitle: "Popular Tracks",
                        accentRed: accentRed,
                        darkGray: darkGray
                    )
                } label: {
                    Text("See All")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(red: 0.8, green: 0.2, blue: 0.2))
                }
                .buttonStyle(.plain)
                .disabled(trackRowData.isEmpty)
                .opacity(trackRowData.isEmpty ? 0.35 : 1)
            }
            .padding(.horizontal, 20)
            
            if loading {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                VStack(spacing: 12) {
                    ForEach(popularTrackRows) { row in
                        ArtistProfileTrackRowView(row: row, accentRed: accentRed, darkGray: darkGray)
                    }
                }
            }
        }
    }
    
    // MARK: - Latest Drops
    
    private var latestDropsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Latest Drops")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                NavigationLink {
                    ArtistProfileAllTracksListView(
                        rows: latestTrackRowData,
                        navigationTitle: "Latest Drops",
                        accentRed: accentRed,
                        darkGray: darkGray
                    )
                } label: {
                    Text("View All")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(red: 0.8, green: 0.2, blue: 0.2))
                }
                .buttonStyle(.plain)
                .disabled(latestTrackRowData.isEmpty)
                .opacity(latestTrackRowData.isEmpty ? 0.35 : 1)
            }
            .padding(.horizontal, 20)
            
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(latestTrackRowData.prefix(6)) { row in
                        AppAsyncImage(url: row.artworkURL) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(darkGray)
                                .overlay(
                                    Image(systemName: "music.note")
                                        .font(.system(size: 20))
                                        .foregroundColor(.white.opacity(0.3))
                                )
                        }
                        .frame(width: 160, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture {
                            if let p = row.track.previewUrl, let u = URL(string: p) {
                                AudioPreviewPlayer.shared.play(url: u, trackId: String(row.track.id), title: row.track.title, artist: row.track.artist, artworkURL: row.artworkURL)
                                HapticManager.shared.impact(style: .medium)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
    
    // MARK: - Stats Bar (edge-to-edge bottom dock)
    
    private var statsBar: some View {
        VStack(spacing: 0) {
            // Subtle top divider
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)
            
            HStack(spacing: 0) {
                // Fans
                VStack(spacing: 3) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.5))
                    Text(friendStat(featuredFriend?.followerCount, fallback: "125K") ?? "—")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .contentTransition(.numericText())
                    Text("Fans")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)

                if let monthly = friendStat(featuredFriend?.monthlyListeners, fallback: "420K") {
                    Rectangle()
                        .fill(Color.white.opacity(0.1))
                        .frame(width: 0.5, height: 32)

                    VStack(spacing: 3) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.5))
                        Text(monthly)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .contentTransition(.numericText())
                        Text("Monthly Listeners")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
                
                // Divider
                Rectangle()
                    .fill(Color.white.opacity(0.1))
                    .frame(width: 0.5, height: 32)
                
                // Subscribe CTA — StoreKit monthly Plus (com.mychannel.plus.monthly)
                Button {
                    HapticManager.shared.impact(style: .medium)
                    if storeKit.isPlusSubscriber {
                        AppActions.openManageSubscriptions(nil)
                    } else {
                        showPlusPaywall = true
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(storeKit.isPlusSubscriber ? "Subscribed" : "Subscribe")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                        Text(storeKit.isPlusSubscriber ? "Plus+" : "$4.99/mo")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [accentRed, Color(red: 0.6, green: 0.1, blue: 0.1)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                    .padding(.horizontal, 12)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(storeKit.isPlusSubscriber ? "MyChannel Plus subscribed. Manage subscription." : "Subscribe to MyChannel Plus for $4.99 a month")
            }
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .background(
            Color(white: 0.06)
                .overlay(
                    Color.white.opacity(0.03)
                )
                .ignoresSafeArea(edges: .bottom)
        )
    }
    
    // MARK: - Helpers

    /// Front-of-row project order (iTunes returns newest release first; we pin signature projects).
    private static let pinnedProjectTitlesByArtistId: [Int: [String]] = [
        1_649_723_396: ["27 Nights"] // Baby Ju
    ]

    private static func orderedProjects(_ albums: [CatalogAlbum], artistId: Int) -> [CatalogAlbum] {
        let byNewest = albums.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
        guard let pins = pinnedProjectTitlesByArtistId[artistId], !pins.isEmpty else {
            return byNewest
        }
        var remaining = byNewest
        var front: [CatalogAlbum] = []
        for needle in pins {
            let key = needle.lowercased()
            guard let idx = remaining.firstIndex(where: { $0.title.lowercased().contains(key) }) else { continue }
            front.append(remaining.remove(at: idx))
        }
        return front + remaining
    }
    
    private func loadTracks() async {
        if applyLocalCatalogIfNeeded() { return }
        var lookupId = artist.id
        if lookupId == 0,
           let match = try? await MusicCatalogService.shared.searchArtists(term: artist.name, limit: 1).first {
            lookupId = match.id
        }
        async let albumLookup = MusicCatalogService.shared.albumsForArtist(artistId: lookupId, limit: 200)
        async let songLookup = MusicCatalogService.shared.topTracksForArtist(artistId: lookupId, limit: 200)
        let albums = (try? await albumLookup) ?? []
        let results = (try? await songLookup) ?? []

        tracks = results
        let artistFallbackArt = allowedArtwork(artist.artworkUrl)
        trackRowData = Self.buildTrackRows(
            from: results,
            artistFallbackArt: artistFallbackArt,
            trendingIndex: 2,
            formatCount: formatCount
        )
        let byNewest = results.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
        latestTrackRowData = Self.buildTrackRows(
            from: byNewest,
            artistFallbackArt: artistFallbackArt,
            trendingIndex: nil,
            formatCount: formatCount
        )
        if heroImageURL == nil {
            let nameNorm = artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let leadArt = byNewest.first { track in
                track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == nameNorm
            }
            let pick = leadArt ?? byNewest.first
            if let url = allowedArtwork(pick?.artworkUrl) {
                heroImageURL = url
            }
        }

        let ownAlbums = albums.filter { $0.artistId == lookupId }
        projects = Array(Self.orderedProjects(ownAlbums, artistId: lookupId).prefix(8))
        if let newest = projects.first {
            openProject(newest)
            await loadSpotlightAlbum(newest)
        } else {
            spotlightAlbumId = nil
            spotlightTitle = ""
            spotlightDetail = ""
            spotlightArtworkURL = nil
            spotlightRows = Array(latestTrackRowData.prefix(8))
        }
        loading = false
    }

    /// His page only: the four channel videos, newest first, plus the two Murakulous features.
    private func applyLocalCatalogIfNeeded() -> Bool {
        guard let friend = featuredFriend, friend.isLocalOnly, !friend.localTracks.isEmpty else { return false }
        let rows: [TrackRowData] = friend.localTracks.enumerated().map { index, item in
            TrackRowData(
                id: item.id,
                track: item.song(artistId: friend.appleMusicId),
                rank: index + 1,
                playCount: item.viewCount,
                duration: item.duration,
                isTrending: false,
                artworkURL: allowedArtwork(item.artworkURL),
                credit: item.credit
            )
        }
        tracks = rows.map(\.track)
        trackRowData = rows
        latestTrackRowData = rows
        projects = []
        spotlightAlbumId = nil
        spotlightTitle = ""
        spotlightDetail = ""
        spotlightArtworkURL = nil
        spotlightRows = []
        loading = false
        return true
    }

    private func openProject(_ album: CatalogAlbum) {
        spotlightAlbumId = album.id
        spotlightTitle = album.title
        let year = releaseYear(album.releaseDate)
        spotlightDetail = year
        spotlightArtworkURL = allowedArtwork(album.artworkUrl, musicCDNOnly: true)
        spotlightRows = []
    }

    private func loadSpotlightAlbum(_ album: CatalogAlbum) async {
        let albumId = album.id
        guard let albumTracks = try? await MusicCatalogService.shared.topTracksForAlbum(collectionId: albumId),
              !albumTracks.isEmpty else { return }
        guard spotlightAlbumId == albumId else { return }
        let art = allowedArtwork(albumTracks.first?.artworkUrl, musicCDNOnly: true) ?? allowedArtwork(album.artworkUrl, musicCDNOnly: true)
        spotlightArtworkURL = art
        spotlightTitle = album.title
        let year = releaseYear(album.releaseDate)
        spotlightDetail = year.isEmpty ? "\(albumTracks.count) songs" : "\(albumTracks.count) songs · \(year)"
        spotlightRows = Self.buildTrackRows(
            from: albumTracks,
            artistFallbackArt: art,
            trendingIndex: 0,
            formatCount: formatCount
        )
    }
    
    private func formatCount(_ n: Int) -> String {
        if n >= 1_000_000 {
            let m = Double(n) / 1_000_000.0
            return String(format: "%.1fM", m)
        } else if n >= 1_000 {
            let k = Double(n) / 1_000.0
            return String(format: "%.0fK", k)
        }
        return "\(n)"
    }
    
    /// Stable row models for popular (iTunes order) and latest (newest `releaseDate` first).
    private static func buildTrackRows(
        from results: [CatalogSong],
        artistFallbackArt: URL?,
        trendingIndex: Int?,
        formatCount: (Int) -> String
    ) -> [TrackRowData] {
        results.enumerated().map { index, track in
            let trackArt: URL? = {
                if let art = track.artworkUrl, !art.isEmpty, let url = URL(string: art) { return url }
                return artistFallbackArt
            }()
            return TrackRowData(
                id: track.id,
                track: track,
                rank: index + 1,
                playCount: formatCount(Int.random(in: 800_000...3_000_000)),
                duration: "\(Int.random(in: 2...4)):\(String(format: "%02d", Int.random(in: 10...59)))",
                isTrending: trendingIndex.map { $0 == index } ?? false,
                artworkURL: trackArt
            )
        }
    }
}

// MARK: - Track row + full list (See All / View All)

private struct ArtistProfileTrackRowView: View {
    let row: TrackRowData
    let accentRed: Color
    let darkGray: Color
    
    var body: some View {
        HStack(spacing: 14) {
            AppAsyncImage(url: row.artworkURL) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.1))
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.3))
                    )
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            
            Text("\(row.rank)")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white.opacity(0.5))
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(row.track.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    
                    if row.isTrending {
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10))
                            Text("Trending")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(accentRed)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(accentRed.opacity(0.2)))
                    }
                }

                if let credit = row.credit, !credit.isEmpty {
                    Text(credit)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                
                HStack(spacing: 4) {
                    if !row.playCount.isEmpty {
                        Text(row.playCount)
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 6))
                        Text("•  \(row.duration)")
                    } else {
                        Text(row.duration)
                    }
                }
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.5))
            }
            
            Spacer()
            
            HStack(spacing: 16) {
                Button { HapticManager.shared.impact(style: .light) } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }
                
                TrackPlayButton(
                    trackId: String(row.track.id),
                    previewUrl: row.track.previewUrl,
                    title: row.track.title,
                    artist: row.track.artist,
                    artworkURL: row.artworkURL
                )
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(darkGray)
                .padding(.horizontal, 10)
        )
    }
}

private struct ArtistProfileAllTracksListView: View {
    let rows: [TrackRowData]
    let navigationTitle: String
    let accentRed: Color
    let darkGray: Color
    
    var body: some View {
        Group {
            if rows.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 44))
                        .foregroundColor(.white.opacity(0.35))
                    Text("No Songs")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Could not load tracks for this artist.")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("No songs. Could not load tracks for this artist.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(rows) { row in
                            ArtistProfileTrackRowView(row: row, accentRed: accentRed, darkGray: darkGray)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

// MARK: - Stat Card

private struct StatCard: View {
    let icon: String
    let label: String
    let value: String
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundColor(.white.opacity(0.6))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                Text(value)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(white: 0.12))
        )
    }
}

// MARK: - Local header video ($haun Da Don)

private struct ShaunHeaderVideo: View {
    let resourceName: String
    @State private var player: AVPlayer?
    @State private var aspect: CGFloat = 9.0 / 16.0
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        Color.black
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                if let player {
                    ShaunHeaderPlayerLayer(player: player)
                }
            }
            .overlay {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let cycle = timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 3.4)
                    TVScanlines()
                        .offset(y: CGFloat(cycle / 3.4) * 14)
                }
                .allowsHitTesting(false)
            }
            .clipped()
            .accessibilityLabel("Header video")
            .onDisappear { stop() }
            .task(id: resourceName) {
                start()
                await followAspect()
            }
    }

    static func bundleURL(named name: String) -> URL? {
        for ext in ["MOV", "mov", "mp4", "m4v"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) {
                return url
            }
        }
        return nil
    }

    private func start() {
        guard player == nil, let url = Self.bundleURL(named: resourceName) else {
            player?.play()
            return
        }
        let item = AVPlayerItem(url: url)
        item.preferredMaximumResolution = CGSize(width: 1920, height: 1920)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.volume = 0
        player.actionAtItemEnd = .none
        self.player = player
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }
        player.play()
    }

    private func stop() {
        player?.pause()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        self.endObserver = nil
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func followAspect() async {
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard let item = player?.currentItem else { return }
        guard let ratio = await displayRatio(for: item) else { return }
        if abs(ratio - aspect) > 0.01 {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                aspect = ratio
            }
        }
    }

    private func displayRatio(for item: AVPlayerItem) async -> CGFloat? {
        if let track = try? await item.asset.loadTracks(withMediaType: .video).first {
            let natural = try? await track.load(.naturalSize)
            let transform = try? await track.load(.preferredTransform)
            if let natural, let transform {
                let rect = CGRect(origin: .zero, size: natural).applying(transform)
                let width = abs(rect.width)
                let height = abs(rect.height)
                if width > 1, height > 1 {
                    return clampAspect(width / height)
                }
            }
        }
        let presented = item.presentationSize
        if presented.width > 1, presented.height > 1 {
            return clampAspect(presented.width / presented.height)
        }
        return nil
    }

    private func clampAspect(_ ratio: CGFloat) -> CGFloat {
        guard ratio.isFinite, ratio > 0.2 else { return 9.0 / 16.0 }
        return min(max(ratio, 9.0 / 16.0), 21.0 / 9.0)
    }
}

private struct ShaunHeaderPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> ShaunHeaderPlayerHost {
        let view = ShaunHeaderPlayerHost()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: ShaunHeaderPlayerHost, context: Context) {
        uiView.playerLayer.videoGravity = .resizeAspectFill
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    static func dismantleUIView(_ uiView: ShaunHeaderPlayerHost, coordinator: ()) {
        uiView.playerLayer.player?.pause()
        uiView.playerLayer.player = nil
    }
}

private final class ShaunHeaderPlayerHost: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
