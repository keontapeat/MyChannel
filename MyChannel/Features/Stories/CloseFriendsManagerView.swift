import SwiftUI

struct CloseFriendsManagerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var memberUsers: [User] = []
    @State private var suggestions: [User] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showError = false

    var body: some View {
        List {
            Section {
                Text("People on this list can view your Close Friends stories. You can change the list anytime.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }

            Section("Close friends (\(memberUsers.count))") {
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                } else if memberUsers.isEmpty {
                    Text("No close friends yet. Add people from your subscriptions below.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(memberUsers) { user in
                        CloseFriendRow(user: user) {
                            Task { await remove(user) }
                        }
                    }
                }
            }

            if !suggestions.isEmpty {
                Section("Add from subscriptions") {
                    ForEach(suggestions) { user in
                        Button {
                            Task { await add(user) }
                        } label: {
                            HStack(spacing: 12) {
                                CloseFriendRow(user: user, showRemove: false) { }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(AppTheme.Colors.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Close Friends")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .alert("Couldn't update list", isPresented: $showError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    private func reload() async {
        guard let creatorId = appState.currentUser?.id else { return }
        isLoading = true
        defer { isLoading = false }

        let memberIds = await CloseFriendsService.shared.listMemberIds(creatorId: creatorId)
        let members: [User] = await withTaskGroup(of: User?.self) { group in
            for id in memberIds {
                group.addTask { try? await UserFirestoreService.shared.fetchUser(id: id) }
            }
            var result: [User] = []
            for await user in group { if let user { result.append(user) } }
            return result
        }

        let subs = appState.subscriptions.filter { $0 != creatorId && !memberIds.contains($0) }
        let suggested: [User] = await withTaskGroup(of: User?.self) { group in
            for id in subs.prefix(40) {
                group.addTask { try? await UserFirestoreService.shared.fetchUser(id: id) }
            }
            var result: [User] = []
            for await user in group { if let user { result.append(user) } }
            return result.sorted { $0.username < $1.username }
        }

        await MainActor.run {
            memberUsers = members.sorted { $0.username < $1.username }
            suggestions = suggested
        }
    }

    private func add(_ user: User) async {
        guard let creatorId = appState.currentUser?.id else { return }
        do {
            try await CloseFriendsService.shared.addMember(creatorId: creatorId, memberId: user.id)
            HapticManager.shared.notification(type: .success)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func remove(_ user: User) async {
        guard let creatorId = appState.currentUser?.id else { return }
        do {
            try await CloseFriendsService.shared.removeMember(creatorId: creatorId, memberId: user.id)
            HapticManager.shared.selection()
            await reload()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

private struct CloseFriendRow: View {
    let user: User
    var showRemove: Bool = true
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatarView(urlString: user.profileImageURL ?? "", size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.system(size: 15, weight: .semibold))
                Text("@\(user.username)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if showRemove {
                Button(role: .destructive, action: onRemove) {
                    Text("Remove")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}