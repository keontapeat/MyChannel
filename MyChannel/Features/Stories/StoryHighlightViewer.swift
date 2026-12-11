import SwiftUI
import AVKit

struct StoryHighlightViewer: View {
    let highlight: StoryHighlight

    @Environment(\.dismiss) private var dismiss
    @State private var assetStories: [AssetStory] = []
    @State private var isLoading = true
    @State private var showPager = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .tint(AppTheme.Colors.primary)
            } else if assetStories.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("No stories in this highlight")
                        .font(.headline)
                    Text("Stories may have been deleted or expired.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            } else {
                TabView {
                    ForEach(assetStories) { story in
                        ZStack {
                            Color.black.ignoresSafeArea()
                            highlightMedia(for: story)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .onTapGesture {
                    showPager = true
                }
            }
        }
        .navigationTitle(highlight.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Done") { dismiss() }
            }
            if !assetStories.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Play") { showPager = true }
                }
            }
        }
        .fullScreenCover(isPresented: $showPager) {
            let groups = [UserStoryGroup(
                id: highlight.creatorId,
                username: highlight.title,
                authorImageName: highlight.coverImageURL,
                stories: assetStories.sorted { $0.createdAt < $1.createdAt }
            )]
            AssetStoriesPagerView(userGroups: groups, initialUserIndex: 0, initialStoryIndex: 0) {
                showPager = false
            }
            .environmentObject(AppState.shared)
        }
        .task {
            await loadStories()
        }
    }

    @ViewBuilder
    private func highlightMedia(for story: AssetStory) -> some View {
        switch story.media {
        case .image(let urlString):
            AsyncImage(url: URL(string: urlString)) { image in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: {
                ProgressView().tint(.white)
            }
        case .video(let urlString):
            if let url = URL(string: urlString) {
                VideoPlayer(player: AVPlayer(url: url))
                    .aspectRatio(contentMode: .fit)
            } else {
                Text("Video unavailable")
                    .foregroundStyle(.white)
            }
        }
    }

    private func loadStories() async {
        isLoading = true
        defer { isLoading = false }

        let stories = await DatabaseService.shared.fetchStories(
            byIds: highlight.storyIds,
            includeExpired: true
        )

        guard !stories.isEmpty else {
            await MainActor.run { assetStories = [] }
            return
        }

        let user = try? await UserFirestoreService.shared.fetchUser(id: highlight.creatorId)
        let mapped = stories.map { story -> AssetStory in
            let media: AssetMedia = story.mediaType == .video ? .video(story.mediaURL) : .image(story.mediaURL)
            return AssetStory(
                media: media,
                username: user?.username ?? highlight.title,
                authorImageName: user?.profileImageURL ?? highlight.coverImageURL,
                creatorId: highlight.creatorId,
                originalStoryId: story.id,
                isCloseFriends: story.isCloseFriends,
                createdAt: story.createdAt
            )
        }

        await MainActor.run {
            assetStories = mapped
        }
    }
}