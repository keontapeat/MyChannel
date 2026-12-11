//
//  DownloadsSettingsSheet.swift
//  MyChannel
//
//  Download settings sheet extracted from DownloadsView (>900 LOC).
//

import SwiftUI

struct DownloadSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var offlineService = OfflineDownloadService.shared
    @State private var qualitySetting: QualitySetting = .alwaysAsk
    @State private var wifiOnly = true
    @State private var autoDelete = false
    @State private var smartDownloads = false
    @State private var storageLimit = 10.0

    enum QualitySetting: String, CaseIterable, Identifiable {
        case alwaysAsk = "Always ask"
        case standard = "Standard"
        case higher = "Higher"
        case best = "Best"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black
                    .ignoresSafeArea()

                Form {
                    Section {
                        Picker("Download quality", selection: $qualitySetting) {
                            ForEach(QualitySetting.allCases) { setting in
                                Text(setting.rawValue).tag(setting)
                            }
                        }
                    } header: {
                        Text("Quality")
                    } footer: {
                        Text("Always ask shows Standard, Higher, or Best each time you download. Best uses more storage.")
                    }

                    Section {
                        Toggle("Download over Wi-Fi only", isOn: $wifiOnly)
                        Toggle("Smart downloads", isOn: $smartDownloads)
                        Toggle("Remove watched videos", isOn: $autoDelete)
                    } header: {
                        Text("Downloads")
                    } footer: {
                        Text("Wi-Fi only avoids cellular data. Smart downloads automatically save recommended videos over Wi-Fi.")
                    }

                    Section {
                        DownloadStorageBreakdownView(
                            downloadsBytes: offlineService.usedStorage,
                            freeBytes: offlineService.deviceFreeStorage,
                            totalBytes: max(offlineService.deviceTotalStorage, 1)
                        )
                        .padding(.vertical, 8)

                        VStack(alignment: .leading, spacing: 12) {
                            Text("Available storage: \(Int(storageLimit)) GB")
                                .font(.system(size: 15))
                                .foregroundColor(.white)

                            Slider(value: $storageLimit, in: 1...50, step: 1)
                                .tint(.white)
                        }
                        .padding(.vertical, 8)

                        HStack {
                            Text("Used")
                                .foregroundColor(.white)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: offlineService.usedStorage, countStyle: .file))
                                .foregroundColor(.gray)
                        }
                    } header: {
                        Text("Storage")
                    }

                    Section {
                        Button("Delete all downloads") {
                            Task {
                                await offlineService.deleteAllDownloads()
                            }
                            HapticManager.shared.notification(type: .warning)
                        }
                        .foregroundColor(.red)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
            .task {
                offlineService.updateStorageInfo()
                qualitySetting = currentQualitySetting()
                wifiOnly = offlineService.downloadOnlyOnWiFi
                autoDelete = offlineService.autoDeleteWatchedVideos
                smartDownloads = offlineService.smartDownloadsEnabled
                storageLimit = Double(offlineService.maxStorageLimit) / 1_000_000_000.0
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        applyQualitySetting()
                        offlineService.downloadOnlyOnWiFi = wifiOnly
                        offlineService.autoDeleteWatchedVideos = autoDelete
                        offlineService.smartDownloadsEnabled = smartDownloads
                        offlineService.maxStorageLimit = Int64(storageLimit * 1_000_000_000.0)
                        HapticManager.shared.impact(style: .medium)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                }
            }
        }
    }

    private func currentQualitySetting() -> QualitySetting {
        if offlineService.alwaysAskDownloadQuality { return .alwaysAsk }
        switch offlineService.downloadQuality {
        case .low, .medium: return .standard
        case .high: return .higher
        case .hd, .highest: return .best
        }
    }

    private func applyQualitySetting() {
        switch qualitySetting {
        case .alwaysAsk:
            offlineService.alwaysAskDownloadQuality = true
        case .standard:
            offlineService.alwaysAskDownloadQuality = false
            offlineService.downloadQuality = .medium
        case .higher:
            offlineService.alwaysAskDownloadQuality = false
            offlineService.downloadQuality = .high
        case .best:
            offlineService.alwaysAskDownloadQuality = false
            offlineService.downloadQuality = .hd
        }
    }
}

#Preview {
    DownloadSettingsView()
}
