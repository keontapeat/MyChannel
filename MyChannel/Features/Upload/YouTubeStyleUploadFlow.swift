//
//  YouTubeStyleUploadFlow.swift
//  MyChannel
//
//  Created by Keonta on 11/15/25.
//

import SwiftUI
import PhotosUI
import AVFoundation
import AVKit
import Photos
import UniformTypeIdentifiers

// 🎬 YouTube-Professional Upload Flow
// Billion-dollar UI design with enterprise backend
struct YouTubeStyleUploadFlow: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @StateObject private var uploadManager = VideoUploadManager()
    @State private var currentStep: UploadStep = .contentSelection
    @State private var selectedVideo: PhotosPickerItem?
    @State private var videoURL: URL?
    @State private var videoThumbnail: UIImage?
    @State private var videoDuration: TimeInterval = 0
    @State private var videoFileSize: Int64 = 0
    @State private var isProcessingVideo = false
    @State private var showingCamera = false
    @State private var showingPhotoPicker = false
    
    // Video details
    @State private var videoTitle = ""
    @State private var videoDescription = ""
    // 🔥 YOUTUBE PARITY: Default to Public so uploads appear on the home feed immediately.
    @State private var selectedVisibility: VideoVisibility = .publicVideo
    @State private var selectedVideoCategory: VideoCategory = .entertainment
    @State private var videoTags: [String] = []
    @State private var newTag = ""
    @State private var thumbnailTime: Double = 0
    @State private var customThumbnail: UIImage?
    @State private var selectedThumbnailIndex = 0
    @State private var generatedThumbnails: [UIImage] = []
    @State private var customThumbnailItem: PhotosPickerItem?
    @State private var showingCustomThumbnailPicker = false
    @State private var showingPreviewPlayer = false
    @State private var selectionError: String?
    
    // A/B thumbnail test
    @State private var isABTestingEnabled = false
    @State private var videoThumbnailB: UIImage?
    @State private var selectedThumbnailIndexB: Int?
    
    // Photos library recent videos
    @State private var recentVideos: [RecentVideo] = []
    @State private var isLoadingVideos = true
    
    // Creation mode (bottom tab bar on contentSelection)
    @State private var selectedCreateMode: CreateContentMode = .video
    @State private var showLiveSetup = false
    @State private var showPostComposer = false
    @State private var showLeaveDraftPrompt = false
    @State private var showRestoreDraftPrompt = false
    @State private var pendingDraft: UploadDraft?
    @State private var activeDraft: UploadDraft?
    @State private var isSavingDraft = false
    @State private var creatorPlaylists: [Playlist] = []
    @State private var liveProcessingStatus = "uploaded"
    @State private var showCaptionLangDialog = false
    @State private var showDubLangDialog = false
    @State private var selectedAttachmentLang = "en"
    @State private var showCaptionImporter = false
    @State private var showDubImporter = false
    private let attachmentLanguages = ["en", "es", "fr", "de", "pt", "hi", "ja", "zh", "ar", "ru"]
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Professional Header
                professionalHeader
                
                // Progress Indicator
                progressIndicator
                
                // Content based on current step
                Group {
                    switch currentStep {
                    case .contentSelection:
                        contentSelectionView
                    case .videoPreview:
                        videoPreviewView
                    case .videoDetails:
                        videoDetailsView
                    case .thumbnailSelection:
                        thumbnailSelectionView
                    case .publishing:
                        publishingView
                    case .completed:
                        completedView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if currentStep == .contentSelection {
                    createModeBar
                        .background(Color(.systemBackground))
                } else {
                    bottomActionBar
                        .background(Color(.systemBackground))
                }
            }
            .background(Color(.systemBackground))
            .navigationBarHidden(true)
            .toolbar(.hidden, for: .navigationBar)
        }
        .photosPicker(
            isPresented: $showingPhotoPicker,
            selection: $selectedVideo,
            matching: .videos
        )
        .photosPicker(
            isPresented: $showingCustomThumbnailPicker,
            selection: $customThumbnailItem,
            matching: .images
        )
        .sheet(isPresented: $showingPreviewPlayer) {
            if let videoURL {
                UploadPreviewPlayer(url: videoURL)
            }
        }
        .alert("Can't use this video", isPresented: Binding(
            get: { selectionError != nil },
            set: { if !$0 { selectionError = nil } }
        )) {
            Button("OK", role: .cancel) { selectionError = nil }
        } message: {
            Text(selectionError ?? "")
        }
        .confirmationDialog("Save this upload as a draft?", isPresented: $showLeaveDraftPrompt, titleVisibility: .visible) {
            Button("Save draft") {
                Task { await saveDraftAndDismiss() }
            }
            Button("Discard", role: .destructive) {
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("You can come back to this video, title, and publishing settings.")
        }
        .alert("Continue your draft?", isPresented: $showRestoreDraftPrompt) {
            Button("Restore") {
                Task { await restorePendingDraft() }
            }
            Button("Start fresh", role: .cancel) {}
        } message: {
            Text(pendingDraft?.title.isEmpty == false ? pendingDraft?.title ?? "" : "A saved upload is still on this device.")
        }
        .task {
            applyStudioDefaults()
            await loadCreatorPlaylists()
            guard videoURL == nil,
                  let draft = UploadDraftStorage.shared.latest(),
                  FileManager.default.fileExists(atPath: draft.localVideoPath) else { return }
            pendingDraft = draft
            showRestoreDraftPrompt = true
        }
        .interactiveDismissDisabled(videoURL != nil && currentStep != .completed)
        .confirmationDialog("Select caption language", isPresented: $showCaptionLangDialog, titleVisibility: .visible) {
            ForEach(attachmentLanguages, id: \.self) { lang in
                Button(lang.uppercased()) {
                    selectedAttachmentLang = lang
                    showCaptionImporter = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Select dub language", isPresented: $showDubLangDialog, titleVisibility: .visible) {
            ForEach(attachmentLanguages, id: \.self) { lang in
                Button(lang.uppercased()) {
                    selectedAttachmentLang = lang
                    showDubImporter = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $showCaptionImporter, allowedContentTypes: [UTType(filenameExtension: "vtt") ?? .plainText]) { result in
            if case .success(let url) = result {
                uploadManager.addCaption(url: url, lang: selectedAttachmentLang)
                HapticManager.shared.notification(type: .success)
            }
        }
        .fileImporter(isPresented: $showDubImporter, allowedContentTypes: [UTType(filenameExtension: "m4a") ?? .audio]) { result in
            if case .success(let url) = result {
                uploadManager.addDub(url: url, lang: selectedAttachmentLang)
                HapticManager.shared.notification(type: .success)
            }
        }
        .sheet(isPresented: $showingCamera) {
            CameraRecorderView { url in
                videoURL = url
                processSelectedVideo()
            }
        }
        .fullScreenCover(isPresented: $showLiveSetup) {
            GoLiveSetupView(onClose: { showLiveSetup = false }, onStart: { _ in
                showLiveSetup = false
            })
        }
        .fullScreenCover(isPresented: $showPostComposer) {
            NavigationStack {
                CreateCommunityPostView(creator: appState.currentUser ?? User.defaultUser)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close") { showPostComposer = false }
                        }
                    }
            }
        }
        .onChange(of: selectedVideo) { _ in
            if selectedVideo != nil {
                loadSelectedVideo()
            }
        }
        .onChange(of: customThumbnailItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        videoThumbnail = image
                        customThumbnail = image
                        selectedThumbnailIndex = -1
                        HapticManager.shared.notification(type: .success)
                    }
                }
            }
        }
    }
    
    // MARK: - Professional Header
    
    private var professionalHeader: some View {
        HStack(spacing: 12) {
            Button(action: handleBackAction) {
                Image(systemName: currentStep == .contentSelection ? "xmark" : "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color(.systemGray6))
                    .clipShape(Circle())
            }
            
            Text(currentStep.title)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity)
            
            if currentStep.canSkip {
                Button("Skip") {
                    nextStep()
                }
                .disabled(!canProceed)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(canProceed ? AppTheme.Colors.primary : AppTheme.Colors.textTertiary)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background((canProceed ? AppTheme.Colors.primary : AppTheme.Colors.textTertiary).opacity(0.08))
                .clipShape(Capsule())
            } else {
                Color.clear.frame(width: 56, height: 36)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color(.systemBackground))
    }
    
    // MARK: - Progress Indicator
    
    @ViewBuilder
    private var progressIndicator: some View {
        if currentStep != .contentSelection {
            HStack(spacing: 8) {
                ForEach(Array(UploadStep.allCases.enumerated()), id: \.offset) { index, _ in
                    Capsule()
                        .fill(index <= currentStep.rawValue ? Color.red : Color(.systemGray5))
                        .frame(maxWidth: .infinity)
                        .frame(height: 4)
                        .animation(.easeInOut(duration: 0.25), value: currentStep)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }
    
    // MARK: - Content Selection View
    
    private var contentSelectionView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Button(action: { showingPhotoPicker = true }) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Browse")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Color.red)
                        .clipShape(Capsule())
                    }
                    
                    Button(action: { showingCamera = true }) {
                        HStack(spacing: 6) {
                            Image(systemName: "video.badge.plus")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Record")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Color(.systemGray6))
                        .clipShape(Capsule())
                    }
                    
                    Spacer()
                    
                    if !recentVideos.isEmpty {
                        Text("\(recentVideos.count) videos")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent uploads")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("Pick a video from your library or record a new one.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    if !recentVideos.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Ready")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.red)
                            Text("Fast select")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
            
            if isLoadingVideos {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading videos...")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if recentVideos.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 40))
                        .foregroundColor(.gray.opacity(0.4))
                    
                    Text("No Videos Found")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Text("Tap Browse or Record to get started")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVGrid(columns: [
                        GridItem(.flexible(), spacing: 2),
                        GridItem(.flexible(), spacing: 2),
                        GridItem(.flexible(), spacing: 2)
                    ], spacing: 2) {
                        ForEach(recentVideos) { video in
                            RecentVideoCell(video: video)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectRecentVideo(video)
                                }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .onAppear { loadRecentVideos() }
    }
    
    // MARK: - Video Preview View
    
    private var videoPreviewView: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 16) {
                    Text("Preview")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    
                    ZStack {
                        Color.black
                        if let thumbnail = videoThumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                        }
                        Circle()
                            .fill(Color.black.opacity(0.58))
                            .frame(width: 64, height: 64)
                            .overlay(
                                Image(systemName: "play.fill")
                                    .font(.system(size: 24))
                                    .foregroundColor(.white)
                                    .offset(x: 2)
                            )
                    }
                    .aspectRatio(16/9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(alignment: .bottomTrailing) {
                        Text(formatDuration(videoDuration))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.7))
                            .clipShape(Capsule())
                            .padding(12)
                    }
                    .shadow(color: .black.opacity(0.12), radius: 18, x: 0, y: 10)
                }
                .padding(16)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 22))
                
                VStack(spacing: 12) {
                    HStack {
                        Text("Thumbnail Time")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                        Spacer()
                        Text(formatTime(thumbnailTime))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    
                    Slider(value: $thumbnailTime, in: 0...max(videoDuration, 0.1)) { editing in
                        if !editing {
                            generateThumbnailAtTime(thumbnailTime)
                        }
                    }
                    .accentColor(AppTheme.Colors.primary)
                    .disabled(videoDuration <= 0)
                }
                .padding(16)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                
                HStack(spacing: 12) {
                    if let thumbnail = videoThumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    
                    VStack(alignment: .leading, spacing: 5) {
                        Text(formatDuration(videoDuration))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                        Text(videoFileSize > 0 ? "\(formatFileSize(videoFileSize)) · ready to publish" : "Ready to edit and publish")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        if selectedCreateMode == .flicks && videoDuration > 60 {
                            Text("Flicks longer than 60 seconds publish the first minute, with audio.")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.Colors.textSecondary)
                        } else {
                            Text("We'll publish 360p, 720p, and 1080p after processing.")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Spacer()
                }
                .padding(16)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                
                HStack(spacing: 12) {
                    Button {
                        showingPreviewPlayer = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.circle")
                                .font(.system(size: 18))
                            Text("Preview")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(AppTheme.Colors.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(AppTheme.Colors.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 23))
                    }
                    .accessibilityLabel("Preview video")
                    .disabled(videoURL == nil)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
    
    // MARK: - Video Details View
    
    private var videoDetailsView: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let thumbnail = videoThumbnail {
                    HStack(spacing: 12) {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .aspectRatio(16/9, contentMode: .fill)
                            .frame(width: 112, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(videoTitle.isEmpty ? "Untitled video" : videoTitle)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.primary)
                                .lineLimit(2)
                            Text("\(formatDuration(videoDuration)) · \(selectedVideoCategory.displayName)")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                            Text(selectedVisibility.rawValue.capitalized)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                        }
                        
                        Spacer()
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Title")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)

                    TextField("Add a title that describes your video", text: $videoTitle)
                        .font(.system(size: 16))
                        .padding()
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onChange(of: videoTitle) { value in
                            if value.count > 100 {
                                videoTitle = String(value.prefix(100))
                            }
                        }

                    Text("\(videoTitle.count)/100")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Description")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    TextField("Tell viewers about your video", text: $videoDescription, axis: .vertical)
                        .font(.system(size: 16))
                        .lineLimit(4...8)
                        .padding()
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onChange(of: videoDescription) { value in
                            if value.count > 5000 {
                                videoDescription = String(value.prefix(5000))
                            }
                        }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("Visibility")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    VStack(spacing: 8) {
                        ForEach(VideoVisibility.allCases, id: \.self) { visibility in
                            VisibilityOptionCard(
                                visibility: visibility,
                                isSelected: selectedVisibility == visibility
                            ) {
                                selectedVisibility = visibility
                            }
                        }
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Category")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Menu {
                        ForEach(VideoCategory.allCases.sorted { $0.displayName < $1.displayName }, id: \.self) { category in
                            Button(category.displayName) {
                                selectedVideoCategory = category
                            }
                        }
                    } label: {
                        HStack {
                            Text(selectedVideoCategory.displayName)
                                .font(.system(size: 16))
                                .foregroundColor(.primary)
                            
                            Spacer()
                            
                            Image(systemName: "chevron.down")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                        .padding()
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tags")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    HStack {
                        TextField("Add tags", text: $newTag)
                            .font(.system(size: 16))
                            .onSubmit {
                                addTag()
                            }
                        
                        Button("Add") {
                            addTag()
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.red)
                        .disabled(newTag.isEmpty)
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    
                    if !videoTags.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(videoTags, id: \.self) { tag in
                                UploadFlowTagChip(tag: tag) {
                                    videoTags.removeAll { $0 == tag }
                                }
                            }
                        }
                    }
                }

                publishingOptions
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
    }
    
    // MARK: - Thumbnail Selection View
    
    private var thumbnailSelectionView: some View {
        VStack(spacing: 24) {
            Text("Choose Thumbnail")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // A/B Testing Toggle
            Toggle(isOn: $isABTestingEnabled.animation()) {
                VStack(alignment: .leading) {
                    Text("Test and Compare (A/B Test)")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Upload up to 3 thumbnails and we'll automatically select the winning one based on CTR.")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .tint(.purple)
            .padding(.bottom, 8)
            
            // Thumbnail A
            Text(isABTestingEnabled ? "Thumbnail A" : "Primary Thumbnail")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Generated Thumbnails
            if !generatedThumbnails.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(Array(generatedThumbnails.enumerated()), id: \.offset) { index, thumbnail in
                        Button(action: {
                            selectedThumbnailIndex = index
                            videoThumbnail = thumbnail
                        }) {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .aspectRatio(16/9, contentMode: .fill)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(
                                            selectedThumbnailIndex == index ? Color.red : Color.clear,
                                            lineWidth: 3
                                        )
                                )
                        }
                    }
                }
            }
            
            if isABTestingEnabled {
                Text("Thumbnail B (Challenger)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
                
                if !generatedThumbnails.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(Array(generatedThumbnails.enumerated()), id: \.offset) { index, thumbnail in
                            Button(action: {
                                selectedThumbnailIndexB = index
                                videoThumbnailB = thumbnail
                            }) {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .aspectRatio(16/9, contentMode: .fill)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(
                                                selectedThumbnailIndexB == index ? Color.purple : Color.clear,
                                                lineWidth: 3
                                            )
                                    )
                                    .opacity(selectedThumbnailIndex == index ? 0.3 : 1.0)
                            }
                            .disabled(selectedThumbnailIndex == index)
                        }
                    }
                }
            }
            
            // Custom Thumbnail Upload
            Button {
                showingCustomThumbnailPicker = true
            } label: {
                VStack(spacing: 12) {
                    if let customThumbnail {
                        Image(uiImage: customThumbnail)
                            .resizable()
                            .aspectRatio(16/9, contentMode: .fill)
                            .frame(height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 32))
                            .foregroundColor(AppTheme.Colors.primary)
                    }

                    Text(customThumbnail == nil ? "Upload Custom Thumbnail" : "Custom thumbnail selected")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(AppTheme.Colors.primary)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 120)
                .background(AppTheme.Colors.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel("Upload custom thumbnail")
            
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .onAppear {
            generateThumbnails()
        }
    }
    
    // MARK: - Publishing View
    
    private var publishingView: some View {
        VStack(spacing: 32) {
            Spacer().frame(height: 60)
            
            // Upload Progress
            VStack(spacing: 24) {
                // Animated upload icon
                ZStack {
                    Circle()
                        .stroke(Color.red.opacity(0.2), lineWidth: 4)
                        .frame(width: 80, height: 80)
                    
                    Circle()
                        .trim(from: 0, to: uploadManager.uploadProgress)
                        .stroke(Color.red, lineWidth: 4)
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut, value: uploadManager.uploadProgress)
                    
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.red)
                }
                
                VStack(spacing: 8) {
                    Text("Publishing Your Video")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.primary)

                    Text(
                        uploadManager.uploadError != nil
                            ? "Failed"
                            : (uploadManager.isCompressing
                                ? "Preparing your Flick..."
                                : (uploadManager.isUploading ? "Uploading..." : "Finishing up..."))
                    )
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)

                    Text("\(Int(uploadManager.uploadProgress * 100))% complete")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.red)

                    if let error = uploadManager.uploadError {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                }
            }
            
            Spacer()
            
            if uploadManager.uploadError != nil, !uploadManager.isUploading {
                Button("Try Again") {
                    startUpload()
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppTheme.Colors.primary)
                .clipShape(RoundedRectangle(cornerRadius: 26))

                Button("Edit Details") {
                    currentStep = .videoDetails
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }

            Button("Cancel Upload") {
                uploadManager.cancelUpload()
                currentStep = .videoDetails
            }
            .font(.system(size: 16))
            .foregroundColor(.secondary)
            .disabled(uploadManager.didCancelUpload)
        }
        .padding(.horizontal, 20)
        .onAppear {
            startUpload()
        }
    }
    
    // MARK: - Completed View
    
    private var completedView: some View {
        VStack(spacing: 32) {
            Spacer()
            
            VStack(spacing: 24) {
                // Success animation
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.1))
                        .frame(width: 100, height: 100)
                    
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundColor(.green)
                }
                
                VStack(spacing: 12) {
                    Text(processingHeadline)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.primary)
                    
                    Text(processingDetail)
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                }
            }
            
            Spacer()
            
            VStack(spacing: 16) {
                Button("View Video") {
                    if let video = uploadManager.uploadedVideo {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("NavigateToVideo"),
                            object: video
                        )
                    }
                    dismiss()
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(processingFailed ? Color.red.opacity(0.35) : Color.red)
                .clipShape(RoundedRectangle(cornerRadius: 26))
                .disabled(processingFailed)
                
                Button("Done") {
                    dismiss()
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.red)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
        .padding(.horizontal, 20)
        .onAppear { beginWatchingProcessing() }
        .onDisappear { uploadManager.stopObservingProcessingStatus() }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: liveProcessingStatus)
    }
    
    // MARK: - Create Mode Bar (contentSelection bottom tab)
    
    private var createModeBar: some View {
        HStack(spacing: 0) {
            ForEach(CreateContentMode.allCases, id: \.self) { mode in
                Button {
                    HapticManager.shared.impact(style: .light)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selectedCreateMode = mode
                    }
                    switch mode {
                    case .video, .flicks:
                        break
                    case .live:
                        showLiveSetup = true
                    case .post:
                        showPostComposer = true
                    }
                } label: {
                    if selectedCreateMode == mode {
                        Text(mode.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.primary))
                    } else {
                        Text(mode.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.primary)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                    }
                }
                .buttonStyle(.plain)
                if mode != CreateContentMode.allCases.last {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
    
    // MARK: - Bottom Action Bar
    
    @ViewBuilder
    private var bottomActionBar: some View {
        if currentStep != .contentSelection && currentStep != .completed && currentStep != .publishing {
            VStack(spacing: 12) {
                if currentStep == .videoDetails {
                    HStack {
                        Text(videoTitle.isEmpty ? "Add a title to continue" : "Looks good — you can publish next")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
                
                Button(action: nextStep) {
                    HStack(spacing: 8) {
                        Text(currentStep.nextButtonTitle)
                            .font(.system(size: 16, weight: .semibold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 26)
                            .fill(canProceed ? Color.red : Color.gray.opacity(0.35))
                    )
                    .shadow(color: canProceed ? Color.red.opacity(0.18) : .clear, radius: 14, x: 0, y: 8)
                }
                .disabled(!canProceed)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .background(.thinMaterial)
        }
    }
    
    // MARK: - Helper Methods
    
    private var publishingOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Audience & publishing")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)

            Toggle("Made for kids", isOn: $uploadManager.madeForKids)
                .onChange(of: uploadManager.madeForKids) { isOn in
                    if isOn { uploadManager.ageRestricted = false }
                    HapticManager.shared.impact(style: .rigid)
                }
            Toggle("Age-restricted (18+)", isOn: $uploadManager.ageRestricted)
                .onChange(of: uploadManager.ageRestricted) { isOn in
                    if isOn { uploadManager.madeForKids = false }
                    HapticManager.shared.impact(style: .rigid)
                }
            Toggle("Allow comments", isOn: $uploadManager.allowComments)
            Toggle("Allow embedding", isOn: $uploadManager.allowEmbedding)
            Toggle("Notify subscribers", isOn: $uploadManager.notifySubscribers)
            Toggle("Monetization", isOn: $uploadManager.monetizationEnabled)
            Toggle("Schedule", isOn: $uploadManager.isScheduled)
            if uploadManager.isScheduled {
                DatePicker(
                    "Publish time",
                    selection: $uploadManager.scheduledDate,
                    in: Date()...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                Toggle("Premiere", isOn: $uploadManager.isPremiere)
            }

            Picker("License", selection: $uploadManager.license) {
                ForEach(VideoLicense.allCases, id: \.self) { license in
                    Text(license.displayName).tag(license)
                }
            }
            Picker("Language", selection: $uploadManager.language) {
                Text("English").tag("en")
                Text("Spanish").tag("es")
                Text("French").tag("fr")
                Text("German").tag("de")
                Text("Portuguese").tag("pt")
                Text("Hindi").tag("hi")
                Text("Japanese").tag("ja")
                Text("Chinese").tag("zh")
                Text("Arabic").tag("ar")
                Text("Russian").tag("ru")
                Text("Korean").tag("ko")
                Text("Italian").tag("it")
            }

            TextField("Blocked countries (US, GB)", text: $uploadManager.blockedRegionCodes)
                .textInputAutocapitalization(.characters)
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Blocked country codes")

            TextField("Where was this filmed?", text: $uploadManager.filmingLocation)
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            UploadPlaylistPicker(
                selected: $uploadManager.selectedPlaylists,
                playlists: creatorPlaylists
            )

            HStack(spacing: 12) {
                Button {
                    HapticManager.shared.impact(style: .light)
                    showCaptionLangDialog = true
                } label: {
                    attachmentButtonLabel(
                        title: uploadManager.pendingCaptions.isEmpty ? "Add captions" : "Captions (\(uploadManager.pendingCaptions.count))",
                        symbol: "captions.bubble"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add captions")

                Button {
                    HapticManager.shared.impact(style: .light)
                    showDubLangDialog = true
                } label: {
                    attachmentButtonLabel(
                        title: uploadManager.pendingDubs.isEmpty ? "Add dub" : "Dubs (\(uploadManager.pendingDubs.count))",
                        symbol: "waveform"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add audio dub")
            }

            Toggle("Auto-dub", isOn: $uploadManager.enableAutoDub)
            if uploadManager.enableAutoDub {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["es", "fr", "de", "pt", "hi", "ja", "zh", "ar", "ru", "ko"], id: \.self) { lang in
                            let selected = uploadManager.autoDubLanguages.contains(lang)
                            Button(lang.uppercased()) {
                                if selected {
                                    uploadManager.autoDubLanguages.removeAll { $0 == lang }
                                } else {
                                    uploadManager.autoDubLanguages.append(lang)
                                }
                                HapticManager.shared.impact(style: .light)
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selected ? AppTheme.Colors.primary : Color(.systemGray6))
                            .foregroundColor(selected ? .white : .primary)
                            .clipShape(Capsule())
                            .accessibilityLabel("Dub language \(lang)")
                        }
                    }
                }
            }
        }
        .tint(AppTheme.Colors.primary)
    }

    private var canProceed: Bool {
        switch currentStep {
        case .contentSelection:
            return videoURL != nil
        case .videoPreview:
            return true
        case .videoDetails:
            return !videoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .thumbnailSelection:
            if isABTestingEnabled {
                return videoThumbnail != nil && videoThumbnailB != nil
            }
            return videoThumbnail != nil
        case .publishing, .completed:
            return false
        }
    }
    
    private func attachmentButtonLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 0)
        }
        .foregroundColor(AppTheme.Colors.primary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.horizontal, 12)
        .background(AppTheme.Colors.primary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var processingFailed: Bool {
        liveProcessingStatus == "transcode_failed" || liveProcessingStatus == "failed"
    }

    private var processingHeadline: String {
        switch liveProcessingStatus {
        case "ready", "completed":
            return "Your video is ready"
        case "transcode_failed", "failed":
            return "Processing failed"
        default:
            return "Video uploaded"
        }
    }

    private var processingDetail: String {
        switch liveProcessingStatus {
        case "ready", "completed":
            return "It's published and ready to watch."
        case "transcode_failed", "failed":
            return "The file uploaded, but transcoding failed. Try again from Studio."
        default:
            return "Your video is processing. This screen updates when it's ready."
        }
    }

    private func beginWatchingProcessing() {
        guard let videoId = uploadManager.uploadedVideo?.id else { return }
        uploadManager.observeProcessingStatus(videoId: videoId) { status in
            liveProcessingStatus = status
        }
    }

    private func applyStudioDefaults() {
        let studio = SettingsService.shared.studioSettings
        switch studio.uploadDefaults.defaultVisibility {
        case .public:
            selectedVisibility = .publicVideo
        case .unlisted:
            selectedVisibility = .unlisted
        case .private:
            selectedVisibility = .privateVideo
        }
        uploadManager.madeForKids = studio.uploadDefaults.audienceMadeForKids
        uploadManager.allowComments = studio.privacy.allowComments
        uploadManager.allowEmbedding = studio.privacy.allowEmbedding
        uploadManager.notifySubscribers = studio.privacy.publishToSubscriptionsFeed
        uploadManager.monetizationEnabled = studio.monetization.adsEnabled
        uploadManager.isPublic = selectedVisibility == .publicVideo
        uploadManager.isUnlisted = selectedVisibility == .unlisted
    }

    private func captureFlowIntoManager() {
        uploadManager.videoURL = videoURL
        uploadManager.title = videoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        uploadManager.description = String(videoDescription.prefix(5000))
        uploadManager.selectedTags = Set(videoTags)
        uploadManager.isPublic = selectedVisibility == .publicVideo
        uploadManager.isUnlisted = selectedVisibility == .unlisted
        uploadManager.thumbnail = videoThumbnail
        uploadManager.alternateThumbnail = isABTestingEnabled ? videoThumbnailB : nil
        uploadManager.videoDuration = videoDuration
        uploadManager.selectedCategory = selectedVideoCategory
        uploadManager.isFlicksMode = selectedCreateMode == .flicks
        uploadManager.selectedThumbnailIndex = 0
    }

    private func loadCreatorPlaylists() async {
        guard let userId = AuthenticationManager.shared.currentUser?.id, !userId.isEmpty else { return }
        creatorPlaylists = (try? await PlaylistFirestoreService.shared.getPlaylists(for: userId)) ?? []
    }

    private func saveDraftAndDismiss() async {
        guard !isSavingDraft, videoURL != nil else { return }
        isSavingDraft = true
        defer { isSavingDraft = false }
        captureFlowIntoManager()
        do {
            let draft = try await UploadDraftStorage.shared.saveDraft(from: uploadManager)
            activeDraft = draft
            HapticManager.shared.notification(type: .success)
            dismiss()
        } catch {
            selectionError = "Couldn't save the draft. Your video is still here."
        }
    }

    private func restorePendingDraft() async {
        guard let draft = pendingDraft else { return }
        activeDraft = draft
        videoTitle = draft.title
        videoDescription = draft.description
        videoTags = draft.tags
        selectedVideoCategory = draft.category
        if draft.isUnlisted {
            selectedVisibility = .unlisted
        } else if draft.isPublic {
            selectedVisibility = .publicVideo
        } else {
            selectedVisibility = .privateVideo
        }
        selectedCreateMode = draft.isFlicksMode ? .flicks : .video
        isProcessingVideo = true
        await UploadDraftStorage.shared.hydrateManager(uploadManager, with: draft)
        videoURL = URL(fileURLWithPath: draft.localVideoPath)
        processSelectedVideo()
    }

    private func handleBackAction() {
        if currentStep == .contentSelection {
            if videoURL != nil {
                showLeaveDraftPrompt = true
            } else {
                dismiss()
            }
        } else {
            previousStep()
        }
    }
    
    private func nextStep() {
        guard canProceed else { return }
        
        // If we're moving from thumbnail selection to publishing, start the upload
        if currentStep == .thumbnailSelection {
            currentStep = .publishing
            // startUpload runs from publishingView.onAppear to avoid double-start
            return
        }
        
        withAnimation(.easeInOut(duration: 0.3)) {
            if let nextStep = UploadStep(rawValue: currentStep.rawValue + 1) {
                currentStep = nextStep
            }
        }
    }
    
    private func previousStep() {
        withAnimation(.easeInOut(duration: 0.3)) {
            if let previousStep = UploadStep(rawValue: currentStep.rawValue - 1) {
                currentStep = previousStep
            }
        }
    }
    
    private func loadSelectedVideo() {
        guard let selectedVideo else { return }
        
        isProcessingVideo = true
        
        Task {
            do {
                if let video = try await selectedVideo.loadTransferable(type: VideoTransferable.self) {
                    await MainActor.run {
                        self.videoURL = video.url
                        self.processSelectedVideo()
                    }
                } else {
                    await MainActor.run {
                        self.isProcessingVideo = false
                        self.selectionError = "Couldn't open that video. Try another one."
                    }
                }
            } catch {
                await MainActor.run {
                    self.isProcessingVideo = false
                    self.selectionError = "Couldn't open that video. Try another one."
                }
            }
        }
    }
    
    private func processSelectedVideo() {
        guard let videoURL = videoURL else { return }
        
        Task {
            do {
                let asset = AVAsset(url: videoURL)
                
                // Get duration
                let duration = try await asset.load(.duration)
                let durationSeconds = CMTimeGetSeconds(duration)
                guard durationSeconds.isFinite, durationSeconds > 0 else {
                    throw UploadError.noVideoTrack
                }
                if durationSeconds > 43200 {
                    throw UploadError.videoTooLong
                }

                let videoTracks = try await asset.loadTracks(withMediaType: .video)
                if videoTracks.isEmpty {
                    throw UploadError.noVideoTrack
                }
                
                // Get file size
                let fileSize = try FileManager.default.attributesOfItem(atPath: videoURL.path)[.size] as? Int64 ?? 0
                if fileSize <= 0 {
                    throw UploadError.emptyFile
                }
                if fileSize > 2_000_000_000 {
                    throw UploadError.fileTooLarge
                }
                
                // Generate initial thumbnail
                let imageGenerator = AVAssetImageGenerator(asset: asset)
                imageGenerator.appliesPreferredTrackTransform = true
                let time = CMTime(seconds: min(2.0, durationSeconds / 2), preferredTimescale: 600)
                let cgImage = try imageGenerator.copyCGImage(at: time, actualTime: nil)
                let thumbnail = UIImage(cgImage: cgImage)
                
                await MainActor.run {
                    self.videoDuration = durationSeconds
                    self.videoFileSize = fileSize
                    self.videoThumbnail = thumbnail
                    self.thumbnailTime = min(2.0, durationSeconds / 2)
                    self.isProcessingVideo = false
                    
                    // Auto-advance to next step
                    self.nextStep()
                }
                
            } catch {
                await MainActor.run {
                    self.isProcessingVideo = false
                    self.videoURL = nil
                    self.selectionError = (error as? LocalizedError)?.errorDescription ?? "This video couldn't be read. Try another one."
                }
            }
        }
    }
    
    private func generateThumbnailAtTime(_ time: TimeInterval) {
        guard let videoURL = videoURL else { return }
        
        Task {
            do {
                let asset = AVAsset(url: videoURL)
                let imageGenerator = AVAssetImageGenerator(asset: asset)
                imageGenerator.appliesPreferredTrackTransform = true
                
                let cmTime = CMTime(seconds: time, preferredTimescale: 600)
                let cgImage = try imageGenerator.copyCGImage(at: cmTime, actualTime: nil)
                let thumbnail = UIImage(cgImage: cgImage)
                
                await MainActor.run {
                    self.videoThumbnail = thumbnail
                }
            } catch {
                print("Failed to generate thumbnail: \(error)")
            }
        }
    }
    
    private func generateThumbnails() {
        guard let videoURL = videoURL else { return }
        
        Task {
            let asset = AVAsset(url: videoURL)
            let timeRatios = [0.1, 0.25, 0.4, 0.55, 0.7, 0.85]
            let capturedDuration = videoDuration
            
            // Generate all 6 thumbnails in parallel — each task uses its own generator instance
            let thumbnails: [UIImage] = await withTaskGroup(of: (Int, UIImage?).self) { group in
                for (i, ratio) in timeRatios.enumerated() {
                    group.addTask {
                        let gen = AVAssetImageGenerator(asset: asset)
                        gen.appliesPreferredTrackTransform = true
                        let t = CMTime(seconds: capturedDuration * ratio, preferredTimescale: 600)
                        let img = (try? gen.copyCGImage(at: t, actualTime: nil)).map(UIImage.init)
                        return (i, img)
                    }
                }
                var pairs: [(Int, UIImage?)] = []
                for await pair in group { pairs.append(pair) }
                return pairs.sorted { $0.0 < $1.0 }.compactMap { $0.1 }
            }
            
            await MainActor.run {
                self.generatedThumbnails = thumbnails
                if self.videoThumbnail == nil, let first = thumbnails.first {
                    self.videoThumbnail = first
                    self.selectedThumbnailIndex = 0
                }
            }
        }
    }
    
    private func addTag() {
        let trimmedTag = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTag.isEmpty && !videoTags.contains(trimmedTag) && videoTags.count < 10 {
            videoTags.append(trimmedTag)
            newTag = ""
        }
    }
    
    private func startUpload() {
        guard videoURL != nil else { return }
        // publishingView.onAppear + nextStep both call this — only start once.
        guard !uploadManager.isUploading else { return }

        captureFlowIntoManager()

        Task { @MainActor in
            print("🎬 Starting upload with VideoUploadManager")
            switch await uploadManager.uploadVideo() {
            case .success:
                print("✅ Upload completed and video posted successfully")
                if let activeDraft {
                    UploadDraftStorage.shared.delete(activeDraft)
                    self.activeDraft = nil
                }
                self.liveProcessingStatus = "uploaded"
                self.currentStep = .completed
            case .cancelled, .ignored:
                return
            case .failed(let error):
                print("🚨 Upload failed: \(error)")
            }
        }
    }
    
    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    // MARK: - Photos Library Integration
    
    private func loadRecentVideos() {
        isLoadingVideos = true
        
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else {
                await MainActor.run {
                    isLoadingVideos = false
                }
                return
            }
            
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fetchOptions.fetchLimit = 30
            fetchOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
            
            let assets = PHAsset.fetchAssets(with: fetchOptions)
            var videos: [RecentVideo] = []
            let imageManager = PHCachingImageManager()
            let thumbSize = CGSize(width: 300, height: 300)
            let thumbOptions = PHImageRequestOptions()
            thumbOptions.deliveryMode = .fastFormat
            thumbOptions.isSynchronous = false
            thumbOptions.resizeMode = .fast
            
            for i in 0..<assets.count {
                let asset = assets.object(at: i)
                let thumbnail: UIImage? = await withCheckedContinuation { continuation in
                    let gate = OnceResume()
                    imageManager.requestImage(
                        for: asset,
                        targetSize: thumbSize,
                        contentMode: .aspectFill,
                        options: thumbOptions
                    ) { image, info in
                        let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                        let failed = info?[PHImageErrorKey] != nil
                        gate.resume(continuation, with: (cancelled || failed) ? nil : image)
                    }
                }
                
                let video = RecentVideo(
                    id: asset.localIdentifier,
                    asset: asset,
                    thumbnail: thumbnail,
                    duration: asset.duration,
                    creationDate: asset.creationDate ?? Date()
                )
                videos.append(video)
            }
            
            await MainActor.run {
                self.recentVideos = videos
                self.isLoadingVideos = false
            }
        }
    }
    
    private func selectRecentVideo(_ video: RecentVideo) {
        isProcessingVideo = true
        
        Task {
            let options = PHVideoRequestOptions()
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            
            let imageManager = PHImageManager.default()
            
            let url: URL? = await withCheckedContinuation { continuation in
                imageManager.requestAVAsset(forVideo: video.asset, options: options) { avAsset, _, _ in
                    if let urlAsset = avAsset as? AVURLAsset {
                        // Copy to temp so it's accessible outside Photos sandbox
                        let tempURL = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString)
                            .appendingPathExtension("mp4")
                        do {
                            try FileManager.default.copyItem(at: urlAsset.url, to: tempURL)
                            continuation.resume(returning: tempURL)
                        } catch {
                            continuation.resume(returning: nil)
                        }
                    } else if let composition = avAsset as? AVComposition {
                        // Slo-mo or edited video — export it
                        let tempURL = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString)
                            .appendingPathExtension("mp4")
                        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
                            continuation.resume(returning: nil)
                            return
                        }
                        session.outputURL = tempURL
                        session.outputFileType = .mp4
                        session.exportAsynchronously {
                            if session.status == .completed {
                                continuation.resume(returning: tempURL)
                            } else {
                                continuation.resume(returning: nil)
                            }
                        }
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            }
            
            await MainActor.run {
                if let url = url {
                    self.videoURL = url
                    self.processSelectedVideo()
                } else {
                    self.isProcessingVideo = false
                    // Fallback to system picker
                    self.showingPhotoPicker = true
                }
            }
        }
    }
    
    private func formatFileSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}


// ⚡ Supporting types + components extracted to UploadFlowComponents.swift

private struct UploadPreviewPlayer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            player?.pause()
                            dismiss()
                        }
                    }
                }
                .onAppear {
                    let nextPlayer = AVPlayer(url: url)
                    player = nextPlayer
                    nextPlayer.play()
                }
                .onDisappear {
                    player?.pause()
                    player = nil
                }
        }
    }
}

/// Resumes a photo-library image request exactly once.
private final class OnceResume: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false

    func resume(_ continuation: CheckedContinuation<UIImage?, Never>, with image: UIImage?) {
        lock.lock()
        let shouldResume = !didResume
        didResume = true
        lock.unlock()
        if shouldResume {
            continuation.resume(returning: image)
        }
    }
}
