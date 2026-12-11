//
//  LiveProfileIdentity.swift
//  MyChannel
//
//  The signed-in profile is the source of truth for that person's name and
//  photo. Video documents keep an older copy; screens read through here so a
//  save shows up everywhere without waiting for those copies.
//

import SwiftUI

@MainActor
final class LiveProfileIdentity: ObservableObject {
    static let shared = LiveProfileIdentity()

    @Published private(set) var user: User?

    private init() {
        user = AppState.shared.currentUser ?? AuthenticationManager.shared.currentUser
        NotificationCenter.default.addObserver(
            forName: .userProfileUpdated,
            object: nil,
            queue: .main
        ) { note in
            guard let user = note.object as? User else { return }
            Task { @MainActor in
                LiveProfileIdentity.shared.user = user
            }
        }
    }

    func publish(_ user: User) {
        self.user = user
    }

    private var account: User? {
        AppState.shared.currentUser ?? AuthenticationManager.shared.currentUser ?? user
    }

    func displayName(for creatorId: String, fallback: String) -> String {
        guard let account, account.id == creatorId else { return fallback }
        let name = account.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    func username(for creatorId: String, fallback: String) -> String {
        guard let account, account.id == creatorId else { return fallback }
        let name = account.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    func imageURL(for creatorId: String, fallback: String?) -> String? {
        guard let account, account.id == creatorId else { return fallback }
        let live = account.profileImageURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return live.isEmpty ? fallback : live
    }
}

struct LiveCreatorName: View {
    let creatorId: String
    let fallback: String
    @ObservedObject private var identity = LiveProfileIdentity.shared

    var body: some View {
        Text(identity.displayName(for: creatorId, fallback: fallback))
            .lineLimit(1)
    }
}

struct LiveCreatorAvatar: View {
    let creatorId: String
    let fallbackURL: String?
    let fallbackName: String
    let size: CGFloat
    @ObservedObject private var identity = LiveProfileIdentity.shared

    var body: some View {
        let url = identity.imageURL(for: creatorId, fallback: fallbackURL)
        ProfileAvatarView(urlString: url, size: size)
            .accessibilityLabel(identity.displayName(for: creatorId, fallback: fallbackName))
    }
}
