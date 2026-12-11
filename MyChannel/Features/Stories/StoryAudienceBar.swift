import SwiftUI

/// Instagram-style audience chip for the Ultimate Story Creator publish bar.
struct StoryAudienceBar: View {
    @Binding var audience: StoryPublishAudience
  @State private var showPicker = false

    var body: some View {
        Button {
            HapticManager.shared.selection()
            showPicker = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: audience.iconName)
                Text(audience.displayName)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .confirmationDialog("Story audience", isPresented: $showPicker, titleVisibility: .visible) {
            ForEach(StoryPublishAudience.allCases) { option in
                Button(option.displayName) { audience = option }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Choose who can see this story.")
        }
        .accessibilityLabel("Story audience: \(audience.displayName)")
    }
}

enum StoryPublishAudience: String, CaseIterable, Identifiable {
    case `public`
    case friends
    case closeFriends = "close_friends"
    case followers

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .public: return "Everyone"
        case .friends: return "Friends"
        case .closeFriends: return "Close Friends"
        case .followers: return "Followers"
        }
    }

    var iconName: String {
        switch self {
        case .public: return "globe"
        case .friends: return "person.2.fill"
        case .closeFriends: return "star.fill"
        case .followers: return "person.crop.circle.badge.checkmark"
        }
    }
}