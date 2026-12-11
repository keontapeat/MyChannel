import XCTest
@testable import MyChannel

@MainActor
final class HomeViewModelTests: XCTestCase {
    
    var viewModel: HomeViewModel!

    override func setUp() {
        super.setUp()
        viewModel = HomeViewModel()
    }

    override func tearDown() {
        viewModel = nil
        super.tearDown()
    }

    func testInitialState() {
        // Assert
        XCTAssertFalse(viewModel.miniActive)
        XCTAssertFalse(viewModel.isRefreshing)
        XCTAssertTrue(viewModel.feedVideos.isEmpty)
        
        XCTAssertNil(viewModel.route)
        XCTAssertFalse(viewModel.showingQuickProfile)
        XCTAssertFalse(viewModel.showingSettings)
        XCTAssertFalse(viewModel.showingSwitchProfile)
        XCTAssertFalse(viewModel.showingFeaturedManager)
        
        XCTAssertTrue(viewModel.featuredContent.isEmpty)
        
        XCTAssertTrue(viewModel.showingStories)
        XCTAssertTrue(viewModel.assetStories.isEmpty)
        XCTAssertTrue(viewModel.allAssetStories.isEmpty)
        XCTAssertFalse(viewModel.presentStoryCreator)
        
        XCTAssertEqual(viewModel.selectedHomeChip, .all)
    }
    
    func testFilterChipChange() {
        // Act
        viewModel.selectedHomeChip = .music
        
        // Assert
        XCTAssertEqual(viewModel.selectedHomeChip, .music)
    }

    func testVideosForChipFiltersCategory() {
        let creator = User(id: "c1", username: "u", displayName: "U", email: "")
        viewModel.feedVideos = [
            Video(id: "1", title: "M", description: "", thumbnailURL: "", videoURL: "https://x.test/a.mp4", duration: 1, viewCount: 0, likeCount: 0, creator: creator, category: .music),
            Video(id: "2", title: "G", description: "", thumbnailURL: "", videoURL: "https://x.test/b.mp4", duration: 1, viewCount: 0, likeCount: 0, creator: creator, category: .gaming)
        ]

        let music = viewModel.videos(for: .music, history: [])
        XCTAssertEqual(music.map(\.id), ["1"])
    }

    func testVideosForNewToYouExcludesHistory() {
        let creator = User(id: "c1", username: "u", displayName: "U", email: "")
        viewModel.feedVideos = [
            Video(id: "seen", title: "S", description: "", thumbnailURL: "", videoURL: "https://x.test/a.mp4", duration: 1, viewCount: 0, likeCount: 0, creator: creator),
            Video(id: "fresh", title: "F", description: "", thumbnailURL: "", videoURL: "https://x.test/b.mp4", duration: 1, viewCount: 0, likeCount: 0, creator: creator)
        ]
        let history = [
            WatchHistoryItem(
                id: "h1",
                contentType: .video,
                contentId: "seen",
                title: "S",
                thumbnailURL: "",
                creatorName: "U",
                creatorId: "c1",
                duration: 1,
                watchedAt: Date(),
                watchProgress: 0.5,
                lastPosition: 0.5
            )
        ]

        let result = viewModel.videos(for: .newToYou, history: history)
        XCTAssertEqual(result.map(\.id), ["fresh"])
    }
}
