import SwiftUI

// MARK: - More Like This
// TMDB similar titles when available, merged with genre matches from the live catalog.
struct MovieDetailRelatedSection: View {
    let movie: FreeMovie
    let onSelect: (FreeMovie) -> Void

    @State private var related: [FreeMovie] = []
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading && related.isEmpty {
                loadingRow
            } else if related.isEmpty {
                EmptyView()
            } else {
                contentRow
            }
        }
        .task(id: movie.id) {
            isLoading = true
            let picks = await MovieRelatedEngine.related(to: movie, limit: 12)
            await MainActor.run {
                related = picks
                isLoading = false
            }
        }
    }

    private var contentRow: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("More Like This")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(related) { item in
                        Button {
                            HapticManager.shared.impact(style: .light)
                            onSelect(item)
                        } label: {
                            MovieThumbnailView(movie: item, itemWidth: 124, posterHeight: 186)
                        }
                        .buttonStyle(PressableScaleStyle())
                        .accessibilityLabel("Open \(item.title)")
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var loadingRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More Like This")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.Colors.primary)
                Text("Finding recommendations…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Loading more like this recommendations")
    }
}