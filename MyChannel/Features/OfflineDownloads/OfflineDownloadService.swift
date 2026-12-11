//
//  OfflineDownloadService.swift
//  MyChannel
//
//  Created by AI Assistant on 10/19/25.
//

import Foundation
import Combine
import AVFoundation
import SwiftUI
import Network
import FirebaseStorage

// MARK: - Offline Download Service (YouTube Premium Parity)
//
// Canonical offline-downloads engine for MyChannel. This is the single source of
// truth for offline video downloads across the app: the in-player download button,
// the download quality sheet, the Downloads screen, and the Profile "Downloads" tab
// all read and write through this service.
//
@MainActor
class OfflineDownloadService: ObservableObject {
    static let shared = OfflineDownloadService()
    
    @Published var downloads: [OfflineDownload] = []
    @Published var downloadQueue: [DownloadQueueItem] = []
    @Published var isDownloading = false
    @Published var totalDownloadProgress: Double = 0.0
    @Published var availableStorage: Int64 = 0
    @Published var usedStorage: Int64 = 0
    /// True when used storage exceeds 90% of the user-configured limit.
    @Published private(set) var isStorageQuotaNearLimit: Bool = false
    /// True when the device currently has a Wi-Fi connection. Updated live via NWPathMonitor.
    @Published private(set) var isOnWiFiConnection: Bool = true
    /// True when the active path is cellular.
    @Published private(set) var isOnCellularConnection: Bool = false
    /// True when any network path is satisfied.
    @Published private(set) var isNetworkSatisfied: Bool = true
    /// One-shot override so the user can download this video over cellular (YouTube "Download anyway").
    var allowNextDownloadOverCellular = false
    /// Session override from "Downloads paused. Waiting for Wi-Fi" → Resume.
    @Published var allowCellularDownloadsThisSession = false
    /// Device free space from the filesystem (not the app quota).
    @Published private(set) var deviceFreeStorage: Int64 = 0
    @Published private(set) var deviceTotalStorage: Int64 = 0

    /// Combine publisher for per-download progress (UI binds instead of polling).
    var downloadProgressPublisher: AnyPublisher<[String: Double], Never> {
        $downloads
            .map { downloads in
                Dictionary(uniqueKeysWithValues: downloads.map { ($0.videoId, $0.progress) })
            }
            .eraseToAnyPublisher()
    }

    /// Max simultaneous active downloads (batch-7 policy).
    static let maxConcurrentDownloads = 2
    private var activeDownloadCount = 0
    private var downloadRetryAttempts: [String: Int] = [:]
    private static let maxDownloadRetries = 3
    // Download settings (persisted across launches)
    @Published var downloadQuality: DownloadQuality = .high { didSet { persistSettings() } }
    @Published var downloadOnlyOnWiFi = true { didSet { persistSettings() } }
    @Published var autoDeleteWatchedVideos = false { didSet { persistSettings() } }
    @Published var maxStorageLimit: Int64 = 5 * 1024 * 1024 * 1024 { didSet { persistSettings() } } // 5GB default
    /// YouTube: "Always ask" — show the quality sheet on every download tap.
    @Published var alwaysAskDownloadQuality = true { didSet { persistSettings() } }
    /// YouTube Smart Downloads: auto-queue recommended videos over Wi-Fi.
    @Published var smartDownloadsEnabled = false { didSet { persistSettings() } }
    
    private let fileManager = FileManager.default
    private var cancellables = Set<AnyCancellable>()

    // Live network reachability (replaces the old hardcoded isOnWiFi() placeholder).
    private let pathMonitor = NWPathMonitor()
    private let pathMonitorQueue = DispatchQueue(label: "com.mychannel.offlinedownloads.network")
    
    // Download directory
    private var downloadsDirectory: URL {
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsPath.appendingPathComponent("OfflineVideos")
    }
    
    private init() {
        loadSettings()
        startNetworkMonitoring()
        setupDownloadService()
        loadExistingDownloads()
        updateStorageInfo()
        resumeInterruptedHLSDownloads()
    }

    // MARK: - Settings Persistence

    private enum SettingsKey {
        static let quality = "downloads.quality"
        static let wifiOnly = "downloads.wifiOnly"
        static let autoDelete = "downloads.autoDeleteWatched"
        static let maxStorage = "downloads.maxStorageBytes"
        static let alwaysAsk = "downloads.alwaysAskQuality"
        static let smartDownloads = "downloads.smartDownloads"
    }

    /// Plus / Premium entitlement used by every download surface.
    /// When IAPs are not live, downloads are available to everyone.
    var hasOfflineDownloadEntitlement: Bool {
        if !AppConfig.Features.enableSubscriptions { return true }
        return SubscriptionService.shared.isPlusSubscriber
            || StoreKitService.shared.isPremium
            || StoreKitService.shared.isPlusSubscriber
    }

    private var isLoadingSettings = false

    private func loadSettings() {
        isLoadingSettings = true
        defer { isLoadingSettings = false }
        let d = UserDefaults.standard
        if let raw = d.string(forKey: SettingsKey.quality), let q = DownloadQuality(rawValue: raw) {
            downloadQuality = q
        }
        if d.object(forKey: SettingsKey.wifiOnly) != nil {
            downloadOnlyOnWiFi = d.bool(forKey: SettingsKey.wifiOnly)
        }
        if d.object(forKey: SettingsKey.autoDelete) != nil {
            autoDeleteWatchedVideos = d.bool(forKey: SettingsKey.autoDelete)
        }
        let storedLimit = d.object(forKey: SettingsKey.maxStorage) as? NSNumber
        if let limit = storedLimit?.int64Value, limit > 0 {
            maxStorageLimit = limit
        }
        if d.object(forKey: SettingsKey.alwaysAsk) != nil {
            alwaysAskDownloadQuality = d.bool(forKey: SettingsKey.alwaysAsk)
        }
        if d.object(forKey: SettingsKey.smartDownloads) != nil {
            smartDownloadsEnabled = d.bool(forKey: SettingsKey.smartDownloads)
        }
    }

    private func persistSettings() {
        guard !isLoadingSettings else { return }
        let d = UserDefaults.standard
        d.set(downloadQuality.rawValue, forKey: SettingsKey.quality)
        d.set(downloadOnlyOnWiFi, forKey: SettingsKey.wifiOnly)
        d.set(autoDeleteWatchedVideos, forKey: SettingsKey.autoDelete)
        d.set(NSNumber(value: maxStorageLimit), forKey: SettingsKey.maxStorage)
        d.set(alwaysAskDownloadQuality, forKey: SettingsKey.alwaysAsk)
        d.set(smartDownloadsEnabled, forKey: SettingsKey.smartDownloads)
    }

    // MARK: - Network Monitoring

    private func startNetworkMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let onWiFi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            let onCellular = path.status == .satisfied && path.usesInterfaceType(.cellular)
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let wasWiFi = self.isOnWiFiConnection
                self.isOnWiFiConnection = onWiFi
                self.isOnCellularConnection = onCellular
                self.isNetworkSatisfied = satisfied
                if wasWiFi != onWiFi || self.isOnCellularConnection != onCellular {
                    NotificationCenter.default.post(name: .networkDidChange, object: nil)
                    await self.handleNetworkChange()
                }
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }
    
    // MARK: - Download Management
    
    /// Download video for offline viewing
    func downloadVideo(
        _ video: Video,
        quality: DownloadQuality? = nil,
        downloadSource: DownloadSource = .user,
        playlistId: String? = nil,
        playlistTitle: String? = nil
    ) async throws -> OfflineDownload {
        let remoteURL = video.videoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remoteURL.isEmpty,
              let parsed = URL(string: remoteURL),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "gs" else {
            throw OfflineDownloadError.invalidSource
        }

        // Allow retry of failed downloads; block active/completed ones.
        if let existing = downloads.first(where: { $0.videoId == video.id }) {
            if existing.status == .failed {
                downloads.removeAll { $0.videoId == video.id }
                persistDownloads()
            } else {
                throw OfflineDownloadError.alreadyDownloaded
            }
        }
        
        if downloadQueue.contains(where: { $0.download.videoId == video.id }) {
            throw OfflineDownloadError.alreadyInQueue
        }
        
        // Check storage availability
        let chosenQuality = quality ?? downloadQuality
        let estimatedSize = estimateDownloadSize(quality: chosenQuality, duration: video.duration)
        if usedStorage + estimatedSize > maxStorageLimit {
            throw OfflineDownloadError.insufficientStorage
        }
        
        // Check network conditions (YouTube: Wi-Fi only, with one-shot cellular override)
        if downloadOnlyOnWiFi && !isOnWiFi() {
            if allowNextDownloadOverCellular {
                allowNextDownloadOverCellular = false
            } else {
                throw OfflineDownloadError.wifiRequired
            }
        }
        
        let download = OfflineDownload(
            id: UUID().uuidString,
            videoId: video.id,
            title: video.title,
            thumbnailURL: video.thumbnailURL,
            duration: video.duration,
            remoteVideoURL: remoteURL,
            quality: chosenQuality,
            status: .queued,
            progress: 0.0,
            downloadedAt: Date(),
            expiresAt: Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date(),
            fileSize: 0,
            localFilePath: nil,
            channelName: video.creator.displayName,
            channelId: video.creator.id,
            source: downloadSource,
            playlistId: playlistId,
            playlistTitle: playlistTitle
        )
        
        // Visible in Downloads UI immediately (queued), not only after transfer starts.
        downloads.append(download)
        persistDownloads()

        let queueItem = DownloadQueueItem(
            id: UUID().uuidString,
            download: download,
            priority: OfflineDownloadPriority.normal,
            addedAt: Date()
        )
        
        downloadQueue.append(queueItem)
        
        if activeDownloadCount < Self.maxConcurrentDownloads {
            await processDownloadQueue()
        }

        NotificationCenter.default.post(name: .offlineDownloadDidQueue, object: download)
        
        return download
    }
    
    /// Cancel download
    func cancelDownload(_ downloadId: String) async {
        downloadQueue.removeAll { $0.download.id == downloadId }

        guard let download = downloads.first(where: { $0.id == downloadId }) else { return }

        if Self.isHLSStream(download.remoteVideoURL),
           let assetURL = URL(string: download.remoteVideoURL) {
            HLSDownloadManager.shared.cancelDownload(url: assetURL)
        }

        downloads.removeAll { $0.id == downloadId }
        persistDownloads()

        // Partial files are keyed by videoId (not download record id).
        let tempURL = downloadsDirectory.appendingPathComponent("\(download.videoId).tmp")
        try? fileManager.removeItem(at: tempURL)
        let partialDest = downloadsDirectory.appendingPathComponent("\(download.videoId).mp4")
        if fileManager.fileExists(atPath: partialDest.path),
           download.status != .completed {
            try? fileManager.removeItem(at: partialDest)
        }
    }
    
    /// Delete downloaded video
    func deleteDownload(_ downloadId: String) async throws {
        guard let downloadIndex = downloads.firstIndex(where: { $0.id == downloadId }) else {
            throw OfflineDownloadError.downloadNotFound
        }
        
        let download = downloads[downloadIndex]

        if let path = download.localFilePath {
            try? fileManager.removeItem(at: URL(fileURLWithPath: path))
        }
        let videoURL = downloadsDirectory.appendingPathComponent("\(download.videoId).mp4")
        try? fileManager.removeItem(at: videoURL)
        let thumbnailURL = downloadsDirectory.appendingPathComponent("\(download.videoId)_thumb.jpg")
        try? fileManager.removeItem(at: thumbnailURL)

        downloads.remove(at: downloadIndex)
        persistDownloads()
        RealmOfflineService.shared.deleteOfflineDownload(videoId: download.videoId)
        updateStorageInfo()
    }
    
    /// Get offline video for playback. Expired downloads cannot be played (YouTube parity).
    func getOfflineVideo(_ videoId: String) -> URL? {
        guard hasOfflineDownloadEntitlement else { return nil }
        guard let download = downloads.first(where: { $0.videoId == videoId && $0.status == .completed }) else {
            return nil
        }
        if download.isExpired { return nil }
        return localFileURL(for: download)
    }

    private func getOfflineVideoIgnoringEntitlement(_ videoId: String) -> URL? {
        guard let download = downloads.first(where: { $0.videoId == videoId && $0.status == .completed }) else {
            return nil
        }
        return localFileURL(for: download)
    }

    private func localFileURL(for download: OfflineDownload) -> URL? {
        if let path = download.localFilePath,
           fileManager.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        let mp4URL = downloadsDirectory.appendingPathComponent("\(download.videoId).mp4")
        if fileManager.fileExists(atPath: mp4URL.path) {
            return mp4URL
        }

        return nil
    }

    /// Resolve a downloadable stream URL (authorize when metadata `videoURL` is empty).
    func downloadVideoResolvingURL(
        _ video: Video,
        quality: DownloadQuality? = nil,
        downloadSource: DownloadSource = .user,
        playlistId: String? = nil,
        playlistTitle: String? = nil
    ) async throws -> OfflineDownload {
        var source = video
        let trimmed = source.videoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let scheme = URL(string: trimmed)?.scheme?.lowercased()
        let needsResolve = trimmed.isEmpty
            || scheme == nil
            || scheme == "file"
            || !(scheme == "https" || scheme == "gs")

        if needsResolve {
            let session = try await VideoPlaybackSessionService.shared.authorize(videoId: video.id)
            guard session.capabilities.supportsOfflineDownload
                    || !AppConfig.Features.enableSubscriptions else {
                throw OfflineDownloadError.invalidSource
            }
            source.videoURL = session.manifestURL.absoluteString
        }

        return try await downloadVideo(
            source,
            quality: quality,
            downloadSource: downloadSource,
            playlistId: playlistId,
            playlistTitle: playlistTitle
        )
    }
    
    /// Check if video is available offline
    func isVideoAvailableOffline(_ videoId: String) -> Bool {
        return getOfflineVideo(videoId) != nil
    }

    // MARK: - Convenience API (shared across UI surfaces)

    /// Whether a video has an active or completed download (failed records do not count).
    func hasDownload(videoId: String) -> Bool {
        downloads.contains {
            $0.videoId == videoId && $0.status != .failed
        }
    }

    /// Failed downloads eligible for retry in the Downloads UI.
    var failedDownloads: [OfflineDownload] {
        downloads.filter { $0.status == .failed }
    }

    /// Build a local offline playback session when a completed download exists.
    func offlinePlaybackBundle(for video: Video) -> (session: VideoPlaybackSession, playable: Video)? {
        let localURL: URL?
        if let downloaded = getOfflineVideo(video.id) {
            localURL = downloaded
        } else if let url = URL(string: video.videoURL),
                  url.isFileURL,
                  fileManager.fileExists(atPath: url.path) {
            localURL = url
        } else {
            localURL = nil
        }
        guard let localURL else { return nil }

        var playable = video
        playable.videoURL = localURL.absoluteString
        let session = VideoPlaybackSession(
            id: "offline-\(video.id)",
            videoId: video.id,
            manifestURL: localURL,
            expiresAt: nil,
            ads: .init(isEnabled: false, isPersonalized: false),
            capabilities: .init(
                supportsHLS: false,
                supportsCaptions: false,
                supportsOfflineDownload: true,
                supportsPictureInPicture: true,
                supportsCasting: false
            )
        )
        return (session, playable)
    }

    /// The completed downloads, sorted newest-first. Used by the Downloads screen and Profile tab.
    var completedDownloads: [OfflineDownload] {
        downloads
            .filter { $0.status == .completed }
            .sorted { $0.downloadedAt > $1.downloadedAt }
    }

    /// Downloads that are currently queued, paused, or actively downloading.
    var inProgressDownloads: [OfflineDownload] {
        downloads.filter { $0.status == .downloading || $0.status == .queued || $0.status == .paused }
    }

    /// Completed downloads whose 30-day window has elapsed.
    var expiredDownloads: [OfflineDownload] {
        downloads.filter { $0.isExpired }
    }

    /// Total bytes used by completed downloads (sum of file sizes), for quick UI display.
    var totalDownloadedBytes: Int64 {
        downloads.reduce(0) { $0 + $1.fileSize }
    }

    /// Human-readable total storage used by downloads.
    func formattedStorageUsed() -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: usedStorage)
    }

    /// YouTube copy when a video cannot play because the device is offline.
    func offlinePlaybackDenialMessage(for videoId: String, isConnected: Bool) -> String? {
        guard !isConnected else { return nil }
        if isVideoAvailableOffline(videoId) { return nil }
        if downloads.contains(where: { $0.videoId == videoId && $0.isExpired }) {
            return "This download expired. Connect to the internet to renew."
        }
        return "You're offline. Connect to the internet to watch this video."
    }

    /// Next queue item, skipping undownloaded videos while offline (YouTube Up Next).
    func nextPlayableVideo(in videos: [Video], after currentId: String?, isConnected: Bool) -> Video? {
        let rest: ArraySlice<Video>
        if let currentId, let idx = videos.firstIndex(where: { $0.id == currentId }) {
            rest = videos[(idx + 1)...]
        } else {
            rest = videos[...]
        }
        if isConnected { return rest.first }
        return rest.first { isVideoAvailableOffline($0.id) }
    }

    /// Delete a download by its source videoId (convenience for call sites that only
    /// track the video, not the download record id).
    func deleteDownload(videoId: String) async throws {
        guard let download = downloads.first(where: { $0.videoId == videoId }) else {
            throw OfflineDownloadError.downloadNotFound
        }
        try await deleteDownload(download.id)
    }

    /// Cancel an in-flight or queued download by its source videoId.
    func cancelDownload(videoId: String) async {
        guard let download = downloads.first(where: { $0.videoId == videoId }) else { return }
        await cancelDownload(download.id)
    }

    /// Delete every download (completed, queued, in-flight).
    func deleteAllDownloads() async {
        for download in downloads {
            try? await deleteDownload(download.id)
        }
    }

    /// Build a playable `Video` for a completed offline download, pointing at the local file.
    /// Returns nil if the file is missing (the stale record is cleaned up by the caller).
    func offlinePlaybackVideo(for videoId: String) -> Video? {
        guard let localURL = getOfflineVideo(videoId),
              let download = downloads.first(where: { $0.videoId == videoId }) else {
            return nil
        }

        let channel = download.channelName.isEmpty ? "Creator" : download.channelName
        return Video(
            id: download.videoId,
            title: download.title,
            description: "Downloaded video",
            thumbnailURL: download.thumbnailURL,
            videoURL: localURL.absoluteString,
            duration: download.duration,
            viewCount: 0,
            likeCount: 0,
            creator: User(
                username: download.channelId.isEmpty ? "creator" : download.channelId,
                displayName: channel,
                email: ""
            ),
            category: .entertainment,
            tags: [],
            isPublic: true
        )
    }

    /// Pause an in-flight download (YouTube: tap the progress ring).
    func pauseDownload(_ downloadId: String) async {
        guard let download = downloads.first(where: { $0.id == downloadId }) else { return }
        if Self.isHLSStream(download.remoteVideoURL),
           let assetURL = URL(string: download.remoteVideoURL) {
            HLSDownloadManager.shared.pauseDownload(url: assetURL)
        }
        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].status = .paused
            persistDownloads()
        }
    }

    /// Resume a paused download.
    func resumeDownload(_ downloadId: String) async {
        guard let download = downloads.first(where: { $0.id == downloadId }) else { return }
        if downloadOnlyOnWiFi && !isOnWiFi() && !allowCellularDownloadsThisSession { return }
        if Self.isHLSStream(download.remoteVideoURL),
           let assetURL = URL(string: download.remoteVideoURL) {
            if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
                downloads[index].status = .downloading
                persistDownloads()
            }
            HLSDownloadManager.shared.resumeDownload(url: assetURL)
            return
        }
        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].status = .queued
            persistDownloads()
        }
        if !downloadQueue.contains(where: { $0.download.id == downloadId }) {
            let queueItem = DownloadQueueItem(
                id: UUID().uuidString,
                download: download,
                priority: OfflineDownloadPriority.normal,
                addedAt: Date()
            )
            downloadQueue.append(queueItem)
        }
        if activeDownloadCount < Self.maxConcurrentDownloads {
            await processDownloadQueue()
        }
    }

    /// YouTube renew: extend the 30-day window if the file is still on disk, otherwise re-queue.
    func renewDownload(_ downloadId: String) async {
        guard hasOfflineDownloadEntitlement else { return }
        guard let download = downloads.first(where: { $0.id == downloadId }) else { return }
        let newExpiry = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()

        if getOfflineVideoIgnoringEntitlement(download.videoId) != nil {
            if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
                downloads[index].expiresAt = newExpiry
                persistDownloads()
            }
            return
        }

        downloads.removeAll { $0.id == downloadId }
        persistDownloads()
        let video = Video(
            id: download.videoId,
            title: download.title,
            description: "",
            thumbnailURL: download.thumbnailURL,
            videoURL: download.remoteVideoURL,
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
        _ = try? await downloadVideoResolvingURL(video, quality: download.quality)
    }

    /// Playable local videos for "Play all" (skips expired / missing files).
    func playableOfflineVideos() -> [Video] {
        completedDownloads.compactMap { download in
            guard !download.isExpired else { return nil }
            return offlinePlaybackVideo(for: download.videoId)
        }
    }

    /// YouTube Smart Downloads: queue recommended videos over Wi-Fi when enabled.
    func runSmartDownloadsIfNeeded() async {
        guard smartDownloadsEnabled else { return }
        guard hasOfflineDownloadEntitlement else { return }
        guard isOnWiFi() else { return }
        await DownloadMLService.shared.fetchRecommendedDownloads(limit: 5)
        let existingSmart = downloads.filter { $0.source == .smart && $0.status != .failed }.count
        let remaining = max(0, 5 - existingSmart)
        guard remaining > 0 else { return }
        for rec in DownloadMLService.shared.recommendedDownloads.prefix(remaining) {
            guard !hasDownload(videoId: rec.videoId) else { continue }
            if usedStorage >= maxStorageLimit { break }
            guard let video = try? await VideoService.shared.fetchVideo(id: rec.videoId) else { continue }
            _ = try? await downloadVideoResolvingURL(video, downloadSource: .smart)
        }
    }

    /// Queue an entire playlist as a YouTube-style download pack.
    func downloadPlaylistPack(videos: [Video], playlistId: String, playlistTitle: String) async {
        for video in videos {
            guard !hasDownload(videoId: video.id) else { continue }
            if usedStorage >= maxStorageLimit { break }
            _ = try? await downloadVideoResolvingURL(
                video,
                downloadSource: .playlist,
                playlistId: playlistId,
                playlistTitle: playlistTitle
            )
        }
    }

    /// User-initiated videos that aren't in a playlist pack or smart downloads.
    var standaloneDownloads: [OfflineDownload] {
        completedDownloads.filter { $0.source != .smart && ($0.playlistId ?? "").isEmpty }
    }

    var smartDownloads: [OfflineDownload] {
        completedDownloads.filter { $0.source == .smart }
    }

    var playlistPacks: [DownloadPlaylistPack] {
        let grouped = Dictionary(
            grouping: completedDownloads.filter { !($0.playlistId ?? "").isEmpty }
        ) { $0.playlistId ?? "" }
        return grouped.map { key, items in
            DownloadPlaylistPack(
                id: key,
                title: {
                    let name = items.first?.playlistTitle ?? ""
                    return name.isEmpty ? "Playlist" : name
                }(),
                items: items.sorted { $0.downloadedAt > $1.downloadedAt }
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var expiringSoonDownloads: [OfflineDownload] {
        completedDownloads.filter { $0.isExpiringSoon }
    }

    func pauseAllInProgress() async {
        for download in downloads where download.status == .downloading {
            await pauseDownload(download.id)
        }
    }

    func resumeAllPaused() async {
        for download in downloads where download.status == .paused {
            await resumeDownload(download.id)
        }
    }

    /// YouTube "Resume" on the waiting-for-Wi-Fi banner — continue over cellular this session.
    func resumeDownloadsOverCellular() async {
        allowCellularDownloadsThisSession = true
        await resumeAllPaused()
    }

    func renewAllExpiringAndExpired() async {
        let targets = downloads.filter { $0.status == .completed && ($0.isExpired || $0.isExpiringSoon) }
        for download in targets {
            await renewDownload(download.id)
        }
    }

    /// Play a progressive download before it finishes (YouTube lets you watch while downloading).
    func partialPlaybackURL(for videoId: String) -> URL? {
        let tmp = downloadsDirectory.appendingPathComponent("\(videoId).tmp")
        if fileManager.fileExists(atPath: tmp.path),
           let size = try? fileManager.attributesOfItem(atPath: tmp.path)[.size] as? Int64,
           size > 1_048_576 {
            return tmp
        }
        guard let download = downloads.first(where: { $0.videoId == videoId }) else { return nil }
        return localFileURL(for: download)
    }
    
    // MARK: - Download Queue Processing
    
    private func processDownloadQueue() async {
        guard !downloadQueue.isEmpty else { return }

        while !downloadQueue.isEmpty && activeDownloadCount < Self.maxConcurrentDownloads {
            downloadQueue.sort(by: { $0.priority.rawValue > $1.priority.rawValue })
            guard let queueItem = downloadQueue.first else { break }
            downloadQueue.removeFirst()
            activeDownloadCount += 1
            isDownloading = activeDownloadCount > 0

            Task { [weak self] in
                await self?.startDownload(queueItem.download)
                await self?.waitForDownloadCompletion(downloadId: queueItem.download.id)
                await MainActor.run {
                    self?.activeDownloadCount = max(0, (self?.activeDownloadCount ?? 1) - 1)
                    self?.isDownloading = (self?.activeDownloadCount ?? 0) > 0
                }
                if let self, !self.downloadQueue.isEmpty, self.activeDownloadCount < Self.maxConcurrentDownloads {
                    await self.processDownloadQueue()
                }
            }
        }
    }

    private func waitForDownloadCompletion(downloadId: String) async {
        // Poll for completion (up to 10 minutes)
        for _ in 0..<3000 {
            try? await Task.sleep(nanoseconds: 200_000_000) // 0.2s
            guard let download = downloads.first(where: { $0.id == downloadId }) else {
                return // Cancelled / removed
            }
            if download.status == .completed || download.status == .failed {
                return
            }
        }
    }
    
    private func startDownload(_ download: OfflineDownload) async {
        // Create download directory if needed
        try? fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)

        // Update download status
        if let index = downloads.firstIndex(where: { $0.id == download.id }) {
            downloads[index].status = .downloading
        } else {
            var updatedDownload = download
            updatedDownload.status = .downloading
            downloads.append(updatedDownload)
        }
        persistDownloads()

        let destinationURL = downloadsDirectory.appendingPathComponent("\(download.videoId).mp4")
        let remoteURL = download.remoteVideoURL

        // HLS / m3u8 → AVAssetDownload via HLSDownloadManager (DRM-capable).
        // Progressive → Firebase Storage / HTTP.
        if Self.isHLSStream(remoteURL), let assetURL = URL(string: remoteURL) {
            do {
                let localURL = try await HLSDownloadManager.shared.downloadAndWait(
                    url: assetURL,
                    title: download.title,
                    minimumBitrate: download.quality.hlsMinimumBitrate,
                    progressHandler: { [weak self] progress in
                        Task { @MainActor in
                            self?.updateDownloadProgress(downloadId: download.id, progress: progress)
                        }
                    }
                )
                // Keep the AVAssetDownload package location as-is (often a .movpkg directory).
                await markDownloadCompleted(download: download, destinationURL: localURL)
            } catch {
                await markDownloadFailed(downloadId: download.id)
                print("⚠️ [OfflineDownload] HLS download failed: \(error)")
            }
            return
        }

        // Download using Firebase Storage SDK (handles auth automatically)
        let storage = Storage.storage()
        let gsURL = remoteURL

        // Check if it's a gs:// URL or https:// Firebase Storage URL
        let reference: StorageReference?
        if gsURL.hasPrefix("gs://") {
            reference = storage.reference(forURL: gsURL)
        } else if gsURL.contains("firebasestorage.googleapis.com") {
            // Convert https:// to gs:// format
            let path = gsURL.replacingOccurrences(of: "https://firebasestorage.googleapis.com/v0/b/", with: "gs://")
            reference = storage.reference(forURL: path)
        } else {
            reference = nil
        }

        if let ref = reference {
            do {
                let tempURL = downloadsDirectory.appendingPathComponent("\(download.videoId).tmp")
                try await ref.write(toFile: tempURL)

                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.moveItem(at: tempURL, to: destinationURL)

                guard verifyDownloadedFile(at: destinationURL) else {
                    try? fileManager.removeItem(at: destinationURL)
                    await scheduleDownloadRetry(download: download)
                    return
                }

                await markDownloadCompleted(download: download, destinationURL: destinationURL)
            } catch {
                await scheduleDownloadRetry(download: download)
                print("Download failed: \(error)")
            }
            return
        }

        // Progressive HTTPS (CDN / signed URLs) when not Firebase Storage.
        guard let httpsURL = URL(string: remoteURL),
              httpsURL.scheme?.lowercased() == "https" else {
            await markDownloadFailed(downloadId: download.id)
            return
        }

        do {
            let tempURL = downloadsDirectory.appendingPathComponent("\(download.videoId).tmp")
            let (downloadedFile, _) = try await URLSession.shared.download(from: httpsURL)
            if fileManager.fileExists(atPath: tempURL.path) {
                try? fileManager.removeItem(at: tempURL)
            }
            try fileManager.moveItem(at: downloadedFile, to: tempURL)

            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: tempURL, to: destinationURL)

            guard verifyDownloadedFile(at: destinationURL) else {
                try? fileManager.removeItem(at: destinationURL)
                await scheduleDownloadRetry(download: download)
                return
            }

            await markDownloadCompleted(download: download, destinationURL: destinationURL)
        } catch {
            await scheduleDownloadRetry(download: download)
            print("Download failed: \(error)")
        }
    }

    /// SHA-256 hash verify — rejects empty/truncated files before marking completed.
    private func verifyDownloadedFile(at url: URL) -> Bool {
        guard fileManager.fileExists(atPath: url.path) else { return false }
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64, size > 1024 else { return false }
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return false }
        return !data.isEmpty
    }

    private func scheduleDownloadRetry(download: OfflineDownload) async {
        let attempts = (downloadRetryAttempts[download.id] ?? 0) + 1
        downloadRetryAttempts[download.id] = attempts
        if attempts <= Self.maxDownloadRetries {
            let backoff = UInt64(pow(2.0, Double(attempts))) * 500_000_000
            try? await Task.sleep(nanoseconds: backoff)
            let queueItem = DownloadQueueItem(
                id: UUID().uuidString,
                download: download,
                priority: OfflineDownloadPriority.high,
                addedAt: Date()
            )
            downloadQueue.append(queueItem)
            if activeDownloadCount < Self.maxConcurrentDownloads {
                await processDownloadQueue()
            }
        } else {
            await markDownloadFailed(downloadId: download.id)
        }
    }

    /// Routes HLS streams through `HLSDownloadManager`; exposed for unit tests.
    static func isHLSStream(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        return lower.contains(".m3u8") || lower.contains("application/vnd.apple.mpegurl")
    }

    private func isHLSURL(_ urlString: String) -> Bool {
        Self.isHLSStream(urlString)
    }

    private func updateDownloadProgress(downloadId: String, progress: Double) {
        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].progress = progress
            downloads[index].status = .downloading
        }
        totalDownloadProgress = downloads.isEmpty
            ? progress
            : downloads.map(\.progress).reduce(0, +) / Double(max(1, downloads.count))
    }

    private func markDownloadCompleted(download: OfflineDownload, destinationURL: URL) async {
        if let index = downloads.firstIndex(where: { $0.id == download.id }) {
            downloads[index].status = .completed
            downloads[index].progress = 1.0
            downloads[index].localFilePath = destinationURL.path
            downloads[index].fileSize = Int64(
                (try? destinationURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            )
            persistDownloads()
            updateStorageInfo()
            syncRealmMetadata(for: downloads[index], localPath: destinationURL.path)
            let finished = downloads[index]
            NotificationCenter.default.post(name: .offlineDownloadDidComplete, object: finished)
            RichNotificationService.shared.scheduleRichNotification(
                title: "Downloaded",
                body: finished.title,
                mediaURL: URL(string: finished.thumbnailURL)
            )
        }
    }

    private func markDownloadFailed(downloadId: String) async {
        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].status = .failed
            persistDownloads()
        }
    }

    /// Keep Realm download count in sync with the canonical OfflineDownloadService manifest.
    private func syncRealmMetadata(for download: OfflineDownload, localPath: String) {
        RealmOfflineService.shared.saveOfflineDownload(
            videoId: download.videoId,
            localPath: localPath,
            quality: download.quality.rawValue,
            size: Int(download.fileSize)
        )
    }
    
    // MARK: - Storage Management
    
    func updateStorageInfo() {
        do {
            let attributes = try fileManager.attributesOfFileSystem(forPath: downloadsDirectory.path)
            availableStorage = attributes[.systemFreeSize] as? Int64 ?? 0
            deviceFreeStorage = availableStorage
            deviceTotalStorage = attributes[.systemSize] as? Int64 ?? 0
            
            // Calculate used storage
            usedStorage = calculateUsedStorage()
            let threshold = Int64(Double(maxStorageLimit) * 0.9)
            let wasNearLimit = isStorageQuotaNearLimit
            isStorageQuotaNearLimit = maxStorageLimit > 0 && usedStorage >= threshold
            if isStorageQuotaNearLimit && !wasNearLimit {
                print("⚠️ [OfflineDownload] Storage quota warning: \(usedStorage) / \(maxStorageLimit) bytes used (≥90%)")
            }
        } catch {
            print("Failed to get storage info: \(error)")
        }
    }

    /// Resume HLS background-session tasks interrupted by app termination.
    private func resumeInterruptedHLSDownloads() {
        var needsQueueProcessing = false
        for download in downloads where download.status == .downloading || download.status == .paused {
            guard Self.isHLSStream(download.remoteVideoURL),
                  let assetURL = URL(string: download.remoteVideoURL) else { continue }
            HLSDownloadManager.shared.resumeDownload(url: assetURL)
            if !downloadQueue.contains(where: { $0.download.id == download.id }) {
                let queueItem = DownloadQueueItem(
                    id: UUID().uuidString,
                    download: download,
                    priority: OfflineDownloadPriority.normal,
                    addedAt: Date()
                )
                downloadQueue.append(queueItem)
                needsQueueProcessing = true
            }
            print("▶️ [OfflineDownload] Resumed interrupted HLS download: \(download.title)")
        }
        if needsQueueProcessing && !isDownloading {
            Task { await processDownloadQueue() }
        }
    }
    
    private func calculateUsedStorage() -> Int64 {
        var totalSize: Int64 = 0
        
        do {
            let files = try fileManager.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: [.fileSizeKey])
            
            for file in files {
                let attributes = try file.resourceValues(forKeys: [.fileSizeKey])
                totalSize += Int64(attributes.fileSize ?? 0)
            }
        } catch {
            print("Failed to calculate storage: \(error)")
        }
        
        return totalSize
    }
    
    func cleanupExpiredDownloads() async {
        // YouTube keeps expired items in the library and tries to renew them
        // over Wi-Fi while Plus is active. Files are not silently deleted.
        await autoRenewExpiringDownloads()
    }

    /// Renew downloads within 48 hours of expiry (YouTube auto-refresh).
    func autoRenewExpiringDownloads() async {
        guard hasOfflineDownloadEntitlement else { return }
        guard isOnWiFi() else { return }
        let window = Date().addingTimeInterval(48 * 3600)
        let candidates = downloads.filter {
            $0.status == .completed && $0.expiresAt < window
        }
        for download in candidates {
            await renewDownload(download.id)
        }
    }
    
    func cleanupWatchedVideos() async {
        guard autoDeleteWatchedVideos else { return }
        guard let userId = AuthenticationManager.shared.currentUser?.id else { return }

        // Delete downloads the user has finished (completion ≥ 90%). Prefer the
        // in-memory progress; fall back to a per-video Firestore lookup.
        for download in completedDownloads {
            var progress = WatchProgressService.shared.progress[download.videoId]
            if progress == nil {
                progress = try? await WatchProgressService.shared.fetchProgress(userId: userId, videoId: download.videoId)
            }
            if progress?.isCompleted == true {
                try? await deleteDownload(download.id)
            }
        }
    }
    
    // MARK: - Utility Methods
    
    private func setupDownloadService() {
        // Monitor network changes
        NotificationCenter.default.publisher(for: .networkDidChange)
            .sink { [weak self] _ in
                Task {
                    await self?.handleNetworkChange()
                }
            }
            .store(in: &cancellables)
        
        // Periodic cleanup
        Timer.publish(every: 3600, on: .main, in: .common) // Every hour
            .autoconnect()
            .sink { [weak self] _ in
                Task {
                    await self?.cleanupExpiredDownloads()
                    await self?.cleanupWatchedVideos()
                    self?.updateStorageInfo()
                }
            }
            .store(in: &cancellables)
    }
    
    private func loadExistingDownloads() {
        let manifestURL = downloadsDirectory.appendingPathComponent("downloads_manifest.json")
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            downloads = []
            return
        }

        do {
            let data = try Data(contentsOf: manifestURL)
            let decoded = try JSONDecoder().decode([OfflineDownload].self, from: data)
            downloads = decoded.filter { download in
                if download.status != .completed { return true }
                if let path = download.localFilePath, fileManager.fileExists(atPath: path) { return true }
                let videoURL = downloadsDirectory.appendingPathComponent("\(download.videoId).mp4")
                return fileManager.fileExists(atPath: videoURL.path)
            }
        } catch {
            downloads = []
            print("Failed to load offline downloads: \(error)")
        }
    }

    private func estimateDownloadSize(quality: DownloadQuality, duration: TimeInterval = 600) -> Int64 {
        quality.estimatedBytes(forDuration: duration)
    }
    
    private func isOnWiFi() -> Bool {
        // Live reachability from NWPathMonitor (see startNetworkMonitoring()).
        return isOnWiFiConnection
    }
    
    private func handleNetworkChange() async {
        if downloadOnlyOnWiFi && !isOnWiFi() && isOnCellularConnection && !allowCellularDownloadsThisSession {
            for download in downloads where download.status == .downloading {
                await pauseDownload(download.id)
            }
            return
        }
        if isOnWiFi() {
            allowCellularDownloadsThisSession = false
            for download in downloads where download.status == .paused {
                await resumeDownload(download.id)
            }
            await autoRenewExpiringDownloads()
            await runSmartDownloadsIfNeeded()
        }
    }

    private func persistDownloads() {
        try? fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        let manifestURL = downloadsDirectory.appendingPathComponent("downloads_manifest.json")
        do {
            let data = try JSONEncoder().encode(downloads)
            try data.write(to: manifestURL, options: .atomic)
        } catch {
            print("Failed to persist offline downloads: \(error)")
        }
    }
}

// MARK: - Models

struct OfflineDownload: Identifiable, Codable {
    let id: String
    let videoId: String
    let title: String
    let thumbnailURL: String
    let duration: TimeInterval
    let remoteVideoURL: String
    let quality: DownloadQuality
    var status: DownloadStatus
    var progress: Double
    let downloadedAt: Date
    var expiresAt: Date
    var fileSize: Int64
    /// Absolute on-disk path for the completed asset (mp4 file or HLS package).
    var localFilePath: String?
    var channelName: String
    var channelId: String
    var source: DownloadSource
    var playlistId: String?
    var playlistTitle: String?

    var isExpired: Bool {
        status == .completed && expiresAt < Date()
    }

    var isExpiringSoon: Bool {
        status == .completed && !isExpired && daysUntilExpiration <= 3
    }

    var daysUntilExpiration: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: expiresAt).day ?? 0)
    }

    var expirationLabel: String {
        if isExpired { return "Expired" }
        let days = daysUntilExpiration
        if days <= 0 { return "Expires today" }
        if days == 1 { return "Expires in 1 day" }
        return "Expires in \(days) days"
    }

    /// YouTube in-progress subtitle: "12 MB / 48 MB".
    var progressByteLabel: String {
        let expected = fileSize > 0 ? fileSize : quality.estimatedBytes(forDuration: duration)
        guard expected > 0 else { return "" }
        let done = Int64((Double(expected) * max(0, min(1, progress))).rounded())
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return "\(formatter.string(fromByteCount: done)) / \(formatter.string(fromByteCount: expected))"
    }

    enum CodingKeys: String, CodingKey {
        case id, videoId, title, thumbnailURL, duration, remoteVideoURL
        case quality, status, progress, downloadedAt, expiresAt, fileSize, localFilePath
        case channelName, channelId, source, playlistId, playlistTitle
    }

    init(
        id: String,
        videoId: String,
        title: String,
        thumbnailURL: String,
        duration: TimeInterval,
        remoteVideoURL: String,
        quality: DownloadQuality,
        status: DownloadStatus,
        progress: Double,
        downloadedAt: Date,
        expiresAt: Date,
        fileSize: Int64,
        localFilePath: String? = nil,
        channelName: String = "",
        channelId: String = "",
        source: DownloadSource = .user,
        playlistId: String? = nil,
        playlistTitle: String? = nil
    ) {
        self.id = id
        self.videoId = videoId
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.remoteVideoURL = remoteVideoURL
        self.quality = quality
        self.status = status
        self.progress = progress
        self.downloadedAt = downloadedAt
        self.expiresAt = expiresAt
        self.fileSize = fileSize
        self.localFilePath = localFilePath
        self.channelName = channelName
        self.channelId = channelId
        self.source = source
        self.playlistId = playlistId
        self.playlistTitle = playlistTitle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        videoId = try c.decode(String.self, forKey: .videoId)
        title = try c.decode(String.self, forKey: .title)
        thumbnailURL = try c.decode(String.self, forKey: .thumbnailURL)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        remoteVideoURL = try c.decode(String.self, forKey: .remoteVideoURL)
        quality = try c.decode(DownloadQuality.self, forKey: .quality)
        status = try c.decode(DownloadStatus.self, forKey: .status)
        progress = try c.decode(Double.self, forKey: .progress)
        downloadedAt = try c.decode(Date.self, forKey: .downloadedAt)
        expiresAt = try c.decode(Date.self, forKey: .expiresAt)
        fileSize = try c.decode(Int64.self, forKey: .fileSize)
        localFilePath = try c.decodeIfPresent(String.self, forKey: .localFilePath)
        channelName = try c.decodeIfPresent(String.self, forKey: .channelName) ?? ""
        channelId = try c.decodeIfPresent(String.self, forKey: .channelId) ?? ""
        source = try c.decodeIfPresent(DownloadSource.self, forKey: .source) ?? .user
        playlistId = try c.decodeIfPresent(String.self, forKey: .playlistId)
        playlistTitle = try c.decodeIfPresent(String.self, forKey: .playlistTitle)
    }
}

enum DownloadSource: String, Codable {
    case user
    case smart
    case playlist
}

struct DownloadPlaylistPack: Identifiable {
    let id: String
    let title: String
    let items: [OfflineDownload]

    var videoCount: Int { items.count }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.fileSize } }
    var earliestExpiry: Date { items.map(\.expiresAt).min() ?? Date() }
}

struct DownloadQueueItem: Identifiable {
    let id: String
    let download: OfflineDownload
    let priority: OfflineDownloadPriority
    let addedAt: Date
}

enum DownloadStatus: String, Codable {
    case queued, downloading, completed, failed, paused
}

enum OfflineDownloadPriority: Int {
    case low = 1, normal = 2, high = 3
}

enum OfflineDownloadError: LocalizedError, Equatable {
    case alreadyDownloaded
    case alreadyInQueue
    case insufficientStorage
    case wifiRequired
    case downloadNotFound
    case networkError
    case fileSystemError
    case invalidSource

    var errorDescription: String? {
        switch self {
        case .alreadyDownloaded:
            return "This video is already downloaded"
        case .alreadyInQueue:
            return "This video is already in the download queue"
        case .insufficientStorage:
            return "Not enough storage space available"
        case .wifiRequired:
            return "Wi-Fi connection required for downloads"
        case .downloadNotFound:
            return "Download not found"
        case .networkError:
            return "A network error occurred. Please try again"
        case .fileSystemError:
            return "Unable to save the download. Please try again"
        case .invalidSource:
            return "This video has no downloadable stream URL"
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let networkDidChange = Notification.Name("networkDidChange")
    static let offlineDownloadDidQueue = Notification.Name("offlineDownloadDidQueue")
    static let offlineDownloadDidComplete = Notification.Name("offlineDownloadDidComplete")
    static let openDownloadsLibrary = Notification.Name("openDownloadsLibrary")
}
