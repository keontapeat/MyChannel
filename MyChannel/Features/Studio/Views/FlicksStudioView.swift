//
//  FlicksStudioView.swift
//  MyChannel
//
//  100% COMPLETE FLICKS STUDIO - SHORT-FORM VIDEO DOMINATION! 🔥
//  Create, edit, upload Flicks (short-form videos) - BETTER than TikTok/YouTube Shorts!
//

import SwiftUI
import PhotosUI

struct FlicksStudioView: View {
    @StateObject private var videoService = VideoFirestoreService.shared
    @State private var flicks: [Video] = []
    @State private var selectedFlick: Video?
    @State private var showingUpload = false
    @State private var showingEditor = false
    @State private var isLoading = true
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                // Header Stats
                flicksStatsHeader
                
                // Create New Flick Button
                createFlickButton
                
                // Flicks Grid
                if isLoading {
                    ProgressView("Loading Flicks...")
                        .padding(40)
                } else if flicks.isEmpty {
                    emptyStateView
                } else {
                    flicksGridSection
                }
                
                // Performance Tips
                performanceTipsSection
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        .navigationTitle("Flicks")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showingUpload) {
            FlickUploadSheet { flick in
                flicks.insert(flick, at: 0)
            }
        }
        .sheet(item: $selectedFlick) { flick in
            FlickEditorSheet(flick: flick)
        }
        .onAppear {
            loadFlicks()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("RefreshCreatorStudio"))) { _ in
            loadFlicks()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("RefreshFlicksFeed"))) { _ in
            loadFlicks()
        }
    }
    
    private var flickLikeRate: String {
        let views = flicks.reduce(0) { $0 + $1.viewCount }
        let likes = flicks.reduce(0) { $0 + $1.likeCount }
        guard views > 0 else { return "—" }
        return String(format: "%.0f%%", Double(likes) / Double(views) * 100)
    }

    // MARK: - Stats Header
    
    private var flicksStatsHeader: some View {
        HStack(spacing: 12) {
            FlicksStatsCard(title: "Total Flicks", value: "\(flicks.count)", icon: "rectangle.portrait.fill", color: AppTheme.Colors.primary)
            FlicksStatsCard(title: "Total Views", value: formatNumber(flicks.reduce(0) { $0 + $1.viewCount }), icon: "eye.fill", color: .blue)
            FlicksStatsCard(title: "Like rate", value: flickLikeRate, icon: "chart.line.uptrend.xyaxis", color: .green)
        }
    }
    
    // MARK: - Create Button
    
    private var createFlickButton: some View {
        Button(action: { showingUpload = true }) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 24))
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Create New Flick")
                        .font(.system(size: 18, weight: .bold))
                    Text("Record or upload a short video")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(20)
            .background(
                AppTheme.Colors.primary,
                in: RoundedRectangle(cornerRadius: 16)
            )
        }
    }
    
    // MARK: - Flicks Grid
    
    private var flicksGridSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your Flicks")
                .font(.system(size: 20, weight: .semibold))
            
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                ForEach(flicks) { flick in
                    FlickGridCard(flick: flick) {
                        selectedFlick = flick
                    }
                }
            }
        }
    }
    
    // MARK: - Empty State
    
    private var emptyStateView: some View {
        VStack(spacing: 20) {
            Image(systemName: "rectangle.portrait.slash")
                .font(.system(size: 60))
                .foregroundColor(AppTheme.Colors.textSecondary)
            
            Text("No Flicks Yet")
                .font(.system(size: 22, weight: .bold))
            
            Text("Create your first short-form video to get started!")
                .font(.system(size: 14))
                .foregroundColor(AppTheme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            
            Button(action: { showingUpload = true }) {
                Text("Create Flick")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 14)
                    .background(
                        AppTheme.Colors.primary,
                        in: RoundedRectangle(cornerRadius: 25)
                    )
            }
        }
        .padding(40)
    }
    
    // MARK: - Performance Tips
    
    private var performanceTipsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(.yellow)
                Text("Flicks Performance Tips")
                    .font(.system(size: 20, weight: .semibold))
            }
            
            VStack(spacing: 12) {
                FlicksTipRow(icon: "clock", title: "Keep it under 60 seconds", subtitle: "Short Flicks are easier to finish")
                FlicksTipRow(icon: "text.bubble", title: "Add captions", subtitle: "Captions help people watching without sound")
                FlicksTipRow(icon: "music.note", title: "Use music you have rights to", subtitle: "Cleared audio keeps the Flick up")
                FlicksTipRow(icon: "hand.thumbsup", title: "Engage in first 3 seconds", subtitle: "Hook viewers immediately")
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
    
    // MARK: - Helper Functions
    
    private func loadFlicks() {
        Task {
            await MainActor.run {
                isLoading = true
            }

            guard let creatorId = AuthenticationManager.shared.currentUser?.id else {
                await MainActor.run {
                    flicks = []
                    isLoading = false
                }
                return
            }

            let creatorVideos = await videoService.fetchVideosByCreator(creatorId: creatorId, limit: 100)
            let shortFormVideos = creatorVideos.filter { video in
                let isShortDuration = video.duration > 0 && video.duration <= 60
                let hasFlickTag = video.tags.contains { $0.lowercased() == "flick" || $0.lowercased() == "shorts" }
                let portraitCategory = video.category == .shorts
                return isShortDuration || hasFlickTag || portraitCategory
            }

            let sortedFlicks = shortFormVideos.sorted { lhs, rhs in
                lhs.createdAt > rhs.createdAt
            }

            await MainActor.run {
                flicks = sortedFlicks
                isLoading = false
            }
        }
    }
    
    private func formatNumber(_ number: Int) -> String {
        if number >= 1_000_000 {
            return String(format: "%.1fM", Double(number) / 1_000_000)
        } else if number >= 1_000 {
            return String(format: "%.1fK", Double(number) / 1_000)
        } else {
            return "\(number)"
        }
    }
}

// MARK: - Stats Card

struct FlicksStatsCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            }
            
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(AppTheme.Colors.textPrimary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Flick Grid Card

struct FlickGridCard: View {
    let flick: Video
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                // Thumbnail
                if let url = URL(string: flick.thumbnailURL) {
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Color(.systemGray5)
                    }
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.systemGray5))
                        .frame(height: 240)
                }
                
                // Stats Overlay
                VStack(alignment: .leading, spacing: 6) {
                    Text(flick.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .foregroundColor(AppTheme.Colors.textPrimary)
                    
                    HStack(spacing: 8) {
                        Label("\(formatNumber(flick.viewCount))", systemImage: "eye")
                        Label("\(formatNumber(flick.likeCount))", systemImage: "hand.thumbsup")
                    }
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(.systemGray4), lineWidth: 0.5)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
    
    private func formatNumber(_ number: Int) -> String {
        if number >= 1_000_000 {
            return String(format: "%.1fM", Double(number) / 1_000_000)
        } else if number >= 1_000 {
            return String(format: "%.1fK", Double(number) / 1_000)
        } else {
            return "\(number)"
        }
    }
}

// MARK: - Flicks Tip Row

struct FlicksTipRow: View {
    let icon: String
    let title: String
    let subtitle: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(AppTheme.Colors.primary)
                .frame(width: 36, height: 36)
                .background(AppTheme.Colors.primary.opacity(0.15), in: Circle())
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            }
            
            Spacer()
        }
        .padding(10)
        .background(Color(.systemGray6).opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Flick Upload Sheet

struct FlickUploadSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onFlickCreated: (Video) -> Void
    
    @State private var showingPicker = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                
                VStack(spacing: 16) {
                    Image(systemName: "rectangle.portrait.and.arrow.forward")
                        .font(.system(size: 60))
                        .foregroundColor(AppTheme.Colors.primary)
                    
                    Text("Create a Flick")
                        .font(.system(size: 24, weight: .bold))
                    
                    Text("Record or upload a video up to 60 seconds")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                
                VStack(spacing: 12) {
                    Button(action: { showingPicker = true }) {
                        HStack {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 20))
                            Text("Record Flick")
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                        }
                        .foregroundColor(.white)
                        .padding(18)
                        .background(
                            AppTheme.Colors.primary,
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                    }
                    
                    Button(action: { showingPicker = true }) {
                        HStack {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 20))
                            Text("Upload from Library")
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                        }
                        .foregroundColor(.primary)
                        .padding(18)
                        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(.horizontal, 32)
                
                Spacer()
            }
            .navigationTitle("New Flick")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .fullScreenCover(isPresented: $showingPicker) {
                UploadView()
            }
        }
    }
}

// MARK: - Flick Editor Sheet

struct FlickEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let flick: Video
    
    @State private var title: String
    @State private var description: String
    
    init(flick: Video) {
        self.flick = flick
        _title = State(initialValue: flick.title)
        _description = State(initialValue: flick.description)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Flick Details") {
                    TextField("Title", text: $title)
                    TextField("Description", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                }
                
                Section("Performance") {
                    HStack {
                        Text("Views")
                        Spacer()
                        Text("\(flick.viewCount.formatted())")
                            .fontWeight(.semibold)
                    }
                    
                    HStack {
                        Text("Likes")
                        Spacer()
                        Text("\(flick.likeCount.formatted())")
                            .fontWeight(.semibold)
                    }
                    
                    HStack {
                        Text("Comments")
                        Spacer()
                        Text("\(flick.commentCount.formatted())")
                            .fontWeight(.semibold)
                    }
                }
                
                Section {
                    Button("Save Changes") {
                        Task {
                            try? await VideoFirestoreService.shared.updateVideoMetadata(
                                videoId: flick.id,
                                title: title,
                                description: description
                            )
                            await MainActor.run { dismiss() }
                        }
                    }
                    .disabled(title.isEmpty)

                    Button("Delete Flick", role: .destructive) {
                        Task {
                            try? await VideoFirestoreService.shared.deleteVideo(videoId: flick.id)
                            await MainActor.run { dismiss() }
                        }
                    }
                }
            }
            .navigationTitle("Edit Flick")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}


