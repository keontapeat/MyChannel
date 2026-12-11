import SwiftUI

struct VideoFilterBar: View {
    @Binding var searchText: String
    @Binding var visibilityFilter: VideoVisibilityFilter
    @Binding var typeFilter: VideoTypeFilter
    @Binding var showingFilterTray: Bool
    
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                UIKitSearchBar(
                    text: $searchText,
                    placeholder: "Search"
                )
                .frame(height: 42)

                Button {
                    HapticManager.shared.impact(style: .light)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                        showingFilterTray.toggle()
                    }
                } label: {
                    Image(systemName: showingFilterTray ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(showingFilterTray ? AppTheme.Colors.primary : AppTheme.Colors.textPrimary)
                        .frame(width: 42, height: 42)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if showingFilterTray {
                UIKitProfileFilterRow(
                    visibilityFilter: $visibilityFilter,
                    typeFilter: $typeFilter
                )
                .frame(height: 36)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}

struct ProfileFilterChip: View {
    let title: String
    let isSelected: Bool
    var icon: String? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .scaleEffect(isSelected ? 1.05 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isSelected)
            .padding(.vertical, 8)
            .foregroundColor(isSelected ? .white : AppTheme.Colors.textPrimary)
            .background(
                Capsule()
                    .fill(isSelected ? AppTheme.Colors.primary : AppTheme.Colors.surface)
            )
            .overlay(
                Capsule()
                    .stroke(AppTheme.Colors.divider.opacity(isSelected ? 0 : 0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

enum VideoVisibilityFilter: CaseIterable {
    case all, publicOnly, unlisted, privateOnly, scheduled
    
    var title: String {
        switch self {
        case .all: return "All"
        case .publicOnly: return "Public"
        case .unlisted: return "Unlisted"
        case .privateOnly: return "Private"
        case .scheduled: return "Scheduled"
        }
    }
    
    var icon: String? {
        switch self {
        case .all: return "line.3.horizontal.decrease.circle"
        case .publicOnly: return "globe"
        case .unlisted: return "link"
        case .privateOnly: return "lock.fill"
        case .scheduled: return "calendar"
        }
    }
}

enum CreatorAttentionFilter: String, CaseIterable, Identifiable {
    case needsTitle
    case needsDescription
    case needsTags
    case needsThumbnail
    case needsChapters
    case needsEndScreen
    case needsCaptions
    case commentsOff
    case unpublished

    var id: String { rawValue }

    var title: String {
        switch self {
        case .needsTitle: return "Title"
        case .needsDescription: return "Description"
        case .needsTags: return "Tags"
        case .needsThumbnail: return "Thumbnail"
        case .needsChapters: return "Chapters"
        case .needsEndScreen: return "End screen"
        case .needsCaptions: return "Captions"
        case .commentsOff: return "Comments"
        case .unpublished: return "Unpublished"
        }
    }

    var icon: String {
        switch self {
        case .needsTitle: return "textformat"
        case .needsDescription: return "text.alignleft"
        case .needsTags: return "tag"
        case .needsThumbnail: return "photo"
        case .needsChapters: return "list.number"
        case .needsEndScreen: return "rectangle.stack.badge.plus"
        case .needsCaptions: return "captions.bubble"
        case .commentsOff: return "bubble.left"
        case .unpublished: return "eye.slash"
        }
    }

    /// Why this gap costs views or watch time.
    var reason: String {
        switch self {
        case .needsTitle: return "Titles under 15 characters get skipped in search and on the home feed."
        case .needsDescription: return "A description under 80 characters gives search almost nothing to rank."
        case .needsTags: return "Fewer than 3 tags means related videos and search miss this upload."
        case .needsThumbnail: return "No custom thumbnail means the click is left to a random frame."
        case .needsChapters: return "Videos over a minute without chapters lose people who want to jump ahead."
        case .needsEndScreen: return "No end screen means the watch ends instead of going to your next video."
        case .needsCaptions: return "Captions are how muted viewers and search understand the video."
        case .commentsOff: return "Comments off removes the conversation that brings people back."
        case .unpublished: return "Private, unlisted, and scheduled videos are not earning views yet."
        }
    }

    func matches(_ video: Video) -> Bool {
        switch self {
        case .needsTitle:
            let count = video.title.trimmingCharacters(in: .whitespacesAndNewlines).count
            return count < 15 || count > 100
        case .needsDescription:
            return video.description.trimmingCharacters(in: .whitespacesAndNewlines).count < 80
        case .needsTags:
            return video.tags.count < 3
        case .needsThumbnail:
            let url = video.thumbnailURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return url.isEmpty || url.contains("placeholder")
        case .needsChapters:
            guard !video.isLiveStream, video.duration > 60 else { return false }
            let stored = video.chapters?.isEmpty ?? true
            return stored && video.parsedChapters.isEmpty
        case .needsEndScreen:
            guard !video.isLiveStream, video.duration > 15 else { return false }
            return video.endScreens?.isEmpty ?? true
        case .needsCaptions:
            guard !video.isLiveStream, video.duration > 20 else { return false }
            return video.subtitles?.isEmpty ?? true
        case .commentsOff:
            return video.allowComments == false
        case .unpublished:
            return video.visibility != .public || video.scheduledAt != nil
        }
    }

    static func applicableChecks(for video: Video) -> [CreatorAttentionFilter] {
        allCases.filter { filter in
            switch filter {
            case .needsChapters:
                return !video.isLiveStream && video.duration > 60
            case .needsEndScreen:
                return !video.isLiveStream && video.duration > 15
            case .needsCaptions:
                return !video.isLiveStream && video.duration > 20
            default:
                return true
            }
        }
    }

    static func score(for videos: [Video]) -> Int {
        guard !videos.isEmpty else { return 100 }
        let ratios = videos.map { video -> Double in
            let checks = applicableChecks(for: video)
            guard !checks.isEmpty else { return 1 }
            let passed = checks.filter { !$0.matches(video) }.count
            return Double(passed) / Double(checks.count)
        }
        return Int((ratios.reduce(0, +) / Double(ratios.count) * 100).rounded())
    }

    static func firstGap(for video: Video) -> CreatorAttentionFilter? {
        allCases.first { $0.matches(video) }
    }
}

enum VideoTypeFilter: CaseIterable {
    case all, flicks, longForm, live
    
    var title: String {
        switch self {
        case .all: return "Type"
        case .flicks: return "Flicks"
        case .longForm: return "Long"
        case .live: return "Live"
        }
    }
    
    var icon: String? {
        switch self {
        case .all: return "star.fill"
        case .flicks: return "play.rectangle.on.rectangle"
        case .longForm: return "rectangle.stack"
        case .live: return "dot.radiowaves.left.and.right"
        }
    }
}
