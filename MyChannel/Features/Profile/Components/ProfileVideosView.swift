import SwiftUI
import UIKit
import PhotosUI
#if canImport(FirebaseStorage)
import FirebaseStorage
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

// MARK: - Profile Videos View
struct ProfileVideosView: View {
    let videos: [Video]
    let user: User
    let isOwnProfile: Bool
    var onLoadMore: (() async -> Void)? = nil // ⚡ PERFORMANCE: Pagination callback
    var hasMoreVideos: Bool = false // ⚡ PERFORMANCE: Pagination state
    var isLoadingMore: Bool = false // ⚡ PERFORMANCE: Loading state
    var managementContext: VideoManagementContext? = nil
    var isLoadingVideos: Bool = false // ⚡ PERFORMANCE: Initial loading state for skeleton
    
    @State private var layoutMode: VideoLayoutMode = VideoLayoutMode.savedPreference
    @State private var sortMode: SortMode = .newest
    @State private var pinnedIds: [String] = []
    @State private var searchText: String = ""
    @State private var visibilityFilter: VideoVisibilityFilter = .all
    @State private var typeFilter: VideoTypeFilter = .all
    @State private var attentionFilter: CreatorAttentionFilter? = nil
    @State private var showingCreatorAudit = false
    @State private var endScreenVideo: Video?
    @State private var fixTarget: CreatorFixTarget?
    @State private var advancedSortColumn: AdvancedSortColumn = .views
    @State private var advancedSortAscending: Bool = false
    @StateObject private var analyticsStore = AdvancedAnalyticsStore()
    @State private var metrixVideoId: String? = nil
    @State private var showingFilterTray: Bool = true
    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]
    
    private var isManagementActive: Bool {
        guard isOwnProfile, let managementContext else { return false }
        return managementContext.isManaging.wrappedValue
    }
    
    var body: some View {
        LazyVStack(spacing: 12, pinnedViews: [.sectionHeaders]) {
            if !pinnedVideos.isEmpty {
                PremiumPinnedSection(videos: pinnedVideos, userId: user.id) { unpinnedId in
                    pinnedIds.removeAll { $0 == unpinnedId }
                }
                    .padding(.top, 16)
            } else if videos.isEmpty && AuthenticationManager.shared.currentUser?.id == user.id {
                PremiumEmptyVideosState()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }

            Section {
                if isOwnProfile, !videos.isEmpty {
                    CreatorLibraryHealthBar(
                        score: CreatorAttentionFilter.score(for: videos),
                        counts: creatorAttentionCounts,
                        selected: attentionFilter,
                        onSelect: { filter in
                            HapticManager.shared.impact(style: .light)
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                attentionFilter = attentionFilter == filter ? nil : filter
                            }
                        },
                        onOpenAudit: {
                            HapticManager.shared.impact(style: .medium)
                            showingCreatorAudit = true
                        },
                        onFixWeakest: {
                            guard let weakest = videos.min(by: { CreatorAttentionFilter.score(for: [$0]) < CreatorAttentionFilter.score(for: [$1]) }) else { return }
                            HapticManager.shared.impact(style: .medium)
                            fixTarget = CreatorFixTarget(video: weakest, focus: CreatorAttentionFilter.firstGap(for: weakest))
                        }
                    )
                    .sheet(isPresented: $showingCreatorAudit) {
                        CreatorLibraryAuditSheet(
                            videos: videos,
                            onShow: { filter in
                                attentionFilter = filter
                                showingCreatorAudit = false
                            },
                            onEdit: { video, filter in
                                showingCreatorAudit = false
                                fixTarget = CreatorFixTarget(video: video, focus: filter)
                            }
                        )
                    }
                    .sheet(item: $endScreenVideo) { video in
                        EndScreenEditorView(video: video)
                    }
                    .sheet(item: $fixTarget) { target in
                        CreatorVideoFixSheet(video: target.video, focus: target.focus, channelVideos: videos)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }

                HStack {
                    Text(sectionTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                    Spacer()
                    Text("\(filteredVideos.count)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textTertiary)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)

                if isManagementActive, let management = managementContext {
                    let selectedCount = management.selectedIDs.wrappedValue.count
                    let totalCount = filteredVideos.count
                    VideoManagementToolbar(
                        selectedCount: selectedCount,
                        totalVisibleCount: totalCount,
                        isAllSelected: totalCount > 0 && selectedCount >= totalCount,
                        isDeleting: management.isDeleting,
                        onSelectOrClearAll: {
                            HapticManager.shared.impact(style: .medium)
                            if totalCount > 0 && selectedCount >= totalCount {
                                management.onSetSelections([])
                            } else {
                                management.onSetSelections(filteredVideoIDs)
                            }
                        },
                        onDelete: {
                            HapticManager.shared.notification(type: .warning)
                            management.onAction(.delete)
                        },
                        onAction: { action in
                            management.onAction(action)
                        }
                    )
                    .padding(.horizontal, 16)
                    .transition(
                        .asymmetric(
                            insertion: .opacity
                                .combined(with: .move(edge: .top))
                                .combined(with: .scale(scale: 0.95, anchor: .top)),
                            removal: .opacity.combined(with: .move(edge: .top))
                        )
                    )
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isManagementActive)
                }

                videosBody
                    .id(layoutMode)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .animation(.spring(response: 0.35, dampingFraction: 0.9), value: layoutMode)

                Color.clear.frame(height: 8)
            } header: {
                videoManagementHeader
            }
        }
        .padding(.bottom, 12)
        .task { pinnedIds = PinnedVideosStore.shared.getPinned(for: user.id) }
        .onReceive(NotificationCenter.default.publisher(for: .userProfileUpdated)) { _ in
            pinnedIds = PinnedVideosStore.shared.getPinned(for: user.id)
        }
    }

    private var videoManagementHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if isOwnProfile {
                    Button {
                        HapticManager.shared.impact(style: .medium)
                        NotificationCenter.default.post(name: NSNotification.Name("ShowUpload"), object: nil)
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                Text("Add")
                                    .font(.system(size: 14, weight: .bold))
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 82)
                        .frame(height: 38)
                        .background(
                            LinearGradient(
                                colors: [AppTheme.Colors.primary, AppTheme.Colors.primary.opacity(0.88)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: AppTheme.Colors.primary.opacity(0.24), radius: 10, x: 0, y: 5)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    if let management = managementContext, isOwnProfile {
                        Button {
                            HapticManager.shared.impact(style: .light)
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                if management.isManaging.wrappedValue {
                                    management.onExit()
                                } else {
                                    management.isManaging.wrappedValue = true
                                }
                            }
                        } label: {
                            Image(systemName: management.isManaging.wrappedValue ? "checkmark.circle.fill" : "slider.horizontal.3")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(management.isManaging.wrappedValue ? AppTheme.Colors.primary : AppTheme.Colors.textPrimary)
                                .frame(width: 38, height: 38)
                                .background(Color(.systemGray6))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(management.isManaging.wrappedValue ? "Exit video management" : "Manage videos")
                    }

                    ForEach(VideoLayoutMode.allCases, id: \.self) { mode in
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                                layoutMode = mode
                                mode.savePreference()
                            }
                            HapticManager.shared.impact(style: .light)
                        } label: {
                            Image(systemName: mode.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(layoutMode == mode ? .white : AppTheme.Colors.textPrimary)
                                .frame(width: 38, height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(layoutMode == mode ? AppTheme.Colors.primary : Color(.systemGray6))
                                )
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                    }

                    Menu {
                        ForEach(SortMode.allCases, id: \.self) { mode in
                            Button(mode.title) {
                                sortMode = mode
                            }
                        }
                    } label: {
                        Image(systemName: sortMode.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(AppTheme.Colors.divider.opacity(0.18), lineWidth: 1)
                        )
                )
            }

            VideoFilterBar(
                searchText: $searchText,
                visibilityFilter: $visibilityFilter,
                typeFilter: $typeFilter,
                showingFilterTray: $showingFilterTray
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(
            AppTheme.Colors.background
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(AppTheme.Colors.divider.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.1), radius: 18, x: 0, y: 8)
                        .padding(.horizontal, 16)
                )
        )
    }
    
    private var sectionTitle: String {
        if let attentionFilter {
            return attentionFilter.title
        }
        return "All videos"
    }

    private var creatorAttentionCounts: [CreatorAttentionFilter: Int] {
        Dictionary(uniqueKeysWithValues: CreatorAttentionFilter.allCases.map { filter in
            (filter, videos.filter { matchesAttention(filter, video: $0) }.count)
        })
    }

    private var filteredVideos: [Video] {
        videos.filter { video in
            matchesSearch(video) && matchesVisibilityFilter(video) && matchesTypeFilter(video) && matchesSelectedAttention(video)
        }
    }

    private func matchesSelectedAttention(_ video: Video) -> Bool {
        guard let attentionFilter else { return true }
        return matchesAttention(attentionFilter, video: video)
    }

    private func matchesAttention(_ filter: CreatorAttentionFilter, video: Video) -> Bool {
        filter.matches(video)
    }
    
    private var pinnedVideos: [Video] {
        let set = Set(pinnedIds)
        var pinned = filteredVideos.filter { set.contains($0.id) }

        if isOwnerProfile,
           let intro = ownerIntroVideo(),
           !pinned.contains(where: { $0.id == intro.id }) {
            pinned.insert(intro, at: 0)
        }

        return pinned
    }

    private var isOwnerProfile: Bool {
        let ownerUIDs: Set<String> = ["7EAoUc1aKsNRqR4cYBIOYVGB3Mf2"]
        let ownerEmails: Set<String> = ["keontapeat@gmail.com", "keontapeat@mychannel.live"]
        if ownerUIDs.contains(user.id) { return true }
        if ownerEmails.contains(user.email.lowercased()) { return true }
        if user.username.lowercased() == "sbkeonta_" { return true }
        if user.displayName.lowercased().contains("shot by keonta") { return true }
        return false
    }

    private func ownerIntroVideo() -> Video? {
        FeaturedStore.ownerIntroVideo()
    }
    
    private var sortedVideos: [Video] {
        switch sortMode {
        case .newest:
            return filteredVideos.sorted { $0.createdAt > $1.createdAt }
        case .popular:
            return filteredVideos.sorted { $0.viewCount > $1.viewCount }
        case .oldest:
            return filteredVideos.sorted { $0.createdAt < $1.createdAt }
        case .mostComments:
            return filteredVideos.sorted { $0.commentCount > $1.commentCount }
        case .longest:
            return filteredVideos.sorted { $0.duration > $1.duration }
        }
    }
    
    private var filteredVideoIDs: [String] {
        filteredVideos.map { $0.id }
    }
    
    private func openVideo(_ video: Video) {
        HapticManager.shared.impact(style: .light)
        NotificationCenter.default.post(name: .openVideoFromHistory, object: video)
    }
    
    private func matchesSearch(_ video: Video) -> Bool {
        guard !searchText.isEmpty else { return true }
        let query = searchText.lowercased()
        return video.title.lowercased().contains(query) ||
            video.description.lowercased().contains(query)
    }
    
    private func matchesVisibilityFilter(_ video: Video) -> Bool {
        switch visibilityFilter {
        case .all:
            return true
        case .publicOnly:
            return video.visibility == .public && video.scheduledAt == nil
        case .unlisted:
            return video.visibility == .unlisted
        case .privateOnly:
            return video.visibility == .private
        case .scheduled:
            return video.scheduledAt != nil
        }
    }
    
    private func matchesTypeFilter(_ video: Video) -> Bool {
        switch typeFilter {
        case .all:
            return true
        case .flicks:
            return video.duration <= 60
        case .longForm:
            return video.duration > 60
        case .live:
            return video.isLiveStream
        }
    }
    
    private var advancedSortedVideos: [Video] {
        let base = filteredVideos
        switch advancedSortColumn {
        case .views:
            return advancedSortAscending
                ? base.sorted { $0.viewCount < $1.viewCount }
                : base.sorted { $0.viewCount > $1.viewCount }
        case .ctr:
            return base.sorted {
                let a = analyticsStore.ctr(for: $0.id) ?? -1
                let b = analyticsStore.ctr(for: $1.id) ?? -1
                return advancedSortAscending ? a < b : a > b
            }
        case .watchTime:
            return base.sorted {
                let a = analyticsStore.avgWatchTime(for: $0.id) ?? -1
                let b = analyticsStore.avgWatchTime(for: $1.id) ?? -1
                return advancedSortAscending ? a < b : a > b
            }
        case .revenue:
            return base.sorted {
                let a = analyticsStore.revenue(for: $0.id, viewCount: $0.viewCount) ?? -1
                let b = analyticsStore.revenue(for: $1.id, viewCount: $1.viewCount) ?? -1
                return advancedSortAscending ? a < b : a > b
            }
        }
    }

    @ViewBuilder
    private var videosBody: some View {
        // ⚡ PERFORMANCE: Show skeleton while loading (only if videos are empty)
        if isLoadingVideos && videos.isEmpty {
            if layoutMode == .grid2 {
                VideosLoadingSkeletonGrid(count: 6)
                    .transition(.opacity)
            } else {
                VideosLoadingSkeletonList(count: 6)
                    .transition(.opacity)
            }
        } else if layoutMode == .advanced {
            // 🔥 ADVANCED: YouTube Studio-style table view with REAL analytics
            VStack(spacing: 0) {
                AdvancedTableColumnHeader(
                    sortColumn: $advancedSortColumn,
                    sortAscending: $advancedSortAscending
                )
                .padding(.bottom, 8)

                if analyticsStore.isLoading && analyticsStore.analytics.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading analytics…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.Colors.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                LazyVStack(spacing: 0) {
                    ForEach(advancedSortedVideos, id: \.id) { video in
                        AdvancedVideoTableRow(
                            video: video,
                            ownerId: user.id,
                            analytics: analyticsStore.analytics(for: video.id),
                            onMetrixTap: { metrixVideoId = video.id }
                        )
                        Divider()
                            .padding(.leading, 16)
                    }
                }
            }
            .task(id: filteredVideoIDs) {
                await analyticsStore.load(videoIds: filteredVideoIDs)
            }
            .sheet(item: Binding(
                get: { metrixVideoId.map { AdvancedMetrixItem(id: $0) } },
                set: { metrixVideoId = $0?.id }
            )) { item in
                NavigationStack {
                    VideoAnalyticsView(videoId: item.id)
                        .navigationTitle("Metrix")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button("Done") { metrixVideoId = nil }
                                    .font(.system(size: 16, weight: .semibold))
                            }
                        }
                }
            }
        } else if layoutMode == .grid2 {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Array(sortedVideos.enumerated()), id: \.element.id) { index, video in
                    let isSelected = managementContext?.selectedIDs.wrappedValue.contains(video.id) ?? false
                    ProfileVideoCard(
                        video: video,
                        ownerId: user.id,
                        isInManagementMode: isManagementActive,
                        isSelectedInManagement: isSelected,
                        showsCreatorStatus: isOwnProfile,
                        onCreatorFix: { fixTarget = CreatorFixTarget(video: video, focus: CreatorAttentionFilter.firstGap(for: video)) }
                    )
                        .id(video.id) // ⚡ PERFORMANCE: Explicit ID for better diffing
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isManagementActive {
                                managementContext?.onToggleSelection(video.id)
                            } else {
                                openVideo(video)
                            }
                        }
                        .onAppear {
                            // 🔥 THERMONUCLEAR: Prefetch when 6 from bottom (was 3)
                            if index >= sortedVideos.count - 6 {
                                Task {
                                    if !isLoadingMore {
                                        await onLoadMore?()
                                    }
                                }
                            }
                            
                            // 🔥 THERMONUCLEAR: Prefetch next 12 thumbnails
                            let prefetchRange = (index + 1)..<min(sortedVideos.count, index + 13)
                            let urls = prefetchRange.compactMap { URL(string: sortedVideos[$0].thumbnailURL) }
                            ImagePrefetcher.shared.prefetch(urls: urls)
                        }
                }
                // ⚡ PERFORMANCE: "Load More" button for pagination
                if hasMoreVideos {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding()
                        .task {
                            if !isLoadingMore {
                                await onLoadMore?()
                            }
                        }
                }
            }
            .padding(.horizontal, 16)
        } else {
            // Single video view: one full-width 16:9 card per row
            LazyVStack(spacing: 12) {
                ForEach(Array(sortedVideos.enumerated()), id: \.element.id) { index, video in
                    let isSelected = managementContext?.selectedIDs.wrappedValue.contains(video.id) ?? false
                    FullWidthVideoCard(
                        video: video,
                        ownerId: user.id,
                        isInManagementMode: isManagementActive,
                        isSelectedInManagement: isSelected,
                        showsCreatorStatus: isOwnProfile,
                        onCreatorFix: { fixTarget = CreatorFixTarget(video: video, focus: CreatorAttentionFilter.firstGap(for: video)) },
                        onTapOverride: isManagementActive ? {
                            managementContext?.onToggleSelection(video.id)
                        } : nil
                    )
                        .id(video.id) // ⚡ PERFORMANCE: Explicit ID for better diffing
                        .padding(.horizontal, 16)
                        .onAppear {
                            // 🔥 THERMONUCLEAR: Prefetch when 6 from bottom (was 3)
                            if index >= sortedVideos.count - 6 {
                                Task {
                                    if !isLoadingMore {
                                        await onLoadMore?()
                                    }
                                }
                            }
                            
                            // 🔥 THERMONUCLEAR: Prefetch next 12 thumbnails
                            let prefetchRange = (index + 1)..<min(sortedVideos.count, index + 13)
                            let urls = prefetchRange.compactMap { URL(string: sortedVideos[$0].thumbnailURL) }
                            ImagePrefetcher.shared.prefetch(urls: urls)
                        }
                }
                // ⚡ PERFORMANCE: "Load More" button for pagination
                if hasMoreVideos {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding()
                        .task {
                            if !isLoadingMore {
                                await onLoadMore?()
                            }
                        }
                }
            }
        }
    }
}

struct CreatorLibraryHealthBar: View {
    let score: Int
    let counts: [CreatorAttentionFilter: Int]
    let selected: CreatorAttentionFilter?
    let onSelect: (CreatorAttentionFilter) -> Void
    let onOpenAudit: () -> Void
    var onFixWeakest: (() -> Void)? = nil

    private var visibleFilters: [CreatorAttentionFilter] {
        CreatorAttentionFilter.allCases.filter { (counts[$0] ?? 0) > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("\(score)")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(AppTheme.Colors.textPrimary)
                    .contentTransition(.numericText())
                    .frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(score >= 90 ? "Library is ready to grow" : "Creator score")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.Colors.textPrimary)
                    Text(score >= 90 ? "Titles, tags, chapters, and end screens are in place." : "Out of 100 across every upload.")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if score < 90, let onFixWeakest {
                    Button(action: onFixWeakest) {
                        Text("Weakest")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color(.systemGray5)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fix the weakest video")
                }
                Button(action: onOpenAudit) {
                    Text("Audit")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(AppTheme.Colors.primary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open creator audit")
            }

            if !visibleFilters.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(visibleFilters) { filter in
                            let count = counts[filter] ?? 0
                            let isSelected = selected == filter
                            Button {
                                onSelect(filter)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: filter.icon)
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(filter.title)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text("\(count)")
                                        .font(.system(size: 12, weight: .bold))
                                        .contentTransition(.numericText())
                                }
                                .foregroundStyle(isSelected ? Color.white : AppTheme.Colors.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(isSelected ? AppTheme.Colors.primary : AppTheme.Colors.surface))
                                .scaleEffect(isSelected ? 1.04 : 1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(filter.title), \(count) videos")
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(AppTheme.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

struct CreatorLibraryAuditSheet: View {
    let videos: [Video]
    let onShow: (CreatorAttentionFilter) -> Void
    let onEdit: (Video, CreatorAttentionFilter) -> Void
    @Environment(\.dismiss) private var dismiss

    private var score: Int { CreatorAttentionFilter.score(for: videos) }

    private var rows: [(CreatorAttentionFilter, [Video])] {
        CreatorAttentionFilter.allCases.compactMap { filter in
            let matches = videos.filter { filter.matches($0) }
            return matches.isEmpty ? nil : (filter, matches)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(score)")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                            .contentTransition(.numericText())
                        Text("Average of title, description, tags, thumbnail, chapters, end screen, captions, comments, and visibility.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Creator score \(score)")
                }

                if rows.isEmpty {
                    Section {
                        Text("Every video in this library passes the creator checks.")
                            .font(.system(size: 15))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                } else {
                    ForEach(rows, id: \.0.id) { filter, matches in
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(filter.reason)
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.Colors.textSecondary)
                                HStack(spacing: 10) {
                                    Button("Show \(matches.count)") {
                                        HapticManager.shared.impact(style: .light)
                                        onShow(filter)
                                    }
                                    .font(.system(size: 14, weight: .semibold))
                                    if let first = matches.first {
                                        Button(filter == .needsEndScreen ? "End screen" : "Edit") {
                                            HapticManager.shared.impact(style: .medium)
                                            onEdit(first, filter)
                                        }
                                        .font(.system(size: 14, weight: .semibold))
                                        .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        } header: {
                            Label("\(filter.title) · \(matches.count)", systemImage: filter.icon)
                        }
                    }
                }
            }
            .navigationTitle("Creator audit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CreatorFixTarget: Identifiable {
    let video: Video
    let focus: CreatorAttentionFilter?
    var id: String { video.id }
}

struct CreatorVideoFixSheet: View {
    let video: Video
    let focus: CreatorAttentionFilter?
    let channelVideos: [Video]
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var descriptionText: String
    @State private var tagsText: String
    @State private var allowComments: Bool
    @State private var visibility: Video.VisibilityStatus
    @State private var isMonetized: Bool
    @State private var madeForKids: Bool
    @State private var thumbnailItem: PhotosPickerItem?
    @State private var thumbnailImage: UIImage?
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var showEndScreen = false
    @State private var chaptersAdded = false
    @State private var analytics: StudioVideoAnalytics?
    @State private var channelAnalytics: [String: StudioVideoAnalytics] = [:]
    @State private var playlists: [Playlist] = []

    init(video: Video, focus: CreatorAttentionFilter?, channelVideos: [Video]) {
        self.video = video
        self.focus = focus
        self.channelVideos = channelVideos
        _title = State(initialValue: video.title)
        _descriptionText = State(initialValue: video.description)
        _tagsText = State(initialValue: video.tags.joined(separator: ", "))
        _allowComments = State(initialValue: video.allowComments != false)
        _visibility = State(initialValue: video.visibility)
        _isMonetized = State(initialValue: video.monetization?.isMonetized ?? false)
        _madeForKids = State(initialValue: video.madeForKids ?? false)
    }

    private var parsedTags: [String] {
        tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var liveRows: [(CreatorAttentionFilter, Bool, String)] {
        let titleCount = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        let descriptionCount = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).count
        let titlePassed = titleCount >= 15 && titleCount <= 100
        let descriptionPassed = descriptionCount >= 80
        let tagsPassed = parsedTags.count >= 3
        let thumbURL = video.thumbnailURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let thumbnailPassed = thumbnailImage != nil || (!thumbURL.isEmpty && !thumbURL.contains("placeholder"))
        let chaptersPassed = chaptersAdded || !(video.chapters?.isEmpty ?? true) || !video.parsedChapters.isEmpty || video.isLiveStream || video.duration <= 60
        let endScreenPassed = !(video.endScreens?.isEmpty ?? true) || video.isLiveStream || video.duration <= 15
        let captionsPassed = !(video.subtitles?.isEmpty ?? true) || video.isLiveStream || video.duration <= 20
        let commentsPassed = allowComments
        let publishedPassed = visibility == .public && video.scheduledAt == nil
        return [
            (.needsTitle, titlePassed, "\(titleCount) characters · 15 to 100"),
            (.needsDescription, descriptionPassed, "\(descriptionCount) characters · 80 or more"),
            (.needsTags, tagsPassed, "\(parsedTags.count) tags · 3 or more"),
            (.needsThumbnail, thumbnailPassed, thumbnailPassed ? "Thumbnail is set" : "Still the default frame"),
            (.needsChapters, chaptersPassed, chaptersPassed ? "Chapters are on the video" : "Add timestamps"),
            (.needsEndScreen, endScreenPassed, endScreenPassed ? "End screen is set" : "Send viewers to the next video"),
            (.needsCaptions, captionsPassed, captionsPassed ? "Captions are on the video" : "Muted viewers cannot follow along"),
            (.commentsOff, commentsPassed, commentsPassed ? "Comments are on" : "Comments are off"),
            (.unpublished, publishedPassed, publishedPassed ? "Public" : visibility.displayName)
        ]
    }

    private var liveScore: Int {
        let applicable = liveRows.filter { row in
            switch row.0 {
            case .needsChapters: return !video.isLiveStream && video.duration > 60
            case .needsEndScreen: return !video.isLiveStream && video.duration > 15
            case .needsCaptions: return !video.isLiveStream && video.duration > 20
            default: return true
            }
        }
        guard !applicable.isEmpty else { return 100 }
        let passed = applicable.filter { $0.1 }.count
        return Int((Double(passed) / Double(applicable.count) * 100).rounded())
    }

    var body: some View {
        NavigationStack {
            Form {
                if let focus {
                    Section {
                        Label(focus.reason, systemImage: focus.icon)
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }

                Section {
                    HStack {
                        Text("\(liveScore)")
                            .font(.system(size: 34, weight: .bold))
                            .contentTransition(.numericText())
                        Text("This score follows what you type. It saves when you tap Save.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                    ForEach(liveRows, id: \.0.id) { filter, passed, detail in
                        HStack(spacing: 10) {
                            Image(systemName: passed ? "checkmark.circle.fill" : filter.icon)
                                .foregroundStyle(passed ? AppTheme.Colors.primary : AppTheme.Colors.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(filter.title)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(detail)
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppTheme.Colors.textSecondary)
                            }
                        }
                        .accessibilityLabel("\(filter.title), \(passed ? "passing" : "needs work"). \(detail)")
                    }
                }

                Section("Title, description, tags") {
                    TextField("Title", text: $title)
                    TextField("Description", text: $descriptionText, axis: .vertical)
                        .lineLimit(4...8)
                    TextField("Tags, separated by commas", text: $tagsText)
                    if !suggestedTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestedTags, id: \.self) { tag in
                                    Button(tag) {
                                        HapticManager.shared.impact(style: .light)
                                        tagsText = parsedTags.isEmpty ? tag : tagsText + ", " + tag
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(AppTheme.Colors.surface))
                                }
                            }
                        }
                    }
                    PhotosPicker(selection: $thumbnailItem, matching: .images) {
                        Label(thumbnailImage == nil ? "Replace thumbnail" : "Thumbnail ready to save", systemImage: "photo")
                    }
                    .onChange(of: thumbnailItem) { item in
                        guard let item else { return }
                        Task {
                            if let data = try? await item.loadTransferable(type: Data.self),
                               let image = UIImage(data: data) {
                                thumbnailImage = image
                            }
                        }
                    }
                }

                Section("Who can watch") {
                    Picker("Visibility", selection: $visibility) {
                        ForEach(Video.VisibilityStatus.allCases, id: \.self) { status in
                            Text(status.displayName).tag(status)
                        }
                    }
                    Toggle("Comments", isOn: $allowComments)
                    Toggle("Monetization", isOn: $isMonetized)
                    Text("You keep 90% of ad revenue. MyChannel keeps 10%.")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                    Toggle("Made for kids", isOn: $madeForKids)
                }

                Section("How this video is doing") {
                    if let analytics {
                        Text("Last 28 days: \(analytics.impressions) impressions, \(AdvancedAnalyticsStore.formatCTR(analytics.ctr)) click-through, \(Int(analytics.avgViewDurationPercent > 1 ? analytics.avgViewDurationPercent : analytics.avgViewDurationPercent * 100))% of the video watched.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    } else {
                        Text("Loading the last 28 days…")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                    ForEach(growthNotes, id: \.self) { note in
                        Text(note)
                            .font(.system(size: 14))
                    }
                    Button("Copy a share post") {
                        let link = "https://mychannel.app/watch/\(video.id)"
                        let blurb = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let firstLine = blurb.split(separator: "\n").first.map(String.init) ?? ""
                        UIPasteboard.general.string = firstLine.isEmpty ? "\(title)\n\(link)" : "\(title)\n\(firstLine)\n\(link)"
                        HapticManager.shared.notification(type: .success)
                        statusMessage = "Share post copied."
                    }
                }

                if let drop = retentionDrop {
                    Section("Where viewers leave") {
                        Text("The biggest drop is at \(Self.clock(drop.time)). Retention falls from \(drop.before)% to \(drop.after)%.")
                            .font(.system(size: 14))
                        Text("Trim that stretch, or put a chapter just before it so people can skip ahead instead of leaving.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                        Button("Add a chapter at \(Self.clock(drop.time))") {
                            HapticManager.shared.impact(style: .medium)
                            let line = "\(Self.clock(max(0, drop.time - 5))) Keep watching"
                            let combined = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
                            descriptionText = combined.isEmpty ? line : combined + "\n" + line
                            chaptersAdded = true
                        }
                    }
                }

                if let nextMove {
                    Section("Do this next") {
                        Text(nextMove)
                            .font(.system(size: 15, weight: .semibold))
                    }
                }

                if let hook = hookRetention {
                    Section("The opening") {
                        Text("\(hook.percent)% of viewers are still watching at \(Self.clock(hook.at)).")
                            .font(.system(size: 14))
                        if let engagementLine {
                            Text(engagementLine)
                                .font(.system(size: 14))
                        }
                    }
                } else if let engagementLine {
                    Section("Likes and comments") {
                        Text(engagementLine)
                            .font(.system(size: 14))
                    }
                }

                if let audience = audienceLine {
                    Section("Who is watching") {
                        Text(audience)
                            .font(.system(size: 14))
                    }
                }

                if let comparison = channelComparison {
                    Section("Against your other videos") {
                        Text(comparison)
                            .font(.system(size: 14))
                    }
                }

                if let curve = analytics?.retentionCurve, curve.count >= 2 {
                    Section("Retention shape") {
                        RetentionShape(points: curve.sorted { $0.timePercent < $1.timePercent })
                            .frame(height: 72)
                        if let stayWindow {
                            Text(stayWindow)
                                .font(.system(size: 14))
                        }
                        if let sources = trafficLines, !sources.isEmpty {
                            ForEach(sources, id: \.self) { line in
                                Text(line)
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.Colors.textSecondary)
                            }
                        }
                    }
                }

                if let pace = viewPace {
                    Section("Views per day") {
                        Text("\(Self.paceText(pace.perDay)) views a day. The middle of the channel is \(Self.paceText(pace.median)). Rank \(pace.rank) of \(pace.total). Rank 1 is the lowest.")
                            .font(.system(size: 14))
                        if let pick = endScreenPick {
                            Text("Your fastest public video is \(pick.title). That is the one to put on the end screen.")
                                .font(.system(size: 14))
                            Button("Edit the end screen") {
                                HapticManager.shared.impact(style: .light)
                                showEndScreen = true
                            }
                        }
                    }
                }

                if !playlists.isEmpty {
                    Section("Add to a playlist") {
                        ForEach(playlists) { playlist in
                            Button(playlist.title) {
                                HapticManager.shared.impact(style: .medium)
                                Task { await addToPlaylist(playlist) }
                            }
                            .disabled(playlist.videoIds.contains(video.id))
                        }
                    }
                }

                Section("Watch time") {
                    NavigationLink {
                        VideoCaptionsManagerView(videoId: video.id, videoTitle: video.title)
                    } label: {
                        Label("Write captions", systemImage: "captions.bubble")
                    }
                    Button("Edit end screen") {
                        HapticManager.shared.impact(style: .light)
                        showEndScreen = true
                    }
                    Button("Add starter chapters") {
                        HapticManager.shared.impact(style: .medium)
                        Task { await addStarterChapters() }
                    }
                    .disabled(video.duration <= 60 || video.isLiveStream)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }

            }
            .navigationTitle("Fix video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving" : "Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showEndScreen) {
                EndScreenEditorView(video: video)
            }
            .task {
                let ids = Array(Set(channelVideos.map(\.id) + [video.id])).prefix(40)
                async let loadedAnalytics = StudioAnalyticsService.shared.fetchVideoAnalyticsBatch(videoIds: Array(ids), dateRange: .last28Days)
                async let loadedPlaylists = PlaylistFirestoreService.shared.getPlaylists(for: video.creator.id)
                let batch = await loadedAnalytics
                channelAnalytics = batch
                analytics = batch[video.id]
                playlists = (try? await loadedPlaylists) ?? []
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await VideoFirestoreService.shared.updateVideoMetadata(
                videoId: video.id,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                description: descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
                tags: parsedTags,
                visibility: visibility,
                madeForKids: madeForKids,
                allowComments: allowComments
            )
            let existing = video.monetization
            try await VideoFirestoreService.shared.updateMonetization(
                videoId: video.id,
                monetization: Video.MonetizationSettings(
                    isMonetized: isMonetized,
                    adBreaks: existing?.adBreaks,
                    adBreakTimestamps: existing?.adBreakTimestamps,
                    sponsorSegments: existing?.sponsorSegments,
                    merchandise: existing?.merchandise,
                    donationEnabled: existing?.donationEnabled ?? false,
                    subscriptionTier: existing?.subscriptionTier,
                    totalRevenue: existing?.totalRevenue ?? 0
                )
            )
            if let thumbnailImage {
                try await uploadThumbnail(thumbnailImage)
            }
            NotificationCenter.default.post(name: NSNotification.Name("RefreshProfile"), object: nil)
            HapticManager.shared.notification(type: .success)
            statusMessage = "Saved. The library score updates when the profile reloads."
        } catch {
            statusMessage = "Could not save. Try again."
        }
    }

    private var suggestedTags: [String] {
        let existing = Set(parsedTags.map { $0.lowercased() })
        var seen = Set<String>()
        return title.lowercased().split { !$0.isLetter && !$0.isNumber }.compactMap { word -> String? in
            let tag = String(word)
            guard tag.count > 3, !existing.contains(tag), seen.insert(tag).inserted else { return nil }
            return tag
        }.prefix(6).map { $0 }
    }

    private var growthNotes: [String] {
        guard let analytics else {
            return ["Views on the video: \(video.viewCount). Comments: \(video.commentCount). Likes: \(video.likeCount)."]
        }
        var notes: [String] = []
        let clickRate = analytics.ctr > 1 ? analytics.ctr / 100 : analytics.ctr
        let hold = analytics.avgViewDurationPercent > 1 ? analytics.avgViewDurationPercent : analytics.avgViewDurationPercent * 100
        if analytics.impressions == 0 && analytics.views == 0 {
            notes.append("No impressions in the last 28 days. Add it to a playlist and share the link.")
        }
        if analytics.impressions >= 50 && clickRate < 0.04 {
            notes.append("Click-through is under 4%. Change the thumbnail or the opening words of the title.")
        }
        if analytics.views >= 10 && hold < 40 {
            notes.append("Viewers are leaving before 40% of the video. Open with the payoff and add chapters.")
        }
        if video.viewCount >= 20 && video.commentCount == 0 && allowComments {
            notes.append("People watched and nobody commented. End the description with one direct question.")
        }
        if video.viewCount >= 30 && video.likeCount * 50 < video.viewCount {
            notes.append("Likes are under 2% of views. Ask for one near the end, then point to the next video.")
        }
        if let top = analytics.trafficSources.max(by: { $0.value < $1.value }) {
            notes.append("Most recent traffic is \(top.key.replacingOccurrences(of: "_", with: " ")).")
        }
        if notes.isEmpty {
            notes.append("Nothing in the last 28 days is holding this video back.")
        }
        return notes
    }

    private var retentionDrop: (time: TimeInterval, before: Int, after: Int)? {
        guard let curve = analytics?.retentionCurve, curve.count >= 2, video.duration > 0 else { return nil }
        let sorted = curve.sorted { $0.timePercent < $1.timePercent }
        var worstDrop = 0.0
        var atPercent = 0.0
        var before = 0.0
        var after = 0.0
        for index in 1..<sorted.count {
            let drop = sorted[index - 1].retentionPercent - sorted[index].retentionPercent
            if drop > worstDrop {
                worstDrop = drop
                atPercent = sorted[index].timePercent
                before = sorted[index - 1].retentionPercent
                after = sorted[index].retentionPercent
            }
        }
        guard worstDrop >= 8 else { return nil }
        let fraction = atPercent > 1 ? atPercent / 100 : atPercent
        let beforePercent = before > 1 ? before : before * 100
        let afterPercent = after > 1 ? after : after * 100
        return (video.duration * fraction, Int(beforePercent.rounded()), Int(afterPercent.rounded()))
    }

    private var audienceLine: String? {
        guard let demographics = analytics?.demographics else { return nil }
        var parts: [String] = []
        if let country = demographics.countries.max(by: { $0.value < $1.value }) {
            parts.append("\(country.key) accounts for the most views")
        }
        if let device = demographics.devices.max(by: { $0.value < $1.value }) {
            parts.append("most people watch on \(device.key)")
        }
        if let age = demographics.ageGroups.max(by: { $0.value < $1.value }) {
            parts.append("the largest age group is \(age.key)")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: ", ") + "."
    }

    private struct ChannelRanks {
        let clickRank: Int
        let holdRank: Int
        let total: Int
        let myClick: Double
        let clickMedian: Double
        let myHold: Double
        let holdMedian: Double
        let myRpm: Double
        let rpmMedian: Double?
        let rpmRank: Int?
    }

    private var channelRanks: ChannelRanks? {
        guard let mine = analytics else { return nil }
        let others = channelAnalytics.values.filter { $0.videoId != video.id && $0.impressions > 0 }
        guard others.count >= 2 else { return nil }
        let myClick = Self.fraction(mine.ctr)
        let myHold = Self.percent(mine.avgViewDurationPercent)
        let clickValues = others.map { Self.fraction($0.ctr) }.sorted()
        let holdValues = others.map { Self.percent($0.avgViewDurationPercent) }.sorted()
        let rpmValues = others.map(\.rpm).filter { $0 > 0 }.sorted()
        let rpmMedian = rpmValues.isEmpty ? nil : rpmValues[rpmValues.count / 2]
        let rpmRank = rpmValues.isEmpty ? nil : rpmValues.filter { $0 < mine.rpm }.count + 1
        return ChannelRanks(
            clickRank: clickValues.filter { $0 < myClick }.count + 1,
            holdRank: holdValues.filter { $0 < myHold }.count + 1,
            total: others.count + 1,
            myClick: myClick,
            clickMedian: clickValues[clickValues.count / 2],
            myHold: myHold,
            holdMedian: holdValues[holdValues.count / 2],
            myRpm: mine.rpm,
            rpmMedian: rpmMedian,
            rpmRank: mine.rpm > 0 ? rpmRank : nil
        )
    }

    private var channelComparison: String? {
        guard let ranks = channelRanks else { return nil }
        var text = "Rank 1 is the lowest. Click-through is \(ranks.clickRank) of \(ranks.total). Yours is \(AdvancedAnalyticsStore.formatCTR(ranks.myClick)) and the middle of the channel is \(AdvancedAnalyticsStore.formatCTR(ranks.clickMedian)). Watch-through is \(ranks.holdRank) of \(ranks.total). Yours is \(Int(ranks.myHold))% and the middle is \(Int(ranks.holdMedian))%."
        if let rpmRank = ranks.rpmRank, let rpmMedian = ranks.rpmMedian {
            text += " Creator revenue per 1,000 views ranks \(rpmRank) of \(ranks.total). Yours is \(AdvancedAnalyticsStore.formatRevenue(ranks.myRpm * AdPolicy.creatorRevenueSharePercent)) and the middle is \(AdvancedAnalyticsStore.formatRevenue(rpmMedian * AdPolicy.creatorRevenueSharePercent))."
        }
        return text
    }

    private var nextMove: String? {
        guard let mine = analytics else { return nil }
        if mine.impressions < 20 {
            return "This video was barely shown in the last 28 days. Add it to a playlist and share it before you recut it."
        }
        if let hook = hookRetention, hook.percent < 70, video.duration >= 20 {
            return "Only \(hook.percent)% are still watching at \(Self.clock(hook.at)). Start with the moment people stay for, and move the introduction after it."
        }
        if let ranks = channelRanks, ranks.clickRank + 1 < ranks.holdRank {
            return "Click-through is the weaker rank. Replace the thumbnail before you recut the video."
        }
        if let ranks = channelRanks, ranks.holdRank + 1 < ranks.clickRank {
            return "People click and then leave. Recut the drop before you change the thumbnail."
        }
        if let pace = viewPace, pace.rank * 3 <= pace.total {
            let follow = endScreenPick?.title ?? "your strongest public video"
            return "Views per day are near the bottom of the channel. Share this video, and put \(follow) on the end screen."
        }
        return stayWindow
    }

    private var viewPace: (perDay: Double, median: Double, rank: Int, total: Int)? {
        let others = channelVideos.filter { $0.id != video.id && $0.visibility == .public }
        guard others.count >= 2 else { return nil }
        let mine = Self.viewsPerDay(video)
        let values = others.map(Self.viewsPerDay).sorted()
        return (
            mine,
            values[values.count / 2],
            values.filter { $0 < mine }.count + 1,
            others.count + 1
        )
    }

    private var endScreenPick: Video? {
        channelVideos
            .filter { $0.id != video.id && $0.visibility == .public }
            .max { Self.viewsPerDay($0) < Self.viewsPerDay($1) }
    }

    private static func viewsPerDay(_ video: Video) -> Double {
        let days = max(1, Date().timeIntervalSince(video.createdAt) / 86_400)
        return Double(video.viewCount) / days
    }

    private static func paceText(_ value: Double) -> String {
        if value < 10 { return String(format: "%.1f", value) }
        return "\(Int(value.rounded()))"
    }

    private var stayWindow: String? {
        guard let curve = analytics?.retentionCurve, curve.count >= 2, video.duration > 0 else { return nil }
        let sorted = curve.sorted { $0.timePercent < $1.timePercent }
        var runStart: Double?
        var bestStart = 0.0
        var bestEnd = 0.0
        var bestLength = 0.0
        func closeRun(start: Double, end: Double) {
            let length = Self.fraction(end) - Self.fraction(start)
            if length > bestLength {
                bestLength = length
                bestStart = start
                bestEnd = end
            }
        }
        for point in sorted {
            if Self.percent(point.retentionPercent) >= 50 {
                if runStart == nil { runStart = point.timePercent }
            } else if let start = runStart {
                closeRun(start: start, end: point.timePercent)
                runStart = nil
            }
        }
        if let start = runStart, let last = sorted.last {
            closeRun(start: start, end: last.timePercent)
        }
        guard bestLength >= 0.08 else { return nil }
        let startTime = video.duration * Self.fraction(bestStart)
        let endTime = video.duration * Self.fraction(bestEnd)
        return "Viewers stay from \(Self.clock(startTime)) to \(Self.clock(endTime)). Put that moment in the title and on the thumbnail."
    }

    private var hookRetention: (at: TimeInterval, percent: Int)? {
        guard let curve = analytics?.retentionCurve, !curve.isEmpty, video.duration >= 15 else { return nil }
        let at = min(30, video.duration * 0.2)
        let target = at / video.duration
        let nearest = curve.min {
            abs(Self.fraction($0.timePercent) - target) < abs(Self.fraction($1.timePercent) - target)
        }
        guard let nearest else { return nil }
        return (at, Int(Self.percent(nearest.retentionPercent).rounded()))
    }

    private var engagementLine: String? {
        let others = channelVideos.filter { $0.id != video.id && $0.viewCount >= 20 }
        guard others.count >= 2, video.viewCount >= 20 else { return nil }
        let likeRate = Double(video.likeCount) / Double(video.viewCount)
        let commentRate = Double(video.commentCount) / Double(video.viewCount)
        let likeRates = others.map { Double($0.likeCount) / Double($0.viewCount) }.sorted()
        let commentRates = others.map { Double($0.commentCount) / Double($0.viewCount) }.sorted()
        let likeRank = likeRates.filter { $0 < likeRate }.count + 1
        let commentRank = commentRates.filter { $0 < commentRate }.count + 1
        let total = others.count + 1
        return "Likes per view are \(likeRank) of \(total). Comments per view are \(commentRank) of \(total). Rank 1 is the lowest."
    }

    private var trafficLines: [String]? {
        guard let sources = analytics?.trafficSources, !sources.isEmpty else { return nil }
        let total = sources.values.reduce(0, +)
        guard total > 0 else { return nil }
        return sources.sorted { $0.value > $1.value }.prefix(3).map { source, count in
            let name = source.replacingOccurrences(of: "_", with: " ")
            return "\(name): \(Int((Double(count) / Double(total) * 100).rounded()))% of recent traffic"
        }
    }

    private static func fraction(_ value: Double) -> Double {
        value > 1 ? value / 100 : value
    }

    private static func percent(_ value: Double) -> Double {
        value > 1 ? value : value * 100
    }

    private func addToPlaylist(_ playlist: Playlist) async {
        do {
            try await PlaylistFirestoreService.shared.addVideoToPlaylist(videoId: video.id, playlistId: playlist.id)
            HapticManager.shared.notification(type: .success)
            statusMessage = "Added to \(playlist.title)."
            playlists = (try? await PlaylistFirestoreService.shared.getPlaylists(for: video.creator.id)) ?? playlists
        } catch {
            statusMessage = "Could not add it to \(playlist.title)."
        }
    }

    private func uploadThumbnail(_ image: UIImage) async throws {
        #if canImport(FirebaseStorage) && canImport(FirebaseAuth)
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        let ownerId = Auth.auth().currentUser?.uid ?? video.creator.id
        let ref = Storage.storage().reference().child("thumbnails/\(ownerId)/\(video.id)/cover.jpg")
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<StorageMetadata, Error>) in
            ref.putData(data, metadata: metadata) { stored, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let stored {
                    continuation.resume(returning: stored)
                } else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                }
            }
        }
        let url = try await ref.downloadURL()
        #if canImport(FirebaseFirestore)
        try await Firestore.firestore().collection("videos").document(video.id).updateData([
            "thumbnailURL": url.absoluteString,
            "updatedAt": FieldValue.serverTimestamp()
        ])
        #endif
        #endif
    }

    private func addStarterChapters() async {
        let midpoint = video.duration * 0.5
        let intro = VideoChapter(videoId: video.id, title: "Introduction", startTime: 0, endTime: midpoint)
        let next = VideoChapter(videoId: video.id, title: "Next section", startTime: midpoint, endTime: video.duration)
        await VideoChapterService.shared.addChapter(intro)
        await VideoChapterService.shared.addChapter(next)
        let stamp = "0:00 Introduction\n\(Self.clock(midpoint)) Next section"
        let combined = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextDescription = combined.isEmpty ? stamp : combined + "\n\n" + stamp
        descriptionText = nextDescription
        chaptersAdded = true
        try? await VideoFirestoreService.shared.updateVideoMetadata(
            videoId: video.id,
            description: nextDescription
        )
        NotificationCenter.default.post(name: NSNotification.Name("RefreshProfile"), object: nil)
        HapticManager.shared.notification(type: .success)
        statusMessage = "Starter chapters saved on the video and in the description. Rename the titles when the timestamps should be tighter."
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let minutes = total / 60
        let remain = total % 60
        return String(format: "%d:%02d", minutes, remain)
    }
}

struct RetentionShape: View {
    let points: [StudioVideoAnalytics.RetentionPoint]

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                let raw = point.retentionPercent > 1 ? point.retentionPercent / 100 : point.retentionPercent
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(AppTheme.Colors.primary.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, CGFloat(min(max(raw, 0), 1)) * 72))
            }
        }
        .accessibilityLabel("Retention across the video")
    }
}

enum SortMode: String, CaseIterable {
    case newest
    case popular
    case oldest
    case mostComments
    case longest

    var title: String {
        switch self {
        case .newest: return "Newest"
        case .popular: return "Most viewed"
        case .oldest: return "Oldest"
        case .mostComments: return "Most comments"
        case .longest: return "Longest"
        }
    }

    var icon: String {
        switch self {
        case .newest: return "arrow.up.arrow.down"
        case .popular: return "chart.bar"
        case .oldest: return "clock.arrow.circlepath"
        case .mostComments: return "bubble.left.and.bubble.right"
        case .longest: return "timer"
        }
    }
}


// ⚡ All card/component structs extracted to ProfileVideoComponents.swift
