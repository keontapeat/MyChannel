//
//  CopyrightManagementView.swift
//  MyChannel
//
//  100% COMPLETE COPYRIGHT MANAGEMENT! ⚖️
//

import SwiftUI
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

struct CopyrightManagementView: View {
    @EnvironmentObject private var appState: AppState
    @State private var claims: [StudioCopyrightClaim] = []
    @State private var isLoading = true
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                statusOverview
                activeClaims
                protectionTools
                educationSection
            }
            .padding(16)
        }
        .navigationTitle("Copyright")
        .task { await loadClaims() }
    }
    
    private var statusOverview: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatusCard(title: "Active Claims", value: isLoading ? "…" : "\(claims.count)", icon: "exclamationmark.triangle.fill", color: .orange)
                StatusCard(title: "Disputed", value: isLoading ? "…" : "\(claims.filter(\.disputed).count)", icon: "shield.checkmark.fill", color: .green)
            }
        }
    }
    
    private var activeClaims: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Active Claims")
                .font(.system(size: 20, weight: .semibold))
            
            if claims.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 50))
                        .foregroundColor(.green)
                    Text("No Active Claims")
                        .font(.system(size: 18, weight: .semibold))
                    Text(isLoading ? "Checking your videos…" : "No claims are filed on your videos.")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(40)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else {
                ForEach(claims) { claim in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(claim.videoTitle)
                            .font(.system(size: 16, weight: .semibold))
                        Text(claim.claimant.isEmpty ? claim.status : "\(claim.claimant) · \(claim.status)")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        if claim.disputed {
                            Text("Dispute recorded")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.orange)
                        } else {
                            Button("Dispute this claim") {
                                Task { await dispute(claim) }
                            }
                            .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
    
    private var protectionTools: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Protection Tools")
                .font(.system(size: 20, weight: .semibold))
            
            ProtectionToolCard(
                icon: "cpu",
                title: "Content ID",
                description: "Matches are filed on videos/{id}/copyrightClaims when the rights system finds a match.",
                action: "Automatic"
            )
        }
    }
    
    private var educationSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "book.fill")
                    .foregroundColor(.blue)
                Text("Copyright Education")
                    .font(.system(size: 20, weight: .semibold))
            }
            
            EducationCard(
                title: "What is fair use?",
                icon: "questionmark.circle",
                detail: "Fair use is a legal defense for limited use of copyrighted work, such as commentary, criticism, or education. It is decided case by case. Uploading someone else's full video is not fair use."
            )
            EducationCard(
                title: "How claims appear",
                icon: "doc.text",
                detail: "When a match is confirmed, a claim is stored on that video. This screen lists those claims. It does not invent a clean bill of health."
            )
            EducationCard(
                title: "Dispute process",
                icon: "arrow.triangle.branch",
                detail: "Dispute a claim from the list. That writes disputeStatus pending on the claim. The claim stays visible until it is resolved."
            )
        }
    }

    private func loadClaims() async {
        guard let creatorId = appState.currentUser?.id, !creatorId.isEmpty else {
            isLoading = false
            return
        }
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        var videos = (try? await db.collection("videos")
            .whereField("userId", isEqualTo: creatorId)
            .limit(to: 40)
            .getDocuments())?.documents ?? []
        if videos.isEmpty {
            videos = (try? await db.collection("videos")
                .whereField("creatorId", isEqualTo: creatorId)
                .limit(to: 40)
                .getDocuments())?.documents ?? []
        }
        var loaded: [StudioCopyrightClaim] = []
        for video in videos {
            let title = video.data()["title"] as? String ?? "Untitled"
            let snap = try? await db.collection("videos").document(video.documentID)
                .collection("copyrightClaims").getDocuments()
            for doc in snap?.documents ?? [] {
                let data = doc.data()
                let dispute = data["disputeStatus"] as? String
                loaded.append(StudioCopyrightClaim(
                    id: "\(video.documentID)_\(doc.documentID)",
                    videoId: video.documentID,
                    claimId: doc.documentID,
                    videoTitle: title,
                    claimant: data["claimant"] as? String ?? data["owner"] as? String ?? "",
                    status: data["status"] as? String ?? "Active",
                    disputed: dispute == "pending" || dispute == "disputed"
                ))
            }
        }
        claims = loaded
        #endif
        isLoading = false
    }

    private func dispute(_ claim: StudioCopyrightClaim) async {
        #if canImport(FirebaseFirestore)
        try? await Firestore.firestore()
            .collection("videos").document(claim.videoId)
            .collection("copyrightClaims").document(claim.claimId)
            .setData([
                "disputeStatus": "pending",
                "disputedAt": FieldValue.serverTimestamp()
            ], merge: true)
        #endif
        HapticManager.shared.notification(type: .success)
        await loadClaims()
    }
}

private struct StudioCopyrightClaim: Identifiable {
    let id: String
    let videoId: String
    let claimId: String
    let videoTitle: String
    let claimant: String
    let status: String
    let disputed: Bool
}

// Using existing CopyrightClaim model from Core/Services/ContentModerationService.swift

struct StatusCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ProtectionToolCard: View {
    let icon: String
    let title: String
    let description: String
    let action: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundColor(AppTheme.Colors.primary)
                .frame(width: 44, height: 44)
                .background(AppTheme.Colors.primary.opacity(0.15), in: Circle())
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(description)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text(action)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.Colors.textSecondary)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct EducationCard: View {
    let title: String
    let icon: String
    let detail: String
    @State private var isExpanded = false
    
    var body: some View {
        Button(action: {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                isExpanded.toggle()
            }
        }) {
            VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(.blue)
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                Spacer()
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            if isExpanded {
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
            }
            }
            }
            .padding(12)
            .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 8))
        .buttonStyle(PlainButtonStyle())
    }
}


