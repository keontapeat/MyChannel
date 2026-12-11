import Foundation

enum FirestoreUserFacingError {
    /// Maps Firestore/network errors to copy safe to show in the app UI (no URLs or index payloads).
    static func message(for error: Error, context: String) -> String {
        let raw = error.localizedDescription.lowercased()

        if raw.contains("requires an index") || raw.contains("failed_precondition") {
            return "Creator music is syncing. Pull to refresh, or try again in a few minutes."
        }
        if raw.contains("offline") || raw.contains("network") || raw.contains("internet") {
            return "You’re offline. Check your connection and try again."
        }
        if raw.contains("permission") || raw.contains("insufficient permissions") {
            return "Sign in to see creator uploads and try again."
        }

        return "We couldn’t load \(context) right now. Please try again."
    }
}