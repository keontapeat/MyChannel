import SwiftUI

/// Full list for Music Hub “See all” on creator-uploaded tracks.
struct CreatorMusicListView: View {
    enum Mode: String {
        case newDrops = "New Artist Drops"
        case trending = "Trending on MyChannel"
    }

    let mode: Mode
    let tracks: [UploadedTrack]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    ContentUnavailableView(
                        mode == .newDrops ? "No new drops yet" : "Nothing trending yet",
                        systemImage: "music.note",
                        description: Text("Upload an original track or check back after review.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(tracks) { track in
                                ArtistTrackCard(track: track)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(20)
                    }
                }
            }
            .navigationTitle(mode.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}