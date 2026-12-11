import SwiftUI
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

struct StudioAudienceSegmentsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var crm = CreatorCRMService.shared
    @State private var name = ""
    @State private var basis = "subscriberCount"
    @State private var isSaving = false

    var body: some View {
        List {
            Section("New segment") {
                TextField("Segment name", text: $name)
                Picker("Count from", selection: $basis) {
                    Text("Subscribers").tag("subscriberCount")
                    Text("Published videos").tag("videoCount")
                }
                Button(isSaving ? "Saving…" : "Save segment") {
                    Task { await save() }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            Section("Saved segments") {
                if crm.segments.isEmpty {
                    Text("No segments saved for this channel.")
                }
                ForEach(crm.segments) { segment in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(segment.name)
                        Text(segmentCaption(segment))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Audience segments")
        .task { await reload() }
    }

    private func reload() async {
        guard let uid = appState.currentUser?.id else { return }
        try? await crm.loadSegments(creatorUid: uid)
        let videoCount = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: uid, limit: 100).count
        await crm.refreshRecordedCounts(
            creatorUid: uid,
            subscriberCount: appState.currentUser?.subscriberCount ?? 0,
            videoCount: videoCount
        )
        try? await crm.loadSegments(creatorUid: uid)
    }

    private func save() async {
        guard let uid = appState.currentUser?.id else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        let count: Int
        if basis == "videoCount" {
            count = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: uid, limit: 100).count
        } else {
            count = appState.currentUser?.subscriberCount ?? 0
        }
        _ = try? await crm.createSegment(
            creatorUid: uid,
            name: trimmed,
            criteria: [SegmentCriterion(field: basis, op: "==", value: "channel")],
            recordedCount: count
        )
        name = ""
        HapticManager.shared.notification(type: .success)
        await reload()
    }

    private func segmentCaption(_ segment: CRMAudienceSegment) -> String {
        switch segment.criteria.first?.field {
        case "subscriberCount":
            return "\(segment.memberCount) subscribers"
        case "videoCount":
            return "\(segment.memberCount) published videos"
        default:
            return segment.memberCount == 0 ? "Member count not recorded yet" : "\(segment.memberCount) members"
        }
    }
}

struct StudioSponsorshipsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var sponsorships = SponsorshipCRMService.shared
    @State private var brand = ""
    @State private var brief = ""
    @State private var isSaving = false

    var body: some View {
        List {
            Section("New campaign") {
                TextField("Brand", text: $brand)
                TextField("Brief", text: $brief)
                Button(isSaving ? "Saving…" : "Save as proposed") {
                    Task { await save() }
                }
                .disabled(brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            Section("Campaigns") {
                if sponsorships.campaigns.isEmpty {
                    Text("No sponsorship campaigns stored.")
                }
                ForEach(sponsorships.campaigns) { campaign in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(campaign.brandName)
                        Text(campaign.briefSummary.isEmpty ? campaign.status.rawValue : "\(campaign.status.rawValue) · \(campaign.briefSummary)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if campaign.status == .proposed {
                            Button("Mark active") {
                                Task {
                                    try? await sponsorships.updateStatus(campaignId: campaign.id, status: .active)
                                    await reload()
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sponsorships")
        .task { await reload() }
    }

    private func reload() async {
        guard let uid = appState.currentUser?.id else { return }
        try? await sponsorships.loadCampaigns(creatorUid: uid)
    }

    private func save() async {
        guard let uid = appState.currentUser?.id else { return }
        let trimmed = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        try? await sponsorships.createCampaign(creatorUid: uid, brandName: trimmed, brief: brief, budget: 0)
        brand = ""
        brief = ""
        HapticManager.shared.notification(type: .success)
        await reload()
    }
}

struct StudioLicensingDealsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var licensing = ContentLicensingOutboundService.shared
    @State private var licensee = ""
    @State private var videos: [Video] = []
    @State private var videoId = ""
    @State private var isSaving = false

    var body: some View {
        List {
            Section("New draft deal") {
                TextField("Licensee", text: $licensee)
                Picker("Video", selection: $videoId) {
                    Text("Choose a video").tag("")
                    ForEach(videos) { video in
                        Text(video.title).tag(video.id)
                    }
                }
                Button(isSaving ? "Saving…" : "Save draft") {
                    Task { await save() }
                }
                .disabled(licensee.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || videoId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            Section("Deals") {
                if licensing.deals.isEmpty {
                    Text("No licensing deals stored.")
                }
                ForEach(licensing.deals) { deal in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(deal.licensee)
                        Text("\(deal.status.rawValue) · \(videos.first { $0.id == deal.videoId }?.title ?? deal.videoId)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if deal.status == .draft {
                            Button("Mark active") {
                                Task {
                                    try? await licensing.updateStatus(dealId: deal.id, status: .active)
                                    await reload()
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Licensing deals")
        .task { await reload() }
    }

    private func reload() async {
        guard let uid = appState.currentUser?.id else { return }
        try? await licensing.loadDeals(creatorUid: uid)
        videos = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: uid, limit: 50)
        if videoId.isEmpty { videoId = videos.first?.id ?? "" }
    }

    private func save() async {
        guard let uid = appState.currentUser?.id else { return }
        isSaving = true
        defer { isSaving = false }
        _ = try? await licensing.createDeal(
            videoId: videoId.trimmingCharacters(in: .whitespacesAndNewlines),
            creatorUid: uid,
            licensee: licensee.trimmingCharacters(in: .whitespacesAndNewlines),
            territories: ["US"],
            exclusivity: .nonExclusive,
            termMonths: 12,
            revenueShare: 0
        )
        licensee = ""
        videoId = ""
        HapticManager.shared.notification(type: .success)
        await reload()
    }
}

struct StudioClearancesView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var rights = RightsClearanceV2Service.shared
    @State private var videos: [Video] = []
    @State private var videoId = ""
    @State private var claimLines: [String: String] = [:]
    @State private var isSaving = false

    var body: some View {
        List {
            Section("Request clearance") {
                Picker("Video", selection: $videoId) {
                    Text("Choose a video").tag("")
                    ForEach(videos) { video in
                        Text(video.title).tag(video.id)
                    }
                }
                Button(isSaving ? "Saving…" : "Save as pending") {
                    Task { await save() }
                }
                .disabled(videoId.isEmpty || isSaving)
            }
            if rights.clearances.isEmpty {
                Text("No clearance requests stored for this channel.")
            }
            ForEach(rights.clearances) { request in
                VStack(alignment: .leading, spacing: 4) {
                    Text(videos.first { $0.id == request.videoId }?.title ?? request.videoId)
                    Text(clearanceCaption(request))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("Rights clearances")
        .task { await reload() }
    }

    private func reload() async {
        guard let uid = appState.currentUser?.id else { return }
        try? await rights.loadClearances(creatorUid: uid)
        await rights.syncPendingWithClaims()
        try? await rights.loadClearances(creatorUid: uid)
        videos = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: uid, limit: 50)
        if videoId.isEmpty { videoId = videos.first?.id ?? "" }
        await loadClaimLines()
    }

    private func loadClaimLines() async {
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        var lines: [String: String] = [:]
        for request in rights.clearances where request.status == .needsReview {
            let docs = (try? await db.collection("videos").document(request.videoId)
                .collection("copyrightClaims").limit(to: 3).getDocuments())?.documents ?? []
            let parts = docs.map { doc -> String in
                let data = doc.data()
                let who = (data["claimant"] as? String) ?? (data["owner"] as? String) ?? "Claimant"
                let status = (data["status"] as? String) ?? "Active"
                if let dispute = data["disputeStatus"] as? String, !dispute.isEmpty {
                    return "\(who) · \(status) · dispute \(dispute)"
                }
                return "\(who) · \(status)"
            }
            if !parts.isEmpty {
                lines[request.id] = parts.joined(separator: "\n")
            }
        }
        claimLines = lines
        #endif
    }

    private func clearanceCaption(_ request: ClearanceRequest) -> String {
        if request.status == .pending { return "pending review" }
        if request.status == .needsReview {
            return claimLines[request.id] ?? "needs review · a copyright claim is on this video"
        }
        return "\(request.status.rawValue) · \(request.riskLevel.rawValue)"
    }

    private func save() async {
        guard let uid = appState.currentUser?.id, !videoId.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        try? await rights.recordRequest(videoId: videoId, creatorUid: uid, territories: ["US"])
        HapticManager.shared.notification(type: .success)
        await reload()
    }
}

struct StudioFormatJobsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var publisher = MultiFormatPublisherService.shared
    @State private var videos: [Video] = []
    @State private var videoId = ""
    @State private var selectedFormats: Set<OutputFormat> = [.flick]
    @State private var isSaving = false

    var body: some View {
        List {
            Section("Queue a job") {
                Picker("Video", selection: $videoId) {
                    Text("Choose a video").tag("")
                    ForEach(videos) { video in
                        Text(video.title).tag(video.id)
                    }
                }
                ForEach(OutputFormat.allCases, id: \.self) { format in
                    Toggle(format.rawValue, isOn: Binding(
                        get: { selectedFormats.contains(format) },
                        set: { isOn in
                            if isOn { selectedFormats.insert(format) } else { selectedFormats.remove(format) }
                        }
                    ))
                }
                Button(isSaving ? "Saving…" : "Queue") {
                    Task { await save() }
                }
                .disabled(videoId.isEmpty || selectedFormats.isEmpty || isSaving)
            }
            if publisher.jobs.isEmpty {
                Text("No multi-format jobs stored for this channel.")
            }
            ForEach(publisher.jobs) { job in
                VStack(alignment: .leading, spacing: 4) {
                    Text(videos.first { $0.id == job.sourceVideoId }?.title ?? job.sourceVideoId)
                    Text(job.formats.isEmpty ? job.status.rawValue : "\(job.status.rawValue) · \(job.formats.map { $0.type.rawValue }.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("Format jobs")
        .task { await reload() }
    }

    private func reload() async {
        guard let uid = appState.currentUser?.id else { return }
        try? await publisher.loadJobs(creatorUid: uid)
        videos = await VideoFirestoreService.shared.fetchVideosByCreator(creatorId: uid, limit: 50)
        if videoId.isEmpty { videoId = videos.first?.id ?? "" }
    }

    private func save() async {
        guard let uid = appState.currentUser?.id, !videoId.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        _ = try? await publisher.queueJob(sourceVideoId: videoId, creatorUid: uid, formats: Array(selectedFormats))
        HapticManager.shared.notification(type: .success)
        await reload()
    }
}
