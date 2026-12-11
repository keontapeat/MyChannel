import SwiftUI

struct StoryArchiveView: View {
    let stories: [Story]
    let manuallyArchivedStoryIds: Set<String>
    let onAddToHighlight: (Story) -> Void
    let onDelete: (Story) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var storyPendingDelete: Story?
    @State private var isDeleting = false
    @State private var deleteErrorMessage: String?
    @State private var showDeleteError = false

    var body: some View {
        NavigationStack {
            List {
                if stories.isEmpty {
                    emptyState
                } else {
                    ForEach(stories) { story in
                        archiveRow(story)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    storyPendingDelete = story
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            .navigationTitle("Story Archive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Delete permanently?", isPresented: Binding(
                get: { storyPendingDelete != nil },
                set: { if !$0 { storyPendingDelete = nil } }
            )) {
                Button("Delete", role: .destructive) {
                    guard let story = storyPendingDelete else { return }
                    Task { await performDelete(story) }
                }
                Button("Cancel", role: .cancel) {
                    storyPendingDelete = nil
                }
            } message: {
                Text("This story will be removed from your archive and deleted for everyone.")
            }
            .alert("Couldn’t delete story", isPresented: $showDeleteError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(deleteErrorMessage ?? "Please try again.")
            }
            .overlay {
                if isDeleting {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        ProgressView()
                            .padding(20)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "archivebox")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No archived stories")
                .font(.headline)
            Text("Expired stories and anything you archive will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
        .listRowSeparator(.hidden)
    }

    private func archiveRow(_ story: Story) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: story.mediaURL)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 10)
                    .fill(AppTheme.Colors.surface)
            }
            .frame(width: 56, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    statusBadge(for: story)
                    Text(story.createdAt.storyHeaderTimeDisplay)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(story.caption ?? story.text ?? "Story")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Text(story.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                Button("Add to Highlight") {
                    onAddToHighlight(story)
                }
                Button("Delete", role: .destructive) {
                    storyPendingDelete = story
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(story.caption ?? "Story"), \(statusLabel(for: story))")
    }

    @ViewBuilder
    private func statusBadge(for story: Story) -> some View {
        Text(statusLabel(for: story))
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                manuallyArchivedStoryIds.contains(story.id)
                    ? Color.blue.opacity(0.85)
                    : Color.secondary.opacity(0.85),
                in: Capsule()
            )
    }

    private func statusLabel(for story: Story) -> String {
        manuallyArchivedStoryIds.contains(story.id) ? "Archived" : "Expired"
    }

    private func performDelete(_ story: Story) async {
        isDeleting = true
        defer {
            isDeleting = false
            storyPendingDelete = nil
        }
        do {
            try await onDelete(story)
            HapticManager.shared.notification(type: .success)
        } catch {
            deleteErrorMessage = error.localizedDescription
            showDeleteError = true
        }
    }
}