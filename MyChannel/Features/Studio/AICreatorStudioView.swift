//
//  AICreatorStudioView.swift
//  MyChannel
//
//  🤖 AI Creator Studio - Your AI-powered content assistant
//  Combines Viral Predictor, Creator Coach, and Analytics AI
//

import SwiftUI

struct AICreatorStudioView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var aiService = VertexAIAgentService.shared
    
    @State private var viralPrediction: VertexAIViralPrediction?
    @State private var creatorCoaching: CoachingResponse?
    @State private var analytics: VertexAICreatorAnalytics?
    @State private var audienceInsights: VertexAIAudienceInsights?
    
    @State private var isLoadingViral = false
    @State private var isLoadingCoach = false
    @State private var isLoadingAnalytics = false
    @State private var isLoadingAudience = false
    @State private var channelViews = 0
    @State private var channelLikes = 0
    @State private var channelComments = 0
    @State private var channelSubscribers = 0
    @State private var channelReady = false
    @State private var viralNote: String?
    
    @State private var videoTitle = ""
    @State private var videoCategory = "Entertainment"
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Header
                headerSection
                
                // Viral Predictor Section
                viralPredictorSection
                
                // Creator Coach Section
                creatorCoachSection
                
                // Analytics Insights Section
                analyticsSection
                
                // Audience Insights Section
                audienceInsightsSection

                toolsSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .navigationTitle("AI Creator Studio")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await loadInitialData()
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.primary)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI Creator Studio")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(AppTheme.Colors.textPrimary)
                    
                    Text("Your AI-powered content assistant")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                }
                
                Spacer()
            }
            
            Text("Get AI-powered insights to optimize your content, grow your audience, and increase engagement.")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(AppTheme.Colors.textSecondary)
                .lineLimit(3)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Viral Predictor Section
    
    private var viralPredictorSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.accent)
                
                Text("Viral Predictor")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                
                Spacer()
            }
            
            // Input section
            VStack(spacing: 12) {
                TextField("Video title", text: $videoTitle)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(.systemGray6))
                    )
                
                HStack(spacing: 12) {
                    Text("Category:")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                    
                    Picker("Category", selection: $videoCategory) {
                        Text("Entertainment").tag("Entertainment")
                        Text("Gaming").tag("Gaming")
                        Text("Music").tag("Music")
                        Text("Education").tag("Education")
                        Text("Tech").tag("Tech")
                    }
                    .pickerStyle(.menu)
                    
                    Spacer()
                }
                
                Button(action: predictViral) {
                    HStack(spacing: 8) {
                        if isLoadingViral {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "star.fill")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isLoadingViral ? "Predicting..." : "Predict Viral Score")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        Capsule()
                            .fill(AppTheme.Colors.primary)
                    )
                }
                .disabled(videoTitle.isEmpty || isLoadingViral)
            }
            
            // Viral Prediction Result (use ViralPredictorCard if available)
            if let viralNote {
                Text(viralNote)
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Creator Coach Section
    
    private var creatorCoachSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "person.badge.shield.checkmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.success)
                
                Text("Creator Coach")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                
                Spacer()
            }
            
            Text("Coaching tips show up when a model returns advice for one of your videos. Nothing is invented in the meantime.")
                .font(.system(size: 14))
                .foregroundColor(AppTheme.Colors.textSecondary)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Analytics Section
    
    private var analyticsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.accent)
                
                Text("Analytics Insights")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                
                Spacer()
                
                Button(action: loadAnalytics) {
                    HStack(spacing: 4) {
                        if isLoadingAnalytics {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                        Text(isLoadingAnalytics ? "Loading..." : "Refresh")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(AppTheme.Colors.primary)
                }
            }
            
            if channelReady {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                    AIStudioStatCard(
                        title: "Views",
                        value: formatNumber(channelViews),
                        icon: "eye",
                        color: .blue
                    )
                    AIStudioStatCard(
                        title: "Subscribers",
                        value: formatNumber(channelSubscribers),
                        icon: "person.2",
                        color: .purple
                    )
                    AIStudioStatCard(
                        title: "Likes",
                        value: formatNumber(channelLikes),
                        icon: "hand.thumbsup",
                        color: .green
                    )
                    AIStudioStatCard(
                        title: "Comments",
                        value: formatNumber(channelComments),
                        icon: "text.bubble",
                        color: AppTheme.Colors.primary
                    )
                }
                Text("Watch time and growth are not recorded yet.")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 40))
                        .foregroundColor(AppTheme.Colors.textSecondary.opacity(0.5))
                    
                    Text(isLoadingAnalytics ? "Loading your channel..." : "Sign in to see your channel numbers.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(AppTheme.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Audience Insights Section
    
    private var audienceInsightsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "person.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.accent)
                
                Text("Audience Insights")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                
                Spacer()
            }

            Text("Country, device, and peak-hour audience data are not recorded yet.")
                .font(.system(size: 14))
                .foregroundColor(AppTheme.Colors.textSecondary)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppTheme.Colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.Colors.divider.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Actions
    
    private func loadInitialData() async {
        await loadAnalytics()
    }

    private func predictViral() {
        guard !videoTitle.isEmpty else { return }
        isLoadingViral = true
        viralNote = nil
        Task {
            do {
                _ = try await aiService.predictViralScore(
                    videoTitle: videoTitle,
                    category: videoCategory
                )
                await MainActor.run {
                    viralNote = "A viral score isn't available for this title yet."
                    isLoadingViral = false
                }
            } catch {
                await MainActor.run {
                    viralNote = "A viral score isn't available for this title yet."
                    isLoadingViral = false
                }
            }
        }
    }

    private func loadAnalytics() {
        guard let userId = appState.currentUser?.id else {
            channelReady = false
            isLoadingAnalytics = false
            return
        }
        isLoadingAnalytics = true
        Task {
            let videos = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: userId, limit: 100)
            let subscribers = await MainActor.run { appState.currentUser?.subscriberCount ?? 0 }
            let views = videos.reduce(0) { $0 + $1.viewCount }
            let likes = videos.reduce(0) { $0 + $1.likeCount }
            let comments = videos.reduce(0) { $0 + $1.commentCount }
            await MainActor.run {
                channelViews = views
                channelLikes = likes
                channelComments = comments
                channelSubscribers = subscribers
                channelReady = true
                isLoadingAnalytics = false
            }
        }
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tools")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(AppTheme.Colors.textPrimary)

            toolLink("Thumbnails", "photo", ThumbnailCreatorView())
            toolLink("Repurpose to Flicks", "rectangle.portrait", VideoRepurposerView())
            toolLink("Competitors", "person.2", CompetitorAnalyzerView())
            toolLink("Voice dubbing", "waveform", VoiceCloneDubbingView())
        }
    }

    private func toolLink<Destination: View>(_ title: String, _ icon: String, _ destination: Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .frame(width: 28)
                    .foregroundColor(AppTheme.Colors.primary)
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(AppTheme.Colors.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.Colors.textSecondary)
            }
            .padding(16)
            .background(AppTheme.Colors.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel(title)
    }

    // MARK: - Helpers
    
    private func formatNumber(_ number: Int) -> String {
        if number >= 1_000_000 {
            return String(format: "%.1fM", Double(number) / 1_000_000)
        } else if number >= 1_000 {
            return String(format: "%.1fK", Double(number) / 1_000)
        } else {
            return "\(number)"
        }
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        if hours > 0 {
            return "\(hours)h"
        } else {
            let minutes = Int(seconds) / 60
            return "\(minutes)m"
        }
    }
}

// MARK: - Analytics Stat Card

struct AIStudioStatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(color)
                Spacer()
            }
            
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(AppTheme.Colors.textPrimary)
            
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.Colors.textSecondary)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.systemGray6))
        )
    }
}

#Preview {
    NavigationStack {
        AICreatorStudioView()
            .environmentObject(AppState.shared)
    }
}

