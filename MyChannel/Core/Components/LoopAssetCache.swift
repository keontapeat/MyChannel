import AVFoundation

/// Thread-safe asset cache for looping videos
actor LoopAssetCache {
    static let shared = LoopAssetCache()
    private var cache: [String: AVURLAsset] = [:]
    private var accessOrder: [String] = []
    
    // Max videos to keep in memory
    private let maxCapacity = 6

    private init() {}

    func asset(for urlString: String) -> AVURLAsset {
        if let cached = cache[urlString] {
            updateAccessOrder(for: urlString)
            return cached
        }
        
        let url = URL(string: urlString) ?? URL(fileURLWithPath: urlString)
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        
        cache[urlString] = asset
        updateAccessOrder(for: urlString)
        enforceCapacity()
        return asset
    }
    
    private func updateAccessOrder(for urlString: String) {
        if let index = accessOrder.firstIndex(of: urlString) {
            accessOrder.remove(at: index)
        }
        accessOrder.append(urlString)
    }
    
    private func enforceCapacity() {
        while cache.count > maxCapacity {
            let oldest = accessOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }
}
