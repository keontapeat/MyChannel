import XCTest
@testable import MyChannel

final class FirestoreUserFacingErrorTests: XCTestCase {
    func testIndexErrorIsSanitized() {
        struct Fake: LocalizedError {
            var errorDescription: String? {
                "The query requires an index. You can create it here: https://console.firebase.google.com/"
            }
        }
        let msg = FirestoreUserFacingError.message(for: Fake(), context: "new music")
        XCTAssertFalse(msg.contains("firebase"))
        XCTAssertFalse(msg.contains("http"))
        XCTAssertTrue(msg.contains("Creator music") || msg.contains("refresh"))
    }

    func testGenericErrorUsesContext() {
        struct Fake: LocalizedError {
            var errorDescription: String? { "something broke" }
        }
        let msg = FirestoreUserFacingError.message(for: Fake(), context: "your library")
        XCTAssertTrue(msg.contains("your library"))
    }
}