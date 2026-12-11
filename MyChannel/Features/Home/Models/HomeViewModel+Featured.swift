import Foundation
import SwiftUI

extension HomeViewModel {
    static let newUserWelcomeVideoId = "new_user_welcome"
    static let featuredLeadVideoId = "featured_mc_street_run"
    private static let welcomeSeenKey = "mychannel.welcomeFeatureSeen.v1"

    func reloadFeaturedContent() {
        let totalSlots = FeatureSlotTier.totalSlots
        let intro = FeaturedStore.ownerIntroVideo() ?? shotByKeontaIntro()

        let introIds: Set<String> = [
            intro.id,
            FeaturedStore.ownerIntroVideoId,
            "shot_by_keonta_intro",
            Self.newUserWelcomeVideoId,
            Self.featuredLeadVideoId
        ]
        let ranked = FeaturedStore.shared.toVideos().filter { !introIds.contains($0.id) }

        let base: [Video]
        if FeaturedStore.shared.isTopSlotPaid {
            base = Array(ranked.prefix(totalSlots))
        } else {
            base = Array(([intro] + ranked).prefix(totalSlots))
        }

        var ordered: [Video] = []
        if let lead = featuredLeadVideo() { ordered.append(lead) }
        if let welcome = newUserWelcomeVideo() { ordered.append(welcome) }
        ordered.append(contentsOf: base)

        var seen = Set<String>()
        featuredContent = Array(ordered.filter { seen.insert($0.id).inserted }.prefix(totalSlots))

        print("📺 Featured content loaded: \(featuredContent.count) videos (max \(totalSlots) slots, top slot paid: \(FeaturedStore.shared.isTopSlotPaid))")
    }

    func markWelcomeFeaturedSeen() {
        UserDefaults.standard.set(true, forKey: Self.welcomeSeenKey)
    }

    private func featuredLeadVideo() -> Video? {
        guard let fileURL = Bundle.main.url(forResource: "0FZ3p", withExtension: "mp4") else { return nil }

        let channel = User(
            id: "mychannel_official",
            username: "mychannel",
            displayName: "MyChannel",
            email: "hello@mychannel.live",
            profileImageURL: "asset://MCStreetRunThumbnail",
            isVerified: true,
            isCreator: true
        )
        return Video(
            id: Self.featuredLeadVideoId,
            title: "MyChannel",
            description: "Watch, upload, stream, and earn.",
            thumbnailURL: "asset://MCStreetRunThumbnail",
            videoURL: fileURL.absoluteString,
            duration: 8,
            viewCount: 0,
            likeCount: 0,
            creator: channel,
            category: .entertainment,
            tags: ["mychannel"],
            isPublic: true,
            quality: [.quality720p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .userUploaded,
            externalID: nil,
            isVerified: true
        )
    }

    private func newUserWelcomeVideo() -> Video? {
        guard !UserDefaults.standard.bool(forKey: Self.welcomeSeenKey) else { return nil }
        guard let fileURL = Bundle.main.url(
            forResource: "authenticated_video_7750446681009591161",
            withExtension: "MP4"
        ) else { return nil }

        let channel = User(
            id: "mychannel_official",
            username: "mychannel",
            displayName: "MyChannel",
            email: "hello@mychannel.live",
            profileImageURL: "asset://WelcomeNewUsersThumbnail",
            isVerified: true,
            isCreator: true
        )
        return Video(
            id: Self.newUserWelcomeVideoId,
            title: "Welcome to MyChannel",
            description: "Watch, upload, stream, and earn.",
            thumbnailURL: "asset://WelcomeNewUsersThumbnail",
            videoURL: fileURL.absoluteString,
            duration: 10,
            viewCount: 0,
            likeCount: 0,
            creator: channel,
            category: .entertainment,
            tags: ["welcome", "mychannel"],
            isPublic: true,
            quality: [.quality1080p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .userUploaded,
            externalID: nil,
            isVerified: true
        )
    }

    private func shotByKeontaIntro() -> Video {
        let currentUser = AppState.shared.currentUser ?? AuthenticationManager.shared.currentUser
        let keontaUser = currentUser ?? User(
            id: "sbkeonta_owner",
            username: "sbkeonta_",
            displayName: "Shot By Keonta",
            email: "hello@mychannel.live",
            profileImageURL: "asset://ShotByKeontaThumbnail",
            isVerified: true,
            isCreator: true
        )

        let videoURL = "https://firebasestorage.googleapis.com/v0/b/mychannel-ca26d.firebasestorage.app/o/Shot%20By%20Keonta%20Intro%204k.MP4?alt=media&token=88e366e2-efde-4631-9707-d7e9fadc9568"
        let poster = "asset://ShotByKeontaThumbnail"

        return Video(
            id: FeaturedStore.ownerIntroVideoId,
            title: "Shot By Keonta",
            description: "Professional videography & content creation",
            thumbnailURL: poster,
            videoURL: videoURL,
            duration: 11,
            viewCount: 0,
            likeCount: 0,
            creator: keontaUser,
            category: .entertainment,
            tags: ["intro", "keonta", "mychannel"],
            isPublic: true,
            quality: [.quality720p, .quality1080p, .quality2160p],
            aspectRatio: .landscape,
            isLiveStream: false,
            contentSource: .userUploaded,
            externalID: nil,
            isVerified: true
        )
    }
}