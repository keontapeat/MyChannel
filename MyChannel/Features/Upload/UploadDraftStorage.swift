//
//  UploadDraftStorage.swift
//  MyChannel
//
//  Created by AI Assistant on 8/13/25.
//

import Foundation
import SwiftUI

struct UploadDraft: Codable, Identifiable {
    let id: String
    let createdAt: Date
    var title: String
    var description: String
    var tags: [String]
    var category: VideoCategory
    var isPublic: Bool
    var isUnlisted: Bool
    var monetizationEnabled: Bool
    var localVideoPath: String
    var isScheduled: Bool
    var scheduledDate: Date?
    var isPremiere: Bool
    var madeForKids: Bool
    var ageRestricted: Bool
    var allowComments: Bool
    var allowEmbedding: Bool
    var notifySubscribers: Bool
    var language: String
    var license: VideoLicense
    var filmingLocation: String
    var blockedRegionCodes: String
    var isFlicksMode: Bool
    var enableAutoDub: Bool
    var autoDubLanguages: [String]

    init(
        id: String = UUID().uuidString,
        createdAt: Date = Date(),
        title: String,
        description: String,
        tags: [String],
        category: VideoCategory,
        isPublic: Bool,
        isUnlisted: Bool = false,
        monetizationEnabled: Bool,
        localVideoPath: String,
        isScheduled: Bool = false,
        scheduledDate: Date? = nil,
        isPremiere: Bool = false,
        madeForKids: Bool = false,
        ageRestricted: Bool = false,
        allowComments: Bool = true,
        allowEmbedding: Bool = true,
        notifySubscribers: Bool = true,
        language: String = "en",
        license: VideoLicense = .standard,
        filmingLocation: String = "",
        blockedRegionCodes: String = "",
        isFlicksMode: Bool = false,
        enableAutoDub: Bool = false,
        autoDubLanguages: [String] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.title = title
        self.description = description
        self.tags = tags
        self.category = category
        self.isPublic = isPublic
        self.isUnlisted = isUnlisted
        self.monetizationEnabled = monetizationEnabled
        self.localVideoPath = localVideoPath
        self.isScheduled = isScheduled
        self.scheduledDate = scheduledDate
        self.isPremiere = isPremiere
        self.madeForKids = madeForKids
        self.ageRestricted = ageRestricted
        self.allowComments = allowComments
        self.allowEmbedding = allowEmbedding
        self.notifySubscribers = notifySubscribers
        self.language = language
        self.license = license
        self.filmingLocation = filmingLocation
        self.blockedRegionCodes = blockedRegionCodes
        self.isFlicksMode = isFlicksMode
        self.enableAutoDub = enableAutoDub
        self.autoDubLanguages = autoDubLanguages
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        category = try container.decodeIfPresent(VideoCategory.self, forKey: .category) ?? .entertainment
        isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic) ?? true
        isUnlisted = try container.decodeIfPresent(Bool.self, forKey: .isUnlisted) ?? false
        monetizationEnabled = try container.decodeIfPresent(Bool.self, forKey: .monetizationEnabled) ?? true
        localVideoPath = try container.decode(String.self, forKey: .localVideoPath)
        isScheduled = try container.decodeIfPresent(Bool.self, forKey: .isScheduled) ?? false
        scheduledDate = try container.decodeIfPresent(Date.self, forKey: .scheduledDate)
        isPremiere = try container.decodeIfPresent(Bool.self, forKey: .isPremiere) ?? false
        madeForKids = try container.decodeIfPresent(Bool.self, forKey: .madeForKids) ?? false
        ageRestricted = try container.decodeIfPresent(Bool.self, forKey: .ageRestricted) ?? false
        allowComments = try container.decodeIfPresent(Bool.self, forKey: .allowComments) ?? true
        allowEmbedding = try container.decodeIfPresent(Bool.self, forKey: .allowEmbedding) ?? true
        notifySubscribers = try container.decodeIfPresent(Bool.self, forKey: .notifySubscribers) ?? true
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? "en"
        license = try container.decodeIfPresent(VideoLicense.self, forKey: .license) ?? .standard
        filmingLocation = try container.decodeIfPresent(String.self, forKey: .filmingLocation) ?? ""
        blockedRegionCodes = try container.decodeIfPresent(String.self, forKey: .blockedRegionCodes) ?? ""
        isFlicksMode = try container.decodeIfPresent(Bool.self, forKey: .isFlicksMode) ?? false
        enableAutoDub = try container.decodeIfPresent(Bool.self, forKey: .enableAutoDub) ?? false
        autoDubLanguages = try container.decodeIfPresent([String].self, forKey: .autoDubLanguages) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(title, forKey: .title)
        try container.encode(description, forKey: .description)
        try container.encode(tags, forKey: .tags)
        try container.encode(category, forKey: .category)
        try container.encode(isPublic, forKey: .isPublic)
        try container.encode(isUnlisted, forKey: .isUnlisted)
        try container.encode(monetizationEnabled, forKey: .monetizationEnabled)
        try container.encode(localVideoPath, forKey: .localVideoPath)
        try container.encode(isScheduled, forKey: .isScheduled)
        try container.encodeIfPresent(scheduledDate, forKey: .scheduledDate)
        try container.encode(isPremiere, forKey: .isPremiere)
        try container.encode(madeForKids, forKey: .madeForKids)
        try container.encode(ageRestricted, forKey: .ageRestricted)
        try container.encode(allowComments, forKey: .allowComments)
        try container.encode(allowEmbedding, forKey: .allowEmbedding)
        try container.encode(notifySubscribers, forKey: .notifySubscribers)
        try container.encode(language, forKey: .language)
        try container.encode(license, forKey: .license)
        try container.encode(filmingLocation, forKey: .filmingLocation)
        try container.encode(blockedRegionCodes, forKey: .blockedRegionCodes)
        try container.encode(isFlicksMode, forKey: .isFlicksMode)
        try container.encode(enableAutoDub, forKey: .enableAutoDub)
        try container.encode(autoDubLanguages, forKey: .autoDubLanguages)
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, title, description, tags, category, isPublic, isUnlisted
        case monetizationEnabled, localVideoPath, isScheduled, scheduledDate, isPremiere
        case madeForKids, ageRestricted, allowComments, allowEmbedding, notifySubscribers
        case language, license, filmingLocation, blockedRegionCodes, isFlicksMode
        case enableAutoDub, autoDubLanguages
    }
}

@MainActor
final class UploadDraftStorage: ObservableObject {
    static let shared = UploadDraftStorage()
    private let key = "upload_drafts_v1"
    
    @Published private(set) var drafts: [UploadDraft] = []
    
    private init() {
        load()
        purgeExpiredDrafts()
    }
    
    /// Purges drafts and files older than 14 days to prevent storage leak
    func purgeExpiredDrafts() {
        let expirationInterval: TimeInterval = 14 * 24 * 60 * 60 // 14 days
        let cutoffDate = Date().addingTimeInterval(-expirationInterval)
        
        let expired = drafts.filter { $0.createdAt < cutoffDate }
        if !expired.isEmpty {
            print("🧹 [UploadDraftStorage] Purging \(expired.count) expired drafts older than 14 days.")
            for draft in expired {
                delete(draft)
            }
        }
        
        // Also cleanup orphaned files in drafts directory older than 14 days
        if let dir = try? ensureDraftsDirectory(),
           let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey]) {
            let activePaths = Set(drafts.map { $0.localVideoPath })
            for fileURL in files {
                if !activePaths.contains(fileURL.path) {
                    let attrs = try? fileURL.resourceValues(forKeys: [.creationDateKey])
                    if let creationDate = attrs?.creationDate, creationDate < cutoffDate {
                        print("🧹 [UploadDraftStorage] Purging orphaned draft file: \(fileURL.lastPathComponent)")
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                }
            }
        }
    }
    
    func saveDraft(from manager: VideoUploadManager) async throws -> UploadDraft {
        guard let url = manager.videoURL else { throw UploadError.noVideoSelected }
        let draftsDir = try ensureDraftsDirectory()
        let dst = draftsDir.appendingPathComponent("draft-\(UUID().uuidString).mp4")
        if FileManager.default.fileExists(atPath: dst.path) {
            try? FileManager.default.removeItem(at: dst)
        }
        try await Task.detached(priority: .utility) {
            try FileManager.default.copyItem(at: url, to: dst)
        }.value
        let draft = UploadDraft(
            title: manager.title,
            description: manager.description,
            tags: Array(manager.selectedTags),
            category: manager.selectedCategory,
            isPublic: manager.isPublic,
            isUnlisted: manager.isUnlisted,
            monetizationEnabled: manager.monetizationEnabled,
            localVideoPath: dst.path,
            isScheduled: manager.isScheduled,
            scheduledDate: manager.isScheduled ? manager.scheduledDate : nil,
            isPremiere: manager.isPremiere,
            madeForKids: manager.madeForKids,
            ageRestricted: manager.ageRestricted,
            allowComments: manager.allowComments,
            allowEmbedding: manager.allowEmbedding,
            notifySubscribers: manager.notifySubscribers,
            language: manager.language,
            license: manager.license,
            filmingLocation: manager.filmingLocation,
            blockedRegionCodes: manager.blockedRegionCodes,
            isFlicksMode: manager.isFlicksMode,
            enableAutoDub: manager.enableAutoDub,
            autoDubLanguages: manager.autoDubLanguages
        )
        drafts.insert(draft, at: 0)
        persist()
        return draft
    }
    
    func hydrateManager(_ manager: VideoUploadManager, with draft: UploadDraft) async {
        manager.title = draft.title
        manager.description = draft.description
        manager.selectedTags = Set(draft.tags)
        manager.selectedCategory = draft.category
        manager.isPublic = draft.isPublic
        manager.isUnlisted = draft.isUnlisted
        manager.monetizationEnabled = draft.monetizationEnabled
        manager.isScheduled = draft.isScheduled
        if let scheduledDate = draft.scheduledDate {
            manager.scheduledDate = scheduledDate
        }
        manager.isPremiere = draft.isPremiere
        manager.madeForKids = draft.madeForKids
        manager.ageRestricted = draft.ageRestricted
        manager.allowComments = draft.allowComments
        manager.allowEmbedding = draft.allowEmbedding
        manager.notifySubscribers = draft.notifySubscribers
        manager.language = draft.language
        manager.license = draft.license
        manager.filmingLocation = draft.filmingLocation
        manager.blockedRegionCodes = draft.blockedRegionCodes
        manager.isFlicksMode = draft.isFlicksMode
        manager.enableAutoDub = draft.enableAutoDub
        manager.autoDubLanguages = draft.autoDubLanguages
        let url = URL(fileURLWithPath: draft.localVideoPath)
        await manager.prepareVideo(from: url)
    }
    
    func delete(_ draft: UploadDraft) {
        drafts.removeAll { $0.id == draft.id }
        persist()
        try? FileManager.default.removeItem(atPath: draft.localVideoPath)
    }
    
    func latest() -> UploadDraft? {
        drafts.sorted { $0.createdAt > $1.createdAt }.first
    }
    
    private func persist() {
        do {
            let data = try JSONEncoder().encode(drafts)
            UserDefaults.standard.set(data, forKey: key)
        } catch { }
    }
    
    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([UploadDraft].self, from: data) else { return }
        drafts = decoded
    }
    
    private func ensureDraftsDirectory() throws -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("drafts", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
}

struct UploadPlaylistPicker: View {
    @Binding var selected: Set<String>
    let playlists: [Playlist]

    var body: some View {
        if !playlists.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Playlists")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                ForEach(playlists) { playlist in
                    let isSelected = selected.contains(playlist.id)
                    Button {
                        if isSelected {
                            selected.remove(playlist.id)
                        } else {
                            selected.insert(playlist.id)
                        }
                        HapticManager.shared.impact(style: .light)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(isSelected ? AppTheme.Colors.primary : AppTheme.Colors.textSecondary)
                            Text(playlist.title.isEmpty ? "Untitled playlist" : playlist.title)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(AppTheme.Colors.textPrimary)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(isSelected ? "Remove from" : "Add to") \(playlist.title)")
                }
            }
        }
    }
}

#Preview("UploadDraftStorage") {
    VStack(spacing: 12) {
        Text("Drafts Available")
            .font(.headline)
        Text("Count: \(UploadDraftStorage.shared.drafts.count)")
            .font(.subheadline)
    }
    .padding()
}