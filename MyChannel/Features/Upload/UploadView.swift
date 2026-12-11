//
//  UploadView.swift
//  MyChannel
//
//  Created by AI Assistant on 7/9/25.
//

import SwiftUI
import PhotosUI
import Photos
import AVFoundation
import AVKit
import UIKit
import UniformTypeIdentifiers

struct UploadView: View {
    @StateObject private var uploadManager = VideoUploadManager()
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var globalPlayer: GlobalVideoPlayerManager // 🔥 FIX: Access global player to hide mini player
    
    @State private var uploadStep: UploadStep = .selectMedia
    @State private var creationMode: CreationMode = .video
    @State private var showingCamera = false
    @State private var showLiveSetup = false
    @State private var showPostComposer = false
    
    @State private var showingSuccessAnimation = false
    @State private var isAnimating = false
    
    // Enhanced states
    @State private var showCancelConfirm = false
    @State private var showRestorePrompt = false
    @State private var restoreDraft: UploadDraft?
    @State private var isSavingDraft = false
    @State private var showAIActions = false
    @State private var creatorPlaylists: [Playlist] = []
    @State private var liveProcessingStatus = "uploaded"
    
    // New enhancement states
    @State private var showUploadTips = false
    @State private var selectedEditingTool: EditingTool?
    @State private var showPreview = false
    @State private var keyboardHeight: CGFloat = 0
    @State private var showQualitySettings = false
    @State private var uploadQuality: VideoQuality = .high
    // Captions/Dubs import UI state
    @State private var showCaptionLangDialog = false
    @State private var showDubLangDialog = false
    @State private var selectedLang: String = "en"
    @State private var showCaptionImporter = false
    @State private var showDubImporter = false
    private let supportedLangs = ["en","es","fr","de","pt","hi","ja","zh","ar","ru"]
    
    // Pro Editor
    @State private var showProEditor = false
    @State private var proEditorVideoURL: URL?
    @State private var showShareSheet = false

    // AI Title/Description optimizer
    @State private var isLoadingAISuggestions = false
    @State private var aiTitleSuggestion: String? = nil
    @State private var aiDescriptionSuggestion: String? = nil
    @State private var isGeneratingChapters = false
    
    enum UploadStep {
        case selectMedia
        case editVideo
        case addDetails
        case uploading
        case completed
    }
    
    // Clean, minimal background - no gradients
    private var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [
                AppTheme.Colors.background,
                AppTheme.Colors.background
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    enum CreationMode: String, CaseIterable, Identifiable {
        case video, flicks, live, post
        var id: String { rawValue }
        var title: String {
            switch self {
            case .video:  return "Video"
            case .flicks: return "Flicks"
            case .live:   return "Live"
            case .post:   return "Post"
            }
        }
        var icon: String {
            switch self {
            case .video:  return "video.fill"
            case .flicks: return "bolt.fill"
            case .live:   return "dot.radiowaves.left.and.right"
            case .post:   return "square.and.pencil"
            }
        }
    }
    
    enum EditingTool: String, CaseIterable, Identifiable {
        case trim, filters, music, text, effects, speed
        var id: String { rawValue }
        var title: String {
            switch self {
            case .trim: return "Trim & Cut"
            case .filters: return "Filters"
            case .music: return "Add Music"
            case .text: return "Text & Titles"
            case .effects: return "Effects"
            case .speed: return "Speed Control"
            }
        }
        var subtitle: String {
            switch self {
            case .trim: return "Perfect timing"
            case .filters: return "Visual effects"
            case .music: return "Perfect soundtrack"
            case .text: return "Engaging captions"
            case .effects: return "Special effects"
            case .speed: return "Slow/fast motion"
            }
        }
        var icon: String {
            switch self {
            case .trim: return "scissors"
            case .filters: return "camera.filters"
            case .music: return "music.note"
            case .text: return "text.bubble"
            case .effects: return "cpu"
            case .speed: return "speedometer"
            }
        }
        var color: Color {
            // ✅ YOUTUBE-STYLE: All neutral grays - no bright colors
            return AppTheme.Colors.textSecondary
        }
    }
    
    enum VideoQuality: String, CaseIterable, Identifiable {
        case low = "480p", medium = "720p", high = "1080p", ultra = "4K"
        var id: String { rawValue }
        var title: String { rawValue }
        var description: String {
            switch self {
            case .low: return "Faster upload, smaller file"
            case .medium: return "Good balance of quality and size"
            case .high: return "Great quality, recommended"
            case .ultra: return "Best quality, larger file"
            }
        }
    }
    
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    private var mainContent: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()
            
            content
                .frame(maxWidth: horizontalSizeClass == .regular ? 800 : .infinity, maxHeight: .infinity, alignment: .top)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle("Create")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar { uploadToolbar }
        .toolbarBackground(.hidden, for: .navigationBar)
    }
    
    @ViewBuilder
    private var cancelConfirmationButtons: some View {
        Button("Save Draft & Close") {
            Task {
                isSavingDraft = true
                do {
                    let draft = try await UploadDraftStorage.shared.saveDraft(from: uploadManager)
                    restoreDraft = draft
                    dismiss()
                } catch {
                    dismiss()
                }
                isSavingDraft = false
            }
        }
        Button("Discard Changes", role: .destructive) {
            dismiss()
        }
        Button("Cancel", role: .cancel) { }
    }
    
    var body: some View {
        NavigationStack {
            mainContent
        }
        .confirmationDialog("Leave creator?", isPresented: $showCancelConfirm, titleVisibility: .visible) {
            cancelConfirmationButtons
        } message: {
            Text("You can save your progress as a draft and continue later.")
        }
        .task {
            if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" {
                if let userId = AuthenticationManager.shared.currentUser?.id, !userId.isEmpty {
                    creatorPlaylists = (try? await PlaylistFirestoreService.shared.getPlaylists(for: userId)) ?? []
                }
                if let draft = UploadDraftStorage.shared.latest(),
                   uploadManager.videoURL == nil {
                    restoreDraft = draft
                    showRestorePrompt = true
                }
            }
        }
        .alert("Restore draft?", isPresented: $showRestorePrompt, presenting: restoreDraft) { draft in
            Button("Restore") {
                Task {
                    await UploadDraftStorage.shared.hydrateManager(uploadManager, with: draft)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .editVideo
                    }
                }
            }
            Button("Delete Draft", role: .destructive) {
                if let draft = restoreDraft {
                    UploadDraftStorage.shared.delete(draft)
                    restoreDraft = nil
                }
            }
            Button("Not Now", role: .cancel) { }
        } message: { draft in
            Text("Draft from \(draft.createdAt.formatted(date: .abbreviated, time: .shortened)).")
        }
        // Caption/Dub pickers
        .confirmationDialog("Select caption language", isPresented: $showCaptionLangDialog, titleVisibility: .visible) {
            ForEach(supportedLangs, id: \.self) { lang in
                Button(lang.uppercased()) {
                    selectedLang = lang
                    showCaptionImporter = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Select dub language", isPresented: $showDubLangDialog, titleVisibility: .visible) {
            ForEach(supportedLangs, id: \.self) { lang in
                Button(lang.uppercased()) {
                    selectedLang = lang
                    showDubImporter = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $showCaptionImporter, allowedContentTypes: [UTType(filenameExtension: "vtt") ?? .text]) { res in
            switch res {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                uploadManager.addCaption(url: url, lang: selectedLang)
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure:
                break
            }
        }
        .fileImporter(isPresented: $showDubImporter, allowedContentTypes: [UTType(filenameExtension: "m4a") ?? .audio]) { res in
            switch res {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                uploadManager.addDub(url: url, lang: selectedLang)
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure:
                break
            }
        }
        .safeAreaInset(edge: .bottom) {
            UploadCreationModeBar(
                selected: $creationMode,
                onTap: { mode in
                    HapticManager.shared.impact(style: .medium)
                    switch mode {
                    case .video:
                        uploadStep = .selectMedia
                    case .flicks:
                        showingCamera = true
                    case .live:
                        showLiveSetup = true
                    case .post:
                        showPostComposer = true
                    }
                }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .background(.clear)
        }
        .fullScreenCover(isPresented: $showingCamera) {
            ProfessionalCameraView { videoURL in
                Task {
                    await uploadManager.prepareVideo(from: videoURL)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .editVideo
                    }
                }
                HapticManager.shared.impact(style: .medium)
            }
        }
        .sheet(isPresented: $showPreview) {
            if let url = uploadManager.videoURL {
                RawPlayerLayerView(player: AVPlayer(url: url), videoGravity: .resizeAspect)
                    .ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let video = uploadManager.uploadedVideo {
                let shareURL = URL(string: "https://mychannel.app/video/\(video.id)") ?? URL(string: "https://mychannel.app")!
                NativeShareSheet(items: ["\(video.title) — Watch on MyChannel", shareURL])
            }
        }
        .sheet(isPresented: $showQualitySettings) {
            UploadQualitySettingsView(selected: $uploadQuality)
        }
        .fullScreenCover(isPresented: $showLiveSetup) {
            GoLiveSetupView {
                showLiveSetup = false
            } onStart: { _ in
                showLiveSetup = false
                HapticManager.shared.impact(style: .heavy)
            }
        }
        .fullScreenCover(isPresented: $showPostComposer) {
            NavigationStack {
                CreateCommunityPostView(
                    creator: appState.currentUser ?? User.defaultUser
                )
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Close") { showPostComposer = false }
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showProEditor) {
            if let videoURL = proEditorVideoURL {
                ProEditorView(videoURL: videoURL, existingVideo: nil)
            }
        }
        .onChange(of: uploadManager.selectedVideo) { newValue in
            if newValue != nil {
                Task {
                    await uploadManager.loadSelectedVideo()
                    if uploadManager.uploadError == nil {
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                            uploadStep = .addDetails
                        }
                    }
                }
            }
        }
        // Enter edit flow when launched from options sheet
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("StartUploadEditorWithExistingVideo"))) { note in
            if let v = note.object as? Video, let url = URL(string: v.videoURL) {
                Task {
                    await uploadManager.prepareVideo(from: url)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .editVideo
                    }
                }
            }
        }
        // Launch Pro Editor notification
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LaunchProEditor"))) { note in
            if let url = note.object as? URL {
                proEditorVideoURL = url
                showProEditor = true
            }
        }
        .onAppear {
            // Native PiP handles visibility automatically
            print("🎥 [UploadView] Upload page appeared")
        }
        .onDisappear {
            // Native PiP persists automatically
            print("🎥 [UploadView] Upload page disappeared")
        }
    }
    
    // MARK: - Toolbar
    @ToolbarContentBuilder
    private var uploadToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                HapticManager.shared.impact(style: .light)
                showCancelConfirm = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .medium))
                    Text("Cancel")
                        .font(.system(size: 16, weight: .medium))
                }
                .foregroundStyle(AppTheme.Colors.primary)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            navigationTrailingButton
        }
    }
    
    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            // Only show progress header on selectMedia and editVideo steps
            if uploadStep == .selectMedia || uploadStep == .editVideo {
                enhancedProgressHeader
            }
            
            ZStack {
                currentStepView
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: uploadStep)
        }
    }
    
    private var enhancedProgressHeader: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(0..<4) { index in
                    Capsule()
                        .fill(index <= stepIndex ? AppTheme.Colors.primary : AppTheme.Colors.surface)
                        .frame(maxWidth: .infinity)
                        .frame(height: 4)
                        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: stepIndex)
                }
            }
            .padding(.horizontal, 16)
            
            VStack(spacing: 2) {
                Text(stepTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                Text(stepDescription)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color(.systemBackground))
    }
    
    private var stepIndex: Int {
        switch uploadStep {
        case .selectMedia: return 0
        case .editVideo:   return 1
        case .addDetails:  return 2
        case .uploading, .completed: return 3
        }
    }
    
    private var stepTitle: String {
        switch uploadStep {
        case .selectMedia: return "Choose Your Content"
        case .editVideo:   return "Edit Your Video"
        case .addDetails:  return "Add Details"
        case .uploading:   return "Publishing"
        case .completed:   return "Success!"
        }
    }
    
    private var stepDescription: String {
        switch uploadStep {
        case .selectMedia: return "Select the perfect way to create your content"
        case .editVideo:   return "Professional editing tools to enhance your video"
        case .addDetails:  return "Help viewers discover your content"
        case .uploading:   return "Your video is being processed and uploaded"
        case .completed:   return "Your video is live and ready to watch"
        }
    }
    
    // MARK: - Type-erased current step (fixes type-checker blowup)
    private var currentStepView: AnyView {
        switch uploadStep {
        case .selectMedia:
            return AnyView(selectMediaView)
        case .editVideo:
            return AnyView(
                videoEditingView
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.98).combined(with: .opacity),
                        removal: .scale(scale: 0.98).combined(with: .opacity)
                    ))
            )
        case .addDetails:
            return AnyView(
                videoDetailsView
                    .transition(.asymmetric(
                        insertion: .scale.combined(with: .opacity),
                        removal: .scale.combined(with: .opacity)
                    ))
            )
        case .uploading:
            return AnyView(
                uploadingView
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            )
        case .completed:
            return AnyView(
                completedView
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.98, anchor: .center).combined(with: .opacity),
                        removal: .scale(scale: 0.98, anchor: .center).combined(with: .opacity)
                    ))
            )
        }
    }
    
    private var selectMediaView: some View {
        MediaGridPickerView(
            mode: creationMode == .flicks ? .flicks : .video,
            title: "Upload video",
            onClose: { dismiss() },
            onPick: { url in
                Task {
                    await uploadManager.prepareVideo(from: url)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .editVideo
                    }
                }
            }
        )
        .transition(.identity)
    }
    
    // MARK: - Edit View
    private var videoEditingView: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    Text("Preview")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.Colors.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    
                    ZStack {
                        if let thumbnail = uploadManager.thumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .aspectRatio(16/9, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                        } else {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(AppTheme.Colors.surface)
                                .aspectRatio(16/9, contentMode: .fit)
                                .overlay(
                                    VStack(spacing: 12) {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: AppTheme.Colors.primary))
                                            .scaleEffect(1.2)
                                        Text("Loading preview...")
                                            .font(.system(size: 14))
                                            .foregroundColor(AppTheme.Colors.textSecondary)
                                    }
                                )
                                .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
                        }
                    }
                    
                    if uploadManager.videoDuration > 0 {
                        VStack(spacing: 10) {
                            HStack {
                                Text("Thumbnail Time")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(AppTheme.Colors.textSecondary)
                                Spacer()
                                Text(formattedTime(uploadManager.thumbnailTime))
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.Colors.textTertiary)
                            }
                            
                            Slider(value: Binding(
                                get: { uploadManager.thumbnailTime },
                                set: { newValue in
                                    Task { await uploadManager.updateThumbnail(at: newValue) }
                                }
                            ), in: 0...(max(1, uploadManager.videoDuration - 0.1)), step: 0.1)
                            .tint(AppTheme.Colors.primary)
                        }
                    }
                }
                .padding(16)
                .background(AppTheme.Colors.surface)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(AppTheme.Colors.divider.opacity(0.25), lineWidth: 1)
                )
                .padding(.horizontal, 20)
                
                videoInfoSummary
                    .padding(.horizontal, 20)
                
                // Preview & Quality buttons are in the bottom action bar only
            }
            .padding(.bottom, 140)
        }
        .safeAreaInset(edge: .bottom) {
            editingActionBar
                .padding(.top, 12)
                .background(.thinMaterial)
        }
    }
    
    // MARK: - Extracted Button Views
    @ViewBuilder
    private var editingActionButtons: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                previewButton
                qualityButton
            }
            
            continueButton
            
            skipEditingButton
        }
    }

    private var editingActionBar: some View {
        VStack(spacing: 0) {
            editingActionButtons
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    Rectangle()
                        .fill(AppTheme.Colors.background.opacity(0.82))
                )
        )
    }
    
    private var previewButton: some View {
        Button {
            showPreview = true
            HapticManager.shared.impact(style: .light)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.circle")
                Text("Preview")
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(AppTheme.Colors.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.Colors.primary, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
    
    private var qualityButton: some View {
        Button {
            showQualitySettings = true
            HapticManager.shared.impact(style: .light)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "gear")
                Text(uploadQuality.title)
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(AppTheme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.Colors.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
    
    private var continueButton: some View {
        Button {
            HapticManager.shared.impact(style: .medium)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                uploadStep = .addDetails
            }
        } label: {
            continueButtonLabel
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isAnimating = true }
                .onEnded { _ in isAnimating = false }
        )
    }
    
    private var continueButtonLabel: some View {
        HStack(spacing: 12) {
            Text("Continue").font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
            Image(systemName: "arrow.right").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(AppTheme.Colors.primary)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: AppTheme.Colors.primary.opacity(0.3), radius: 12, x: 0, y: 4)
        .scaleEffect(isAnimating ? 0.98 : 1.0)
        .animation(.easeInOut(duration: 0.1), value: isAnimating)
    }
    
    private var skipEditingButton: some View {
        Button("Skip Editing") {
            HapticManager.shared.impact(style: .light)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                uploadStep = .addDetails
            }
        }
        .font(.system(size: 16))
        .foregroundColor(AppTheme.Colors.textSecondary)
    }
    
    // MARK: - Details View
    private var videoDetailsView: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Compact video thumbnail preview
                if let thumbnail = uploadManager.thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(16/9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.1), radius: 6, x: 0, y: 3)
                }
                
                detailCard(title: "Details") {
                    ChannelMentionTextField(
                        title: "Title",
                        text: $uploadManager.title,
                        placeholder: "Give your video a title",
                        icon: "text.cursor",
                        isRequired: true,
                        maxLength: 100
                    )

                    ProfessionalTextEditor(
                        title: "Description",
                        text: $uploadManager.description,
                        placeholder: "Describe your video",
                        icon: "text.bubble",
                        maxLength: 5000
                    )

                    // AI Title/Description & Chapters Optimizer
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                Task { await fetchAITitleSuggestions() }
                            } label: {
                                HStack(spacing: 6) {
                                    if isLoadingAISuggestions {
                                        ProgressView().scaleEffect(0.8).tint(.white)
                                    }
                                    Text(isLoadingAISuggestions ? "Optimizing..." : "AI Optimize Info")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(AppTheme.Colors.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .disabled(isLoadingAISuggestions || uploadManager.title.isEmpty)
                            .opacity((isLoadingAISuggestions || uploadManager.title.isEmpty) ? 0.5 : 1.0)
                            
                            Button {
                                Task { await generateSmartChapters() }
                            } label: {
                                HStack(spacing: 6) {
                                    if isGeneratingChapters {
                                        ProgressView().scaleEffect(0.8).tint(.white)
                                    } else {
                                        Image(systemName: "list.bullet.rectangle.portrait")
                                    }
                                    Text(isGeneratingChapters ? "Generating..." : "Smart Chapters")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(AppTheme.Colors.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .disabled(isGeneratingChapters || uploadManager.videoDuration == 0)
                            .opacity((isGeneratingChapters || uploadManager.videoDuration == 0) ? 0.5 : 1.0)
                        }

                        if let suggestion = aiTitleSuggestion {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Suggested Title:")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.secondary)
                                HStack {
                                    Text(suggestion)
                                        .font(.system(size: 14))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Button("Use") {
                                        uploadManager.title = suggestion
                                        aiTitleSuggestion = nil
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(AppTheme.Colors.primary)
                                }
                                .padding(10)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }

                        if let suggestion = aiDescriptionSuggestion {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Suggested Description:")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.secondary)
                                HStack(alignment: .top) {
                                    Text(suggestion)
                                        .font(.system(size: 13))
                                        .foregroundColor(.primary)
                                        .lineLimit(3)
                                    Spacer()
                                    Button("Use") {
                                        uploadManager.description = suggestion
                                        aiDescriptionSuggestion = nil
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(AppTheme.Colors.primary)
                                }
                                .padding(10)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                
                detailCard(title: "Category & Tags") {
                    ProfessionalPicker(
                        title: "Category",
                        selection: $uploadManager.selectedCategory,
                        icon: "folder",
                        options: VideoCategory.allCases
                    )
                    
                    ProfessionalTagInput(
                        title: "Tags",
                        selectedTags: $uploadManager.selectedTags,
                        icon: "tag"
                    )
                }
                
                detailCard(title: "Visibility & Audience") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Visibility")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AppTheme.Colors.textSecondary)

                        Picker(
                            "Visibility",
                            selection: Binding<String>(
                                get: {
                                    if uploadManager.isUnlisted { return "unlisted" }
                                    return uploadManager.isPublic ? "public" : "private"
                                },
                                set: { newValue in
                                    uploadManager.isPublic = newValue == "public"
                                    uploadManager.isUnlisted = newValue == "unlisted"
                                }
                            )
                        ) {
                            Text("Public").tag("public")
                            Text("Unlisted").tag("unlisted")
                            Text("Private").tag("private")
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    Toggle(isOn: $uploadManager.madeForKids) {
                        Text("Made for kids")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))
                    
                    Toggle(isOn: $uploadManager.ageRestricted) {
                        Text("Age-restricted (18+)")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))
                    
                    Toggle(isOn: $uploadManager.allowComments) {
                        Text("Allow comments")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))

                    Toggle(isOn: $uploadManager.allowEmbedding) {
                        Text("Allow embedding")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))

                    Toggle(isOn: $uploadManager.notifySubscribers) {
                        Text("Notify subscribers")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))

                    Toggle(isOn: $uploadManager.monetizationEnabled) {
                        Text("Monetization")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))

                    UploadPlaylistPicker(
                        selected: $uploadManager.selectedPlaylists,
                        playlists: creatorPlaylists
                    )

                    TextField("Blocked countries (US, GB)", text: $uploadManager.blockedRegionCodes)
                        .textInputAutocapitalization(.characters)
                        .font(.system(size: 15))
                        .accessibilityLabel("Blocked country codes")

                    Toggle(isOn: $uploadManager.isScheduled) {
                        Text("Schedule upload")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))

                    if uploadManager.isScheduled {
                        DatePicker(
                            "Publish time",
                            selection: $uploadManager.scheduledDate,
                            in: Date()...,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .datePickerStyle(.compact)

                        Toggle(isOn: $uploadManager.isPremiere) {
                            Text("Set as Premiere")
                                .font(.system(size: 15, weight: .medium))
                        }
                        .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))
                    }
                }
                
                detailCard(title: "License & Language") {
                    Picker("License", selection: $uploadManager.license) {
                        ForEach(VideoLicense.allCases, id: \.self) { lic in
                            Text(lic.displayName).tag(lic)
                        }
                    }
                    .pickerStyle(.menu)

                    Picker("Video language", selection: $uploadManager.language) {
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
                    .pickerStyle(.menu)
                }
                
                detailCard(title: "Captions & dubs") {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            HapticManager.shared.impact(style: .light)
                            showCaptionLangDialog = true
                        } label: {
                            Text(uploadManager.pendingCaptions.isEmpty ? "Add captions" : "Captions (\(uploadManager.pendingCaptions.count))")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(AppTheme.Colors.primary)
                        .accessibilityLabel("Add captions")

                        Button {
                            HapticManager.shared.impact(style: .light)
                            showDubLangDialog = true
                        } label: {
                            Text(uploadManager.pendingDubs.isEmpty ? "Add audio dub" : "Dubs (\(uploadManager.pendingDubs.count))")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(AppTheme.Colors.primary)
                        .accessibilityLabel("Add audio dub")
                    }
                }

                detailCard(title: "Auto-Dub & Localization") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Reach a global audience with AI-generated audio dubs.")
                            .font(.system(size: 14))
                            .foregroundColor(AppTheme.Colors.textSecondary)
                        
                        Toggle(isOn: $uploadManager.enableAutoDub) {
                            Text("Enable Auto-Dubbing")
                                .font(.system(size: 15, weight: .medium))
                        }
                        .toggleStyle(SwitchToggleStyle(tint: AppTheme.Colors.primary))
                        
                        if uploadManager.enableAutoDub {
                            Text("Select target languages:")
                                .font(.system(size: 14, weight: .medium))
                            
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(["es", "fr", "de", "hi", "pt", "ja", "zh", "ar", "ru", "ko"], id: \.self) { lang in
                                        Button(action: {
                                            if uploadManager.autoDubLanguages.contains(lang) {
                                                uploadManager.autoDubLanguages.removeAll { $0 == lang }
                                            } else {
                                                uploadManager.autoDubLanguages.append(lang)
                                            }
                                        }) {
                                            Text(lang.uppercased())
                                                .font(.caption)
                                                .fontWeight(.bold)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(uploadManager.autoDubLanguages.contains(lang) ? AppTheme.Colors.primary : AppTheme.Colors.surface)
                                                .foregroundColor(uploadManager.autoDubLanguages.contains(lang) ? .white : AppTheme.Colors.textPrimary)
                                                .cornerRadius(12)
                                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(uploadManager.autoDubLanguages.contains(lang) ? AppTheme.Colors.primary : AppTheme.Colors.divider, lineWidth: 1))
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                detailCard(title: "Location & Thumbnail") {
                    ProfessionalInputField(
                        title: "Location",
                        text: $uploadManager.filmingLocation,
                        placeholder: "Where was this filmed?",
                        icon: "location",
                        maxLength: 100
                    )
                    
                    ThumbnailSelectionView(
                        autoThumbnail: uploadManager.thumbnail,
                        customThumbnails: $uploadManager.customThumbnails,
                        selectedIndex: $uploadManager.selectedThumbnailIndex
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 180)
        }
        .safeAreaInset(edge: .bottom) {
            uploadActionBar
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .background(.thinMaterial)
        }
    }

    // MARK: - Missing Helpers

    private var videoInfoSummary: some View {
        HStack(spacing: 16) {
            if let thumbnail = uploadManager.thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(16/9, contentMode: .fill)
                    .frame(width: 80, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(AppTheme.Colors.surface)
                    .frame(width: 80, height: 48)
                    .overlay(Image(systemName: "play.rectangle").foregroundColor(AppTheme.Colors.textTertiary))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(uploadManager.videoDuration > 0 ? formattedTime(uploadManager.videoDuration) : "No video")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                Text(uploadManager.title.isEmpty ? "Ready to edit" : uploadManager.title)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                    .lineLimit(2)
                Text(uploadManager.fileSizeMB > 0 ? String(format: "%.1f MB · %@", uploadManager.fileSizeMB, creationMode == .flicks ? "Flicks" : "Standard upload") : (creationMode == .flicks ? "Flicks upload" : "Standard upload"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(AppTheme.Colors.textTertiary)
            }

            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(AppTheme.Colors.primary)
        }
        .padding(14)
        .background(AppTheme.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(AppTheme.Colors.divider.opacity(0.25), lineWidth: 1)
        )
    }

    private func minimalSecondaryButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(AppTheme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.Colors.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - AI Title/Description Optimization

    private func fetchAITitleSuggestions() async {
        isLoadingAISuggestions = true
        defer { isLoadingAISuggestions = false }

        let currentTitle = uploadManager.title
        let currentDesc = uploadManager.description
        let category = uploadManager.selectedCategory.rawValue

        struct TitleRequest: Encodable {
            let title: String
            let description: String
            let category: String
        }
        struct TitleResponse: Decodable {
            let optimized_title: String?
            let suggested_title: String?
        }
        struct DescRequest: Encodable {
            let title: String
            let category: String
        }
        struct DescResponse: Decodable {
            let description: String?
            let optimized_description: String?
        }

        async let titleResult: TitleResponse? = try? CloudRunAgentRouter.post(
            CloudRunService.titleOptimizer,
            path: "/predict",
            body: TitleRequest(title: currentTitle, description: currentDesc, category: category)
        )
        async let descResult: DescResponse? = try? CloudRunAgentRouter.post(
            CloudRunService.descriptionWriter,
            path: "/predict",
            body: DescRequest(title: currentTitle, category: category)
        )

        let (titleRes, descRes) = await (titleResult, descResult)

        if let t = titleRes?.optimized_title ?? titleRes?.suggested_title, !t.isEmpty {
            aiTitleSuggestion = t
            print("🤖 [TitleOptimizer] Suggestion: \(t)")
        }
        if let d = descRes?.description ?? descRes?.optimized_description, !d.isEmpty {
            aiDescriptionSuggestion = d
            print("🤖 [DescriptionWriter] Suggestion ready")
        }
    }
    
    private func generateSmartChapters() async {
        isGeneratingChapters = true
        defer { isGeneratingChapters = false }
        
        let title = uploadManager.title.isEmpty ? "My Video" : uploadManager.title
        let duration = uploadManager.videoDuration
        let formattedDur = formattedTime(duration)
        
        let prompt = """
        Generate YouTube-style smart chapters for a video titled '\(title)' with a total duration of \(formattedDur).
        Provide only the timestamps and chapter titles, starting with '0:00 Intro'.
        Format strictly as:
        0:00 Chapter Title
        1:30 Next Chapter
        ...
        Make them realistic for a video of this length.
        """
        
        do {
            let response = try await VertexAIService.shared.generateWithGemini(prompt)
            guard !Task.isCancelled else { return }
            
            // Append chapters to description
            let newChapters = "\n\nChapters:\n" + response.trimmingCharacters(in: .whitespacesAndNewlines)
            uploadManager.description += newChapters
            print("🤖 [SmartChapters] Chapters generated and appended to description.")
            HapticManager.shared.notification(type: .success)
        } catch {
            print("🚨 [SmartChapters] Error: \(error)")
        }
    }

    private func detailCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(AppTheme.Colors.textPrimary)

            content()
        }
        .padding(16)
        .background(AppTheme.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.Colors.divider.opacity(0.3), lineWidth: 1))
    }

    private var uploadActionBar: some View {
        VStack(spacing: 10) {
            HStack {
                Text(uploadManager.title.isEmpty ? "Add a title to enable upload" : "Your upload is ready to publish")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                Spacer()
            }

            if let error = uploadManager.uploadError {
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.Colors.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                HapticManager.shared.impact(style: .heavy)
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                    uploadStep = .uploading
                }
                uploadManager.isFlicksMode = (creationMode == .flicks)
                Task {
                    switch await uploadManager.uploadVideo() {
                    case .success:
                        withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) {
                            uploadStep = .completed
                        }
                    case .ignored:
                        break
                    case .cancelled, .failed:
                        withAnimation {
                            uploadStep = .addDetails
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                    Text("Upload")
                        .font(.system(size: 17, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(uploadManager.title.isEmpty ? AppTheme.Colors.textTertiary : AppTheme.Colors.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .disabled(uploadManager.title.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    Rectangle()
                        .fill(AppTheme.Colors.background.opacity(0.8))
                )
                .shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: -2)
        )
    }
    
    // MARK: - Uploading View
    private var uploadingView: some View {
        VStack(spacing: 32) {
            Spacer()
            
            VStack(spacing: 20) {
                ZStack {
                    // Background circle
                    Circle()
                        .stroke(Color(.systemGray6), lineWidth: 10)
                        .frame(width: 180, height: 180)
                    
                    // Gradient progress circle - Beautiful green!
                    Circle()
                        .trim(from: 0, to: uploadManager.uploadProgress)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.2, green: 0.9, blue: 0.6),  // Bright mint green
                                    Color(red: 0.1, green: 0.7, blue: 0.4)   // Rich emerald green
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .frame(width: 180, height: 180)
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.4), value: uploadManager.uploadProgress)
                    
                    VStack(spacing: 6) {
                        Text("\(Int(uploadManager.uploadProgress * 100))%")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundColor(AppTheme.Colors.textPrimary)
                        Text(uploadManager.isCompressing ? "Preparing Flick" : "Uploading")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(AppTheme.Colors.textSecondary)
                    }
                }
                
                VStack(spacing: 6) {
                    Text("Processing Your Video")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(AppTheme.Colors.textPrimary)
                    Text("Optimizing for best quality")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                }
            }
            
            VStack(spacing: 14) {
                uploadStageRow(title: "Analyzing video", isCompleted: uploadManager.uploadProgress > 0.2, isActive: uploadManager.uploadProgress <= 0.2)
                uploadStageRow(title: "Optimizing quality", isCompleted: uploadManager.uploadProgress > 0.5, isActive: uploadManager.uploadProgress > 0.2 && uploadManager.uploadProgress <= 0.5)
                uploadStageRow(title: "Generating thumbnail", isCompleted: uploadManager.uploadProgress > 0.8, isActive: uploadManager.uploadProgress > 0.5 && uploadManager.uploadProgress <= 0.8)
                uploadStageRow(title: "Publishing video", isCompleted: uploadManager.uploadProgress >= 1.0, isActive: uploadManager.uploadProgress > 0.8)
            }
            .padding(.horizontal, 32)
            
            // 🔥 NUCLEAR FIX #1: Cancel button
            if !uploadManager.isCancelling {
                Button(action: {
                    uploadManager.cancelUpload()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Cancel Upload")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(.red)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.red.opacity(0.1))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.red.opacity(0.3), lineWidth: 1)
                    )
                }
                .padding(.top, 20)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .red))
                        .scaleEffect(0.8)
                    Text("Cancelling...")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.red)
                }
                .padding(.top, 20)
            }
            
            if let error = uploadManager.uploadError {
                VStack(spacing: 16) {
                    Text("Upload Failed").font(.system(size: 20, weight: .semibold)).foregroundColor(.red)
                    Text(error)
                        .font(.system(size: 16))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    
                    Button("Try Again") {
                        HapticManager.shared.impact(style: .medium)
                        Task {
                            switch await uploadManager.uploadVideo() {
                            case .success:
                                withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) {
                                    uploadStep = .completed
                                }
                            case .ignored, .cancelled:
                                break
                            case .failed:
                                break
                            }
                        }
                    }
                    .buttonStyle(ProfessionalButtonStyle(style: .primary))
                }
                .padding(.horizontal, 20)
            }
            
            Spacer()
        }
    }
    
    // MARK: - Completed View
    private var completedView: some View {
        ZStack {
            // Gradient background
            LinearGradient(
                colors: [
                    Color(red: 0.95, green: 0.97, blue: 1.0),
                    Color(red: 0.98, green: 0.95, blue: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                Spacer()
                
                // Success Animation
                VStack(spacing: 28) {
                    ZStack {
                        // Outer pulse ring
                        Circle()
                            .fill(AppTheme.Colors.primary.opacity(0.1))
                            .frame(width: 160, height: 160)
                            .scaleEffect(showingSuccessAnimation ? 1.2 : 1.0)
                            .opacity(showingSuccessAnimation ? 0 : 1)
                        
                        // Middle ring
                        Circle()
                            .fill(AppTheme.Colors.primary.opacity(0.15))
                            .frame(width: 140, height: 140)
                        
                        // Inner circle with checkmark
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [AppTheme.Colors.primary, AppTheme.Colors.primary.opacity(0.8)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 110, height: 110)
                                .shadow(color: AppTheme.Colors.primary.opacity(0.4), radius: 20, x: 0, y: 10)
                            
                            Image(systemName: "checkmark")
                                .font(.system(size: 52, weight: .bold))
                                .foregroundColor(.white)
                                .scaleEffect(showingSuccessAnimation ? 1.0 : 0.5)
                        }
                    }
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: showingSuccessAnimation)
                    
                    VStack(spacing: 12) {
                        Text(studioProcessingHeadline)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(AppTheme.Colors.textPrimary)
                        
                        Text(studioProcessingDetail)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(AppTheme.Colors.textSecondary)
                            .multilineTextAlignment(.center)
                            .contentTransition(.opacity)
                    }
                }
                .padding(.bottom, 48)
                
                // Action buttons
                VStack(spacing: 14) {
                    if let uploadedVideo = uploadManager.uploadedVideo {
                        // Watch Video (Primary)
                        Button {
                            HapticManager.shared.impact(style: .medium)
                            NotificationCenter.default.post(
                                name: NSNotification.Name("NavigateToVideo"),
                                object: uploadedVideo
                            )
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 20, weight: .semibold))
                                Text("Watch Your Video")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(
                                LinearGradient(
                                    colors: [AppTheme.Colors.primary, AppTheme.Colors.primary.opacity(0.85)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .shadow(color: AppTheme.Colors.primary.opacity(0.35), radius: 15, x: 0, y: 8)
                        }
                        .buttonStyle(.plain)
                        .disabled(studioProcessingFailed)
                        .opacity(studioProcessingFailed ? 0.45 : 1)
                    }
                    
                    // Go to Profile
                    Button {
                        HapticManager.shared.impact(style: .light)
                        NotificationCenter.default.post(name: NSNotification.Name("SwitchToProfileTab"), object: nil)
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                            Text("Go to Your Channel")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundColor(AppTheme.Colors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(AppTheme.Colors.divider, lineWidth: 1.5)
                        )
                        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
                    }
                    .buttonStyle(.plain)
                    
                    // Create Another Video
                    Button {
                        HapticManager.shared.impact(style: .light)
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                            uploadStep = .selectMedia
                        }
                        uploadManager.resetForm()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 20, weight: .semibold))
                            Text("Create Another Video")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundColor(AppTheme.Colors.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(AppTheme.Colors.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    
                    // Share Video
                    Button {
                        HapticManager.shared.impact(style: .light)
                        showShareSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .medium))
                            Text("Share Video")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundColor(AppTheme.Colors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                
                Spacer()
                Spacer()
            }
        }
        .onAppear {
            guard let videoId = uploadManager.uploadedVideo?.id else { return }
            uploadManager.observeProcessingStatus(videoId: videoId) { status in
                liveProcessingStatus = status
            }
        }
        .onDisappear {
            uploadManager.stopObservingProcessingStatus()
        }
    }

    private var studioProcessingFailed: Bool {
        liveProcessingStatus == "transcode_failed" || liveProcessingStatus == "failed"
    }

    private var studioProcessingHeadline: String {
        switch liveProcessingStatus {
        case "ready", "completed":
            return "Your video is ready"
        case "transcode_failed", "failed":
            return "Processing failed"
        default:
            return "Video uploaded"
        }
    }

    private var studioProcessingDetail: String {
        switch liveProcessingStatus {
        case "ready", "completed":
            return "It's published and ready to watch."
        case "transcode_failed", "failed":
            return "The file uploaded, but transcoding failed. You can try the upload again."
        default:
            return "Your video is processing. This screen updates when it's ready."
        }
    }
    
    private func uploadStageRow(title: String, isCompleted: Bool, isActive: Bool) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isCompleted ? Color.green : (isActive ? AppTheme.Colors.primary : Color(.systemGray5)))
                    .frame(width: 24, height: 24)
                
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                } else if isActive {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.55)
                }
            }
            
            Text(title)
                .font(.system(size: 16, weight: isActive ? .semibold : .medium))
                .foregroundColor(
                    isCompleted ? Color.green : (isActive ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary)
                )
            
            Spacer()
        }
        .animation(.easeOut(duration: 0.25), value: isCompleted)
        .animation(.easeOut(duration: 0.25), value: isActive)
    }
    
    private var navigationTrailingButton: some View {
        Group {
            switch uploadStep {
            case .editVideo:
                Button("Skip") {
                    HapticManager.shared.impact(style: .light)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .addDetails
                    }
                }
                .foregroundColor(AppTheme.Colors.primary)
            case .addDetails:
                Button("Upload") {
                    HapticManager.shared.impact(style: .heavy)
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        uploadStep = .uploading
                    }
                    // 🔥 Set Flicks mode before upload
                    uploadManager.isFlicksMode = (creationMode == .flicks)
                    Task {
                        switch await uploadManager.uploadVideo() {
                        case .success:
                            withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) {
                                uploadStep = .completed
                            }
                        case .ignored:
                            break
                        case .cancelled, .failed:
                            withAnimation {
                                uploadStep = .addDetails
                            }
                        }
                    }
                }
                .foregroundColor(uploadManager.title.isEmpty ? AppTheme.Colors.textTertiary : AppTheme.Colors.primary)
                .disabled(uploadManager.title.isEmpty)
            default:
                EmptyView()
            }
        }
    }
    
    // MARK: - Helpers
    private var videoInfoColumns: [GridItem] {
        [
            GridItem(.adaptive(minimum: 120), spacing: 12)
        ]
    }
    
    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%d:%02d", m, sec)
    }
    
    private func formattedTime(_ seconds: TimeInterval) -> String {
        formattedDuration(seconds)
    }
    
    private func resolutionText(_ size: CGSize) -> String {
        guard size.width > 0 && size.height > 0 else { return "—" }
        return "\(Int(size.width))×\(Int(size.height))"
    }
    
    private func infoChip(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(AppTheme.Colors.surface.opacity(0.8))
                    .frame(width: 46, height: 46)
                    .overlay(
                        Circle()
                            .stroke(AppTheme.Colors.divider.opacity(0.3), lineWidth: 1)
                    )
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.primary)
            }
            
            VStack(spacing: 4) {
                Text(title.uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textSecondary)
                    .tracking(0.2)
                Text(value)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 140)
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.25), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
        )
    }
}


// 🔥 NUCLEAR CREATION MODE BAR

// 🔥 NUCLEAR MODE BUTTON





// YouTube-style professional tag input

// Clean tag chip - YouTube style

// FlowLayout is now in Core/Components/FlowLayout.swift (shared component)

// Old ProfessionalTagChip replaced by YouTubeStyleTagChip above




// ⚡ YouTube parity components extracted to UploadViewComponents.swift
