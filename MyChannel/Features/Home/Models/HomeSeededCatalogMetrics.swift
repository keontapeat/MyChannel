import Foundation

/// Deterministic placeholder stats for curated Home seed rows (no `random()` jitter).
enum HomeSeededCatalogMetrics {
    static func unitDouble(_ seed: String) -> Double {
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return Double(hash % 10_000) / 10_000.0
    }

    static func duration(seed: String, range: ClosedRange<Double>) -> Double {
        let u = unitDouble(seed)
        return range.lowerBound + (range.upperBound - range.lowerBound) * u
    }

    static func int(seed: String, range: ClosedRange<Int>) -> Int {
        let u = unitDouble(seed)
        let span = range.upperBound - range.lowerBound
        return range.lowerBound + Int((u * Double(max(span, 1))).rounded(.down))
    }
}