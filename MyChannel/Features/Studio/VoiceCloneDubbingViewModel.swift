//
//  VoiceCloneDubbingViewModel.swift
//  MyChannel
//
//  ViewModel for Voice Clone Dubbing
//

import Foundation

struct DubbedVideo: Identifiable, Codable {
    let id: String
    let videoId: String
    let title: String
    let thumbnailURL: String
    let languages: [String]
    let totalViews: Int
    let dubbedAt: Date
}

@MainActor
class VoiceCloneDubbingViewModel: ObservableObject {
    @Published var dubbedVideos: [DubbedVideo] = []
    @Published var availableLanguages: [String] = []
    @Published var totalDubbedVideos: Int = 0
    @Published var activeLanguages: Int = 0
    @Published var internationalViews: String = "0"
    @Published var voiceQuality: Int = 85
    
    func loadDubbingData() async {
        // Load all available languages
        availableLanguages = [
            "Spanish", "French", "German", "Italian", "Portuguese",
            "Russian", "Japanese", "Korean", "Chinese (Mandarin)", "Chinese (Cantonese)",
            "Arabic", "Hindi", "Bengali", "Turkish", "Vietnamese",
            "Polish", "Ukrainian", "Romanian", "Dutch", "Greek",
            "Czech", "Swedish", "Hungarian", "Thai", "Indonesian",
            "Hebrew", "Danish", "Finnish", "Norwegian", "Slovak",
            "Croatian", "Bulgarian", "Serbian", "Lithuanian", "Slovenian",
            "Latvian", "Estonian", "Icelandic", "Irish", "Welsh",
            "Swahili", "Zulu", "Afrikaans", "Hausa", "Yoruba",
            "Tagalog", "Malay", "Javanese", "Urdu", "Persian",
            "Pashto", "Kurdish", "Azerbaijani", "Uzbek", "Kazakh",
            "Tamil", "Telugu", "Kannada", "Malayalam", "Marathi",
            "Gujarati", "Punjabi", "Nepali", "Sinhala", "Burmese",
            "Khmer", "Lao", "Mongolian", "Georgian", "Armenian",
            "Amharic", "Somali", "Tigrinya", "Oromo", "Malagasy",
            "Kinyarwanda", "Kirundi", "Sesotho", "Setswana", "Xhosa",
            "Albanian", "Macedonian", "Bosnian", "Montenegrin", "Luxembourgish",
            "Maltese", "Basque", "Catalan", "Galician", "Occitan",
            "Corsican", "Sardinian", "Frisian", "Faroese", "Greenlandic",
            "Hawaiian", "Maori", "Samoan", "Tongan", "Fijian",
            "Tahitian", "Chamorro", "Palauan", "Marshallese", "Yapese"
        ].sorted()
        
        totalDubbedVideos = 0
        activeLanguages = 0
        internationalViews = "0"
        voiceQuality = 0
        dubbedVideos = []
    }
}

