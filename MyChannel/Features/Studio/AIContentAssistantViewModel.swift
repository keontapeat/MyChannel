//
//  AIContentAssistantViewModel.swift
//  MyChannel
//
//  ViewModel for AI Content Assistant
//

import Foundation
import SwiftUI

struct VideoContentAnalysis: Codable {
    let viralScore: Int
    let estimatedViews: String
    let engagementRate: Int
    let watchTime: String
    let shareRate: Int
    let suggestions: [String]
    let alternativeTitles: [String]
}

struct UploadTimeSlot: Codable {
    let day: String
    let time: String
    let engagementBoost: Int
}

@MainActor
class AIContentAssistantViewModel: ObservableObject {
    @Published var currentAnalysis: VideoContentAnalysis?
    @Published var trendingTopics: [String] = []
    @Published var bestUploadTimes: [UploadTimeSlot] = []
    
    func analyzeContent(title: String, description: String, thumbnail: UIImage?) async {
        // Use GPT-5 Turbo to analyze content
        let prompt = """
        Analyze this video content for viral potential:
        Title: \(title)
        Description: \(description)
        
        Provide:
        1. Viral score (0-100)
        2. Estimated view range
        3. Expected engagement rate
        4. Average watch time prediction
        5. Share rate prediction
        6. 5 specific improvement suggestions
        7. 3 alternative title options
        
        Return as JSON with keys: viralScore, estimatedViews, engagementRate, watchTime, shareRate, suggestions (array), alternativeTitles (array)
        """
        
        do {
            _ = try await OpenAIService.shared.generate(prompt, model: .gpt5Turbo)
            currentAnalysis = nil
        } catch {
            currentAnalysis = nil
            print("❌ Error analyzing content: \(error)")
        }
    }
    
    func loadTrendingTopics() async {
        trendingTopics = []
        bestUploadTimes = []
    }
}

