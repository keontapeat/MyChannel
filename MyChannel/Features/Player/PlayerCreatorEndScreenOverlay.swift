import SwiftUI
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

struct CreatorEndScreenChip: Identifiable, Equatable {
    let id: String
    let type: String
    let startTime: TimeInterval
    let duration: TimeInterval
    let posX: Double
    let posY: Double
    let targetVideoId: String?
    let targetVideoTitle: String?
    let channelName: String?
    let linkURL: String?
    let linkTitle: String?
    let playlistId: String?
}

struct PlayerCreatorEndScreenOverlay: View {
    let videoId: String
    let currentTime: () -> TimeInterval
    let isSuppressed: Bool
    let onOpenVideo: (String) -> Void
    let onSubscribe: () -> Void
    let onOpenChannel: (String) -> Void
    let onOpenPlaylist: (String) -> Void

    @State private var elements: [CreatorEndScreenChip] = []

    private func visible(at time: TimeInterval) -> [CreatorEndScreenChip] {
        guard !isSuppressed else { return [] }
        return elements.filter { chip in
            time >= chip.startTime && time < chip.startTime + chip.duration
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let shown = visible(at: currentTime())
            GeometryReader { geo in
                ZStack {
                    Color.clear.allowsHitTesting(false)
                    ForEach(shown) { chip in
                        Button {
                            activate(chip)
                        } label: {
                            chipLabel(chip)
                        }
                        .buttonStyle(.plain)
                        .position(
                            x: geo.size.width * clamped(chip.posX),
                            y: geo.size.height * clamped(chip.posY)
                        )
                        .accessibilityLabel(accessibilityText(chip))
                    }
                }
            }
        }
        .task(id: videoId) {
            await load()
        }
    }

    private func chipLabel(_ chip: CreatorEndScreenChip) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon(for: chip.type))
                .font(.system(size: 12, weight: .semibold))
            Text(title(for: chip))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.Colors.primary, in: Capsule())
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
    }

    private func activate(_ chip: CreatorEndScreenChip) {
        HapticManager.shared.impact(style: .medium)
        switch chip.type {
        case "video":
            if let id = chip.targetVideoId, !id.isEmpty {
                onOpenVideo(id)
            }
        case "subscribe":
            onSubscribe()
        case "channel":
            if let name = chip.channelName, !name.isEmpty {
                onOpenChannel(name)
            }
        case "link":
            if let raw = chip.linkURL, let url = URL(string: raw), url.scheme == "https" {
                UIApplication.shared.open(url)
            }
        case "playlist":
            if let id = chip.playlistId, !id.isEmpty {
                onOpenPlaylist(id)
            }
        default:
            break
        }
    }

    private func icon(for type: String) -> String {
        switch type {
        case "video": return "play.fill"
        case "subscribe": return "person.badge.plus"
        case "channel": return "person.circle.fill"
        case "link": return "link"
        case "playlist": return "list.bullet"
        default: return "rectangle.on.rectangle"
        }
    }

    private func title(for chip: CreatorEndScreenChip) -> String {
        switch chip.type {
        case "video": return chip.targetVideoTitle ?? "Watch"
        case "subscribe": return "Subscribe"
        case "channel": return chip.channelName ?? "Channel"
        case "link": return chip.linkTitle ?? "Link"
        case "playlist": return "Playlist"
        default: return "More"
        }
    }

    private func accessibilityText(_ chip: CreatorEndScreenChip) -> String {
        "End screen \(title(for: chip))"
    }

    private func clamped(_ value: Double) -> Double {
        min(max(value, 0.08), 0.92)
    }

    private func load() async {
        #if canImport(FirebaseFirestore)
        let snapshot = try? await Firestore.firestore()
            .collection("endScreens")
            .document(videoId)
            .collection("elements")
            .getDocuments()
        let loaded = snapshot?.documents.compactMap { document in
            Self.decode(id: document.documentID, data: document.data())
        } ?? []
        await MainActor.run { elements = loaded }
        #endif
    }

    private static func decode(id: String, data: [String: Any]) -> CreatorEndScreenChip? {
        func number(_ key: String) -> Double? {
            if let value = data[key] as? Double { return value }
            if let value = data[key] as? Int { return Double(value) }
            if let value = data[key] as? NSNumber { return value.doubleValue }
            return nil
        }
        guard let type = data["type"] as? String, let start = number("startTime") else { return nil }
        return CreatorEndScreenChip(
            id: id,
            type: type,
            startTime: start,
            duration: max(5, number("duration") ?? 20),
            posX: number("posX") ?? number("positionX") ?? 0.5,
            posY: number("posY") ?? number("positionY") ?? 0.5,
            targetVideoId: (data["targetVideoId"] as? String) ?? (data["linkedVideoId"] as? String),
            targetVideoTitle: data["targetVideoTitle"] as? String,
            channelName: data["channelName"] as? String,
            linkURL: data["linkURL"] as? String,
            linkTitle: data["linkTitle"] as? String,
            playlistId: (data["playlistId"] as? String) ?? (data["linkedPlaylistId"] as? String)
        )
    }
}
