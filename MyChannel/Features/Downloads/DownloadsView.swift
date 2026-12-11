import SwiftUI

struct DownloadsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var offlineService = OfflineDownloadService.shared
    @StateObject private var mlService = DownloadMLService.shared
    @StateObject private var subscriptionService = SubscriptionService.shared
    @ObservedObject private var storeKit = StoreKitService.shared
    @ObservedObject private var network = NetworkManager.shared
    @ObservedObject private var watchProgress = WatchProgressService.shared
    @State private var showingSettings = false
    @State private var showingUpgrade = false

    // YouTube-parity interactions
    @State private var showingSearchBar = false
    @State private var searchText = ""
    @State private var sortOrder: DownloadSortOrder = .recent
    @State private var downloadingRecommendedIds: Set<String> = []
    @State private var showingDeleteAllAlert = false
    @State private var shareItems: [Any]?
    @State private var snackbarTitle: String?
    @State private var libraryFilter: LibraryFilter = .all

    enum LibraryFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case videos = "Videos"
        case playlists = "Playlists"
        case smart = "Smart"
        var id: String { rawValue }
    }

    enum DownloadSortOrder: String, CaseIterable, Identifiable {
        case recent = "Recently added"
        case oldest = "Oldest first"
        case title = "Title (A–Z)"
        case size = "Largest first"

        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .recent: return "clock"
            case .oldest: return "clock.arrow.circlepath"
            case .title: return "textformat"
            case .size: return "internaldrive"
            }
        }
    }

    private var completedDownloads: [OfflineDownload] {
        offlineService.completedDownloads
    }

    private var inProgressDownloads: [OfflineDownload] {
        offlineService.inProgressDownloads
    }

    private var failedDownloads: [OfflineDownload] {
        offlineService.failedDownloads
    }

    private var hasAnyDownloads: Bool {
        !completedDownloads.isEmpty || !inProgressDownloads.isEmpty || !failedDownloads.isEmpty
    }

    private var showsPlusPaywall: Bool {
        AppConfig.Features.enableSubscriptions
            && !subscriptionService.isPlusSubscriber
            && !storeKit.isPremium
            && !storeKit.isPlusSubscriber
    }

    private var filteredDownloads: [OfflineDownload] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = query.isEmpty ? offlineService.standaloneDownloads : offlineService.standaloneDownloads.filter {
            $0.title.lowercased().contains(query) || $0.channelName.lowercased().contains(query)
        }
        return sortedDownloads(base)
    }

    private var visibleInProgress: [OfflineDownload] {
        filteredByLibrary(inProgressDownloads)
    }

    private var visibleFailed: [OfflineDownload] {
        filteredByLibrary(failedDownloads)
    }

    private func filteredByLibrary(_ items: [OfflineDownload]) -> [OfflineDownload] {
        switch libraryFilter {
        case .all, .videos:
            return libraryFilter == .videos
                ? items.filter { $0.source != .smart && $0.playlistId == nil }
                : items
        case .playlists:
            return items.filter { $0.source == .playlist || $0.playlistId != nil }
        case .smart:
            return items.filter { $0.source == .smart }
        }
    }

    private func sortedDownloads(_ items: [OfflineDownload]) -> [OfflineDownload] {
        switch sortOrder {
        case .recent: return items.sorted { $0.downloadedAt > $1.downloadedAt }
        case .oldest: return items.sorted { $0.downloadedAt < $1.downloadedAt }
        case .title:  return items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .size:   return items.sorted { $0.fileSize > $1.fileSize }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.black
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    YouTubeDownloadsHeader(
                        onBack: { dismiss() },
                        onSearch: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                showingSearchBar.toggle()
                                if !showingSearchBar { searchText = "" }
                            }
                            HapticManager.shared.impact(style: .light)
                        },
                        onSettings: { showingSettings = true },
                        searchActive: showingSearchBar,
                        moreMenu: { AnyView(moreMenu) }
                    )

                    if !offlineService.isNetworkSatisfied {
                        OfflineWatchBanner()
                    }

                    if showsPlusPaywall {
                        DownloadsPlusPaywallView {
                            showingUpgrade = true
                        }
                    } else if !hasAnyDownloads {
                        emptyDownloadsState
                    } else {
                        downloadsContent
                    }
                }

                if let snackbarTitle {
                    YouTubeDownloadSnackBar(
                        title: snackbarTitle,
                        onAction: { self.snackbarTitle = nil },
                        onDismiss: { self.snackbarTitle = nil }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) {
                DownloadSettingsView()
            }
            .sheet(isPresented: $showingUpgrade) {
                MyChannelPlusView()
            }
            .sheet(isPresented: Binding(
                get: { shareItems != nil },
                set: { if !$0 { shareItems = nil } }
            )) {
                if let items = shareItems {
                    NativeShareSheet(items: items)
                }
            }
            .alert("Delete all downloads", isPresented: $showingDeleteAllAlert) {
                Button("Cancel", role: .cancel) { }
                Button("Delete All", role: .destructive) {
                    deleteAllDownloads()
                }
            } message: {
                Text("Remove all downloaded videos? This frees up \(ByteCountFormatter.string(fromByteCount: offlineService.usedStorage, countStyle: .file)).")
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await loadContent()
            await offlineService.runSmartDownloadsIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineDownloadDidQueue)) { note in
            let title = (note.object as? OfflineDownload)?.title
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                snackbarTitle = title.map { "Downloading “\($0)”" } ?? "Downloading video"
            }
            Task {
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        snackbarTitle = nil
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .offlineDownloadDidComplete)) { note in
            let title = (note.object as? OfflineDownload)?.title
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                snackbarTitle = title.map { "Downloaded “\($0)”" } ?? "Download complete"
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Picker("Sort by", selection: $sortOrder) {
                ForEach(DownloadSortOrder.allCases) { order in
                    Label(order.rawValue, systemImage: order.systemImage).tag(order)
                }
            }

            Divider()

            Button {
                showingSettings = true
            } label: {
                Label("Download settings", systemImage: "gearshape")
            }

            if !offlineService.expiringSoonDownloads.isEmpty || !offlineService.expiredDownloads.isEmpty {
                Button {
                    Task { await offlineService.renewAllExpiringAndExpired() }
                    HapticManager.shared.impact(style: .medium)
                } label: {
                    Label("Renew expiring downloads", systemImage: "arrow.clockwise")
                }
            }

            if hasAnyDownloads {
                Button(role: .destructive) {
                    showingDeleteAllAlert = true
                } label: {
                    Label("Delete all downloads", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
        }
        .accessibilityLabel("More options")
    }

    // MARK: - Load Content

    private func loadContent() async {
        offlineService.updateStorageInfo()
        await mlService.fetchRecommendedDownloads(limit: 10)
    }

    // MARK: - Empty Downloads State

    private var emptyDownloadsState: some View {
        ScrollView {
            VStack(spacing: 32) {
                Spacer()
                    .frame(height: 60)

                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 80, height: 80)
                        Image(systemName: "arrow.down")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundColor(.black)
                    }

                    Text("No downloads yet")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)

                    Text("Videos you download appear here")
                        .font(.system(size: 15))
                        .foregroundColor(.gray)
                }

                if !mlService.recommendedDownloads.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Recommended downloads")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)

                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 20)

                        ForEach(mlService.recommendedDownloads.prefix(5)) { video in
                            recommendedDownloadRow(video)
                        }
                    }
                }

                Spacer()
            }
        }
        .refreshable { await loadContent() }
    }

    // MARK: - Downloads Content

    private var downloadsContent: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if showingSearchBar {
                    searchBar
                }

                storageHeader

                if offlineService.downloadOnlyOnWiFi
                    && offlineService.isOnCellularConnection
                    && !offlineService.allowCellularDownloadsThisSession
                    && !offlineService.inProgressDownloads.isEmpty {
                    cellularPausedBanner
                }

                libraryFilterChips

                if !offlineService.expiringSoonDownloads.isEmpty || !offlineService.expiredDownloads.isEmpty {
                    expiringBanner
                }

                Divider()
                    .background(Color.white.opacity(0.1))
                    .padding(.vertical, 8)

                if libraryFilter != .videos && libraryFilter != .smart,
                   !offlineService.playlistPacks.isEmpty && searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    playlistPacksSection
                }

                if libraryFilter != .videos && libraryFilter != .playlists,
                   !offlineService.smartDownloads.isEmpty && searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    smartDownloadsSection
                }

                // In-progress downloads (YouTube shows active downloads at the top)
                if !visibleInProgress.isEmpty {
                    HStack {
                        Text("Downloading")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(visibleInProgress.count)")
                            .font(.system(size: 14))
                            .foregroundColor(.gray)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    ForEach(visibleInProgress) { download in
                        activeDownloadRow(download)
                    }

                    Divider()
                        .background(Color.white.opacity(0.1))
                        .padding(.vertical, 8)
                }

                if !visibleFailed.isEmpty {
                    HStack {
                        Text("Failed")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(visibleFailed.count)")
                            .font(.system(size: 14))
                            .foregroundColor(.gray)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    ForEach(visibleFailed) { download in
                        failedDownloadRow(download)
                    }

                    Divider()
                        .background(Color.white.opacity(0.1))
                        .padding(.vertical, 8)
                }

                if libraryFilter == .playlists || libraryFilter == .smart {
                    EmptyView()
                } else {
                HStack {
                    Text("Your downloads")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)

                    Spacer()

                    Text("\(filteredDownloads.count) video\(filteredDownloads.count == 1 ? "" : "s")")
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                if filteredDownloads.isEmpty && !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    noSearchResults
                } else {
                    ForEach(filteredDownloads) { download in
                        downloadedVideoRow(download)
                    }
                }
                } // libraryFilter videos/all

                if network.isConnected,
                   !mlService.recommendedDownloads.isEmpty && searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Recommended downloads")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)

                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 32)
                        .padding(.bottom, 8)

                        ForEach(mlService.recommendedDownloads) { video in
                            recommendedDownloadRow(video)
                        }
                    }
                }
            }
        }
        .refreshable { await loadContent() }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(.gray)

            TextField("Search downloads", text: $searchText)
                .font(.system(size: 15))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(.gray)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08))
        .cornerRadius(10)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var noSearchResults: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 36))
                .foregroundColor(.gray)
            Text("No downloads found")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
            Text("Try a different search")
                .font(.system(size: 14))
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: - Storage Header

    private var cellularPausedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .foregroundColor(.white)
            Text("Downloads paused. Waiting for Wi-Fi.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)
            Spacer()
            Button("Resume") {
                Task { await offlineService.resumeDownloadsOverCellular() }
                HapticManager.shared.impact(style: .medium)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white)
            .clipShape(Capsule())
            .accessibilityLabel("Resume downloads over cellular")
        }
        .padding(14)
        .background(Color.white.opacity(0.08))
        .cornerRadius(12)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private var libraryFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases) { filter in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            libraryFilter = filter
                        }
                        HapticManager.shared.impact(style: .light)
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(libraryFilter == filter ? .black : .white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(libraryFilter == filter ? Color.white : Color.white.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .accessibilityLabel(filter.rawValue)
                    .accessibilityAddTraits(libraryFilter == filter ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    private var expiringBanner: some View {
        let expiring = offlineService.expiringSoonDownloads.count
        let expired = offlineService.expiredDownloads.count
        let message: String = {
            if expired > 0 && expiring > 0 {
                return "\(expired) expired · \(expiring) expire soon"
            }
            if expired > 0 {
                return expired == 1 ? "1 download expired" : "\(expired) downloads expired"
            }
            return expiring == 1 ? "1 download expires soon" : "\(expiring) downloads expire soon"
        }()

        return HStack {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundColor(.white)
            Text(message)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
            Spacer()
            Button("Renew") {
                Task { await offlineService.renewAllExpiringAndExpired() }
                HapticManager.shared.impact(style: .medium)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white)
            .clipShape(Capsule())
            .accessibilityLabel("Renew expiring downloads")
        }
        .padding(14)
        .background(Color.white.opacity(0.08))
        .cornerRadius(12)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private var playlistPacksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Playlists")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.top, 8)

            ForEach(offlineService.playlistPacks) { pack in
                Button {
                    playPlaylistPack(pack)
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            ForEach(Array(pack.items.prefix(3).enumerated()), id: \.offset) { index, item in
                                AppAsyncImage(url: URL(string: item.thumbnailURL)) { image in
                                    image.resizable().scaledToFill()
                                        .thumbnailCrop(width: 72, height: 42, cornerRadius: 6)
                                } placeholder: {
                                    Rectangle().fill(Color.white.opacity(0.08))
                                        .frame(width: 72, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .offset(x: CGFloat(index) * 8, y: CGFloat(index) * 4)
                            }
                        }
                        .frame(width: 96, height: 54, alignment: .leading)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(pack.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text("\(pack.videoCount) videos • \(ByteCountFormatter.string(fromByteCount: pack.totalSize, countStyle: .file))")
                                .font(.system(size: 13))
                                .foregroundColor(.gray)
                        }
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(pack.title), \(pack.videoCount) videos")
            }

            Divider()
                .background(Color.white.opacity(0.1))
                .padding(.vertical, 8)
        }
    }

    private var smartDownloadsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Smart downloads")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Text("Auto")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Text("Videos we think you'll watch, downloaded over Wi-Fi")
                .font(.system(size: 13))
                .foregroundColor(.gray)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

            ForEach(offlineService.smartDownloads) { download in
                downloadedVideoRow(download)
            }

            Divider()
                .background(Color.white.opacity(0.1))
                .padding(.vertical, 8)
        }
    }

    private var storageHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 20))
                    .foregroundColor(.gray)

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(ByteCountFormatter.string(fromByteCount: offlineService.usedStorage, countStyle: .file)) used of \(ByteCountFormatter.string(fromByteCount: offlineService.maxStorageLimit, countStyle: .file))")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)

                    ProgressView(value: Double(offlineService.usedStorage) / Double(max(offlineService.maxStorageLimit, 1)))
                        .tint(.white)
                }

                Spacer()

                Button {
                    showingSettings = true
                } label: {
                    Text("Manage")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                }
                .accessibilityLabel("Manage downloads")
            }

            if !offlineService.inProgressDownloads.isEmpty {
                HStack(spacing: 8) {
                    if offlineService.downloads.contains(where: { $0.status == .paused }) {
                        Button {
                            Task { await offlineService.resumeAllPaused() }
                            HapticManager.shared.impact(style: .medium)
                        } label: {
                            Label("Resume all", systemImage: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .clipShape(Capsule())
                        }
                        .accessibilityLabel("Resume all downloads")
                    }
                    if offlineService.downloads.contains(where: { $0.status == .downloading }) {
                        Button {
                            Task { await offlineService.pauseAllInProgress() }
                            HapticManager.shared.impact(style: .medium)
                        } label: {
                            Label("Pause all", systemImage: "pause.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        .accessibilityLabel("Pause all downloads")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !completedDownloads.filter({ !$0.isExpired }).isEmpty {
                Button {
                    playAllDownloads()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Play all")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Play all downloads")
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Active (In-Progress) Download Row

    private func activeDownloadRow(_ download: OfflineDownload) -> some View {
        HStack(spacing: 12) {
            ZStack {
                AppAsyncImage(url: URL(string: download.thumbnailURL)) { image in
                    image.resizable().scaledToFill()
                        .thumbnailCrop(width: 160, height: 90, cornerRadius: 8)
                } placeholder: {
                    Rectangle().fill(Color.gray.opacity(0.3))
                        .frame(width: 160, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .overlay(Color.black.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .bottom) {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: geo.size.width * max(0.02, download.progress), height: 3)
                    }
                    .frame(height: 3)
                }

                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.3), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: max(0.04, download.progress))
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(download.progress * 100))%")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .contentTransition(.numericText())
                }
                .frame(width: 40, height: 40)
            }
            .frame(width: 160, height: 90)

            VStack(alignment: .leading, spacing: 6) {
                Text(download.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(activeStatusText(download))
                    .font(.system(size: 13))
                    .foregroundColor(.gray)
                    .contentTransition(.numericText())
            }

            Spacer()

            if download.status == .paused {
                Button {
                    Task { await offlineService.resumeDownload(download.id) }
                    HapticManager.shared.impact(style: .medium)
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Resume download of \(download.title)")
            } else {
                Button {
                    Task { await offlineService.pauseDownload(download.id) }
                    HapticManager.shared.impact(style: .light)
                } label: {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.gray)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Pause download of \(download.title)")
            }

            Button {
                Task { await offlineService.cancelDownload(download.id) }
                HapticManager.shared.impact(style: .light)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.gray)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Cancel download of \(download.title)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture { playPartialDownload(download) }
        .contextMenu {
            Button {
                playPartialDownload(download)
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            if download.status == .paused {
                Button {
                    Task { await offlineService.resumeDownload(download.id) }
                } label: {
                    Label("Resume", systemImage: "play.circle")
                }
            } else {
                Button {
                    Task { await offlineService.pauseDownload(download.id) }
                } label: {
                    Label("Pause", systemImage: "pause.circle")
                }
            }
            Button(role: .destructive) {
                Task { await offlineService.cancelDownload(download.id) }
            } label: {
                Label("Cancel download", systemImage: "xmark")
            }
        }
        .accessibilityHint("Plays the video while it downloads")
    }

    private func activeStatusText(_ download: OfflineDownload) -> String {
        let bytes = download.progressByteLabel
        switch download.status {
        case .queued: return bytes.isEmpty ? "Waiting…" : "Waiting… \(bytes)"
        case .paused: return bytes.isEmpty ? "Paused" : "Paused · \(bytes)"
        default:
            if bytes.isEmpty {
                return "Downloading… \(Int(download.progress * 100))%"
            }
            return "Downloading… \(bytes)"
        }
    }

    private func failedDownloadRow(_ download: OfflineDownload) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: download.thumbnailURL)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(Color.gray.opacity(0.3))
            }
            .frame(width: 168, height: 94)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 6) {
                Text(download.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text("Couldn't download")
                    .font(.system(size: 13))
                    .foregroundColor(.red.opacity(0.85))
            }

            Spacer()

            Button {
                Task {
                    let retryVideo = Video(
                        id: download.videoId,
                        title: download.title,
                        description: "",
                        thumbnailURL: download.thumbnailURL,
                        videoURL: download.remoteVideoURL,
                        duration: download.duration,
                        viewCount: 0,
                        likeCount: 0,
                        creator: .defaultUser,
                        category: .entertainment
                    )
                    try? await offlineService.downloadVideo(retryVideo, quality: download.quality)
                }
                HapticManager.shared.impact(style: .medium)
            } label: {
                Text("Retry")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white)
                    .cornerRadius(16)
            }
            .accessibilityLabel("Retry download of \(download.title)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Downloaded Video Row

    private func downloadedVideoRow(_ download: OfflineDownload) -> some View {
        Button {
            if download.isExpired {
                Task { await offlineService.renewDownload(download.id) }
                HapticManager.shared.impact(style: .medium)
            } else {
                playDownload(download)
            }
        } label: {
            HStack(spacing: 12) {
                AppAsyncImage(url: URL(string: download.thumbnailURL)) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .thumbnailCrop(width: 160, height: 90, cornerRadius: 8)
                } placeholder: {
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 160, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(formatDuration(download.duration))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.85))
                        .cornerRadius(4)
                        .padding(6)
                }
                .overlay {
                    if download.isExpired {
                        ZStack {
                            Color.black.opacity(0.45)
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .overlay(alignment: .bottom) {
                    watchProgressBar(for: download.videoId)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(download.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !download.channelName.isEmpty {
                        Text(download.channelName)
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }

                    HStack(spacing: 4) {
                        Image(systemName: download.isExpired ? "exclamationmark.circle" : "arrow.down.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(download.isExpired ? .orange : .white.opacity(0.7))
                        Text(download.expirationLabel)
                            .font(.system(size: 13))
                            .foregroundColor(download.isExpired ? .orange : .gray)
                    }
                    .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(ByteCountFormatter.string(fromByteCount: download.fileSize, countStyle: .file))
                            .font(.system(size: 12))
                            .foregroundColor(.gray)

                        Text("•")
                            .foregroundColor(.gray)

                        Text(download.quality.youtubePickerLabel)
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    }
                }

                Spacer()

                if download.isExpired {
                    Button {
                        Task { await offlineService.renewDownload(download.id) }
                        HapticManager.shared.impact(style: .medium)
                    } label: {
                        Text("Renew")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.white)
                            .clipShape(Capsule())
                    }
                    .accessibilityLabel("Renew download of \(download.title)")
                } else {
                    Menu {
                        Button {
                            playDownload(download)
                        } label: {
                            Label("Play", systemImage: "play.fill")
                        }

                        Button {
                            shareDownload(download)
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }

                        Divider()

                        Button(role: .destructive) {
                            Task {
                                try? await offlineService.deleteDownload(download.id)
                            }
                            HapticManager.shared.notification(type: .warning)
                        } label: {
                            Label("Remove download", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.gray)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("More options for \(download.title)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !download.isExpired {
                Button {
                    playDownload(download)
                } label: {
                    Label("Play", systemImage: "play.fill")
                }
                Button {
                    shareDownload(download)
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    Task { await offlineService.renewDownload(download.id) }
                } label: {
                    Label("Renew", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                Task { try? await offlineService.deleteDownload(download.id) }
                HapticManager.shared.notification(type: .warning)
            } label: {
                Label("Remove download", systemImage: "trash")
            }
        }
        .accessibilityLabel(download.title)
        .accessibilityHint(download.isExpired ? "Expired. Double tap to renew." : "\(download.expirationLabel). Double tap to play.")
    }

    @ViewBuilder
    private func watchProgressBar(for videoId: String) -> some View {
        let fraction = watchProgress.progress[videoId]?.completionPct ?? 0
        if fraction > 0.02 && fraction < 0.95 {
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.red)
                    .frame(width: geo.size.width * fraction, height: 3)
                    .accessibilityHidden(true)
            }
            .frame(height: 3)
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(Int(duration), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%d:%02d", minutes, seconds)
    }

    // MARK: - Recommended Download Row

    private func recommendedDownloadRow(_ video: RecommendedDownload) -> some View {
        let isDownloading = downloadingRecommendedIds.contains(video.videoId)
        let isAlreadyDownloaded = offlineService.hasDownload(videoId: video.videoId)

        return VStack(spacing: 0) {
            Button {
                openRecommended(video)
            } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: video.thumbnailUrl)) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle()
                            .fill(Color.gray.opacity(0.3))
                    }
                    .frame(width: 168, height: 94)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .bottomTrailing) {
                        Text(video.formattedDuration)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.85))
                            .cornerRadius(4)
                            .padding(6)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(video.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(video.channelName)
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                            .lineLimit(1)

                        Text(video.formattedViewCount)
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    }

                    Spacer()

                    Button {
                        downloadRecommended(video)
                    } label: {
                        if isDownloading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .frame(width: 44, height: 44)
                        } else {
                            Image(systemName: isAlreadyDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.system(size: 24))
                                .foregroundColor(isAlreadyDownloaded ? .green : .white)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .disabled(isDownloading || isAlreadyDownloaded)
                    .accessibilityLabel(isAlreadyDownloaded ? "Downloaded" : "Download \(video.title)")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(video.title), \(video.channelName)")
        }
    }

    // MARK: - Actions

    private func playPartialDownload(_ download: OfflineDownload) {
        guard let url = offlineService.partialPlaybackURL(for: download.videoId) else { return }
        var video = offlineService.offlinePlaybackVideo(for: download.videoId)
        if video == nil {
            video = Video(
                id: download.videoId,
                title: download.title,
                description: "Downloading",
                thumbnailURL: download.thumbnailURL,
                videoURL: url.absoluteString,
                duration: download.duration,
                viewCount: 0,
                likeCount: 0,
                creator: User(
                    username: download.channelId.isEmpty ? "creator" : download.channelId,
                    displayName: download.channelName.isEmpty ? "Creator" : download.channelName,
                    email: ""
                ),
                category: .entertainment
            )
        }
        guard let video else { return }
        HapticManager.shared.impact(style: .light)
        dismiss()
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await MainActor.run {
                NotificationCenter.default.post(name: .openVideoFromHistory, object: video)
            }
        }
    }

    private func playPlaylistPack(_ pack: DownloadPlaylistPack) {
        let videos = pack.items.compactMap { offlineService.offlinePlaybackVideo(for: $0.videoId) }
        guard let first = videos.first else { return }
        HapticManager.shared.impact(style: .medium)
        dismiss()
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await MainActor.run {
                GlobalVideoPlayerManager.shared.playVideo(first, showFullscreen: true, queue: videos)
            }
        }
    }

    private func playAllDownloads() {
        let videos = offlineService.playableOfflineVideos()
        guard let first = videos.first else { return }
        HapticManager.shared.impact(style: .medium)
        dismiss()
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await MainActor.run {
                GlobalVideoPlayerManager.shared.playVideo(first, showFullscreen: true, queue: videos)
            }
        }
    }

    private func playDownload(_ download: OfflineDownload) {
        HapticManager.shared.impact(style: .light)

        guard let video = offlineService.offlinePlaybackVideo(for: download.videoId) else {
            // File missing — clean up the stale entry
            Task { try? await offlineService.deleteDownload(download.id) }
            return
        }

        // Dismiss first so the global player presents cleanly over the tab hierarchy.
        dismiss()
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await MainActor.run {
                NotificationCenter.default.post(name: .openVideoFromHistory, object: video)
            }
        }
    }

    private func shareDownload(_ download: OfflineDownload) {
        HapticManager.shared.impact(style: .light)
        guard let url = URL(string: "https://mychannel.live/watch?v=\(download.videoId)") else { return }
        shareItems = [download.title, url]
    }

    private func downloadRecommended(_ recommendation: RecommendedDownload) {
        guard !downloadingRecommendedIds.contains(recommendation.videoId) else { return }
        guard !offlineService.hasDownload(videoId: recommendation.videoId) else { return }

        downloadingRecommendedIds.insert(recommendation.videoId)
        HapticManager.shared.impact(style: .light)

        Task {
            defer { downloadingRecommendedIds.remove(recommendation.videoId) }
            do {
                let fullVideo = try await VideoService.shared.fetchVideo(id: recommendation.videoId)
                _ = try await offlineService.downloadVideoResolvingURL(fullVideo)
                HapticManager.shared.notification(type: .success)
            } catch {
                print("Recommended download failed: \(error.localizedDescription)")
                HapticManager.shared.notification(type: .error)
            }
        }
    }

    private func openRecommended(_ recommendation: RecommendedDownload) {
        HapticManager.shared.impact(style: .light)
        dismiss()
        Task {
            let resolved = try? await VideoService.shared.fetchVideo(id: recommendation.videoId)
            try? await Task.sleep(nanoseconds: 250_000_000)
            await MainActor.run {
                if let resolved {
                    NotificationCenter.default.post(name: .openVideoFromHistory, object: resolved)
                }
            }
        }
    }

    private func deleteAllDownloads() {
        HapticManager.shared.impact(style: .heavy)
        Task {
            await offlineService.deleteAllDownloads()
        }
    }
}

#Preview {
    DownloadsView()
}
