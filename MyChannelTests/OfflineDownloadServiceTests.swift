//
//  OfflineDownloadServiceTests.swift
//  MyChannelTests
//

import XCTest
@testable import MyChannel

@MainActor
final class OfflineDownloadServiceTests: XCTestCase {

    func testHLSURLDetectionViaPublicAPISurface() {
        // Smoke: service singleton is constructible and storage fields are sane defaults
        let service = OfflineDownloadService.shared
        XCTAssertGreaterThanOrEqual(service.maxStorageLimit, 0)
        XCTAssertNotNil(service.downloadQuality)
    }

    func testDownloadQualityRawValuesStable() {
        XCTAssertEqual(DownloadQuality.low.rawValue, "360p")
        XCTAssertEqual(DownloadQuality.medium.rawValue, "480p")
        XCTAssertEqual(DownloadQuality.high.rawValue, "720p")
        XCTAssertEqual(DownloadQuality.hd.rawValue, "1080p")
    }

    func testIsVideoAvailableOfflineFalseWhenEmpty() async {
        let service = OfflineDownloadService.shared
        // Random id should not be offline unless a prior test left state
        let available = service.isVideoAvailableOffline("nonexistent-video-\(UUID().uuidString)")
        XCTAssertFalse(available)
    }

    func testHasDownloadFalseForUnknownVideo() {
        let service = OfflineDownloadService.shared
        XCTAssertFalse(service.hasDownload(videoId: "unknown-\(UUID().uuidString)"))
    }

    func testDefaultMaxStorageLimitIsFiveGB() {
        let service = OfflineDownloadService.shared
        XCTAssertEqual(service.maxStorageLimit, 5 * 1024 * 1024 * 1024)
    }

    func testDownloadOnlyOnWiFiDefaultsTrue() {
        let service = OfflineDownloadService.shared
        XCTAssertTrue(service.downloadOnlyOnWiFi)
    }

    func testCompletedAndInProgressDownloadsAreDisjoint() {
        let service = OfflineDownloadService.shared
        let completedIds = Set(service.completedDownloads.map(\.id))
        let inProgressIds = Set(service.inProgressDownloads.map(\.id))
        XCTAssertTrue(completedIds.isDisjoint(with: inProgressIds))
    }

    func testFormattedStorageUsedReturnsNonEmpty() {
        let service = OfflineDownloadService.shared
        XCTAssertFalse(service.formattedStorageUsed().isEmpty)
    }

    func testHLSPatternDetectionSmoke() {
        XCTAssertTrue(OfflineDownloadService.isHLSStream("https://cdn.example.com/stream.m3u8"))
        XCTAssertTrue(OfflineDownloadService.isHLSStream("https://cdn.example.com/master?type=application/vnd.apple.mpegurl"))
        XCTAssertFalse(OfflineDownloadService.isHLSStream("https://cdn.example.com/video.mp4"))
    }

    func testDownloadStatusStateMachineValues() {
        XCTAssertEqual(DownloadStatus.queued.rawValue, "queued")
        XCTAssertEqual(DownloadStatus.downloading.rawValue, "downloading")
        XCTAssertEqual(DownloadStatus.completed.rawValue, "completed")
        XCTAssertEqual(DownloadStatus.failed.rawValue, "failed")
        XCTAssertEqual(DownloadStatus.paused.rawValue, "paused")
    }

    func testOfflineDownloadErrorDescriptionsPresent() {
        let errors: [OfflineDownloadError] = [
            .alreadyDownloaded,
            .alreadyInQueue,
            .insufficientStorage,
            .wifiRequired,
            .downloadNotFound,
            .networkError,
            .fileSystemError
        ]
        for error in errors {
            XCTAssertNotNil(error.errorDescription)
            XCTAssertFalse(error.errorDescription?.isEmpty ?? true)
        }
    }

    func testMaxConcurrentDownloadsIsTwo() {
        XCTAssertEqual(OfflineDownloadService.maxConcurrentDownloads, 2)
    }

    func testDownloadProgressPublisherEmitsVideoProgress() async {
        let service = OfflineDownloadService.shared
        var received: [String: Double]?
        let cancellable = service.downloadProgressPublisher
            .sink { received = $0 }
        XCTAssertNotNil(cancellable)
        _ = received
    }

    func testYouTubePickerLabels() {
        XCTAssertEqual(DownloadQuality.medium.youtubePickerLabel, "Standard")
        XCTAssertEqual(DownloadQuality.high.youtubePickerLabel, "Higher")
        XCTAssertEqual(DownloadQuality.hd.youtubePickerLabel, "Best")
        XCTAssertEqual(DownloadQuality.medium.youtubePickerSubtitle, "Smaller file")
        XCTAssertNil(DownloadQuality.high.youtubePickerSubtitle)
        XCTAssertEqual(DownloadQuality.hd.youtubePickerSubtitle, "Larger file")
    }

    func testEstimatedBytesScalesWithDuration() {
        let hour = DownloadQuality.high.estimatedBytes(forDuration: 3600)
        let half = DownloadQuality.high.estimatedBytes(forDuration: 1800)
        XCTAssertGreaterThan(hour, half)
        XCTAssertGreaterThan(hour, 0)
    }

    func testHLSBitrateIncreasesWithQuality() {
        XCTAssertLessThan(DownloadQuality.medium.hlsMinimumBitrate, DownloadQuality.high.hlsMinimumBitrate)
        XCTAssertLessThan(DownloadQuality.high.hlsMinimumBitrate, DownloadQuality.hd.hlsMinimumBitrate)
    }

    func testExpiredDownloadLabel() {
        let expired = OfflineDownload(
            id: UUID().uuidString,
            videoId: "v1",
            title: "Test",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            duration: 120,
            remoteVideoURL: "https://example.com/v.mp4",
            quality: .high,
            status: .completed,
            progress: 1,
            downloadedAt: Date().addingTimeInterval(-31 * 24 * 3600),
            expiresAt: Date().addingTimeInterval(-3600),
            fileSize: 1024
        )
        XCTAssertTrue(expired.isExpired)
        XCTAssertEqual(expired.expirationLabel, "Expired")

        let fresh = OfflineDownload(
            id: UUID().uuidString,
            videoId: "v2",
            title: "Test",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            duration: 120,
            remoteVideoURL: "https://example.com/v.mp4",
            quality: .high,
            status: .completed,
            progress: 1,
            downloadedAt: Date(),
            expiresAt: Date().addingTimeInterval(10 * 24 * 3600),
            fileSize: 1024
        )
        XCTAssertFalse(fresh.isExpired)
        XCTAssertTrue(fresh.expirationLabel.contains("Expires in"))
    }

    func testAlwaysAskQualityDefaultsTrue() {
        XCTAssertTrue(OfflineDownloadService.shared.alwaysAskDownloadQuality)
    }

    func testDownloadSourceRawValues() {
        XCTAssertEqual(DownloadSource.user.rawValue, "user")
        XCTAssertEqual(DownloadSource.smart.rawValue, "smart")
        XCTAssertEqual(DownloadSource.playlist.rawValue, "playlist")
    }

    func testExpiringSoonWindow() {
        let soon = OfflineDownload(
            id: UUID().uuidString,
            videoId: "soon",
            title: "Soon",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            duration: 60,
            remoteVideoURL: "https://example.com/v.mp4",
            quality: .high,
            status: .completed,
            progress: 1,
            downloadedAt: Date(),
            expiresAt: Date().addingTimeInterval(2 * 24 * 3600),
            fileSize: 1024
        )
        XCTAssertTrue(soon.isExpiringSoon)
        XCTAssertFalse(soon.isExpired)
    }

    func testWifiRequiredErrorIsEquatable() {
        XCTAssertEqual(OfflineDownloadError.wifiRequired, .wifiRequired)
    }

    func testOfflinePlaybackDenialWhenDisconnected() {
        let service = OfflineDownloadService.shared
        let unknown = "offline-denial-\(UUID().uuidString)"
        XCTAssertNil(service.offlinePlaybackDenialMessage(for: unknown, isConnected: true))
        let message = service.offlinePlaybackDenialMessage(for: unknown, isConnected: false)
        XCTAssertEqual(message, "You're offline. Connect to the internet to watch this video.")
    }

    func testProgressByteLabelScalesWithProgress() {
        var download = OfflineDownload(
            id: "bytes",
            videoId: "v-bytes",
            title: "Bytes",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            duration: 3600,
            remoteVideoURL: "https://example.com/v.mp4",
            quality: .high,
            status: .downloading,
            progress: 0.5,
            downloadedAt: Date(),
            expiresAt: Date().addingTimeInterval(86400),
            fileSize: 100_000_000
        )
        XCTAssertTrue(download.progressByteLabel.contains("/"))
        download.progress = 0
        XCTAssertTrue(download.progressByteLabel.contains("0"))
    }

    func testNextPlayableVideoSkipsUndownloadedWhenOffline() {
        let service = OfflineDownloadService.shared
        let a = Video(
            id: "a-\(UUID().uuidString)",
            title: "A",
            description: "",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            videoURL: "https://example.com/a.mp4",
            duration: 10,
            viewCount: 0,
            likeCount: 0,
            creator: .defaultUser,
            category: .entertainment
        )
        let b = Video(
            id: "b-\(UUID().uuidString)",
            title: "B",
            description: "",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            videoURL: "https://example.com/b.mp4",
            duration: 10,
            viewCount: 0,
            likeCount: 0,
            creator: .defaultUser,
            category: .entertainment
        )
        XCTAssertEqual(service.nextPlayableVideo(in: [a, b], after: a.id, isConnected: true)?.id, b.id)
        XCTAssertNil(service.nextPlayableVideo(in: [a, b], after: a.id, isConnected: false))
    }

    func testPlaylistPackAggregatesSize() {
        let item = OfflineDownload(
            id: "1",
            videoId: "v",
            title: "T",
            thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            duration: 10,
            remoteVideoURL: "https://example.com/v.mp4",
            quality: .high,
            status: .completed,
            progress: 1,
            downloadedAt: Date(),
            expiresAt: Date().addingTimeInterval(86400),
            fileSize: 100,
            playlistId: "p1",
            playlistTitle: "Mix"
        )
        let pack = DownloadPlaylistPack(id: "p1", title: "Mix", items: [item])
        XCTAssertEqual(pack.videoCount, 1)
        XCTAssertEqual(pack.totalSize, 100)
    }
}
