import SwiftUI
import UIKit

struct MultiSourceAsyncImage<Content: View, Placeholder: View>: View {
    let urls: [URL]
    let content: (Image) -> Content
    let placeholder: () -> Placeholder
    
    @State private var image: UIImage?
    @State private var index: Int = 0
    @State private var isLoading = false
    
    init(
        urls: [URL],
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urls = urls
        self.content = content
        self.placeholder = placeholder
    }
    
    var body: some View {
        Group {
            if let image {
                content(Image(uiImage: image))
            } else {
                placeholder()
                    .onAppear { loadIfNeeded() }
                    .onChange(of: urlsSignature) { _ in
                        resetAndLoad()
                    }
            }
        }
    }
    
    private func loadIfNeeded() {
        guard image == nil, !isLoading else { return }
        loadCurrentOrNext()
    }
    
    private func loadCurrentOrNext() {
        guard index < urls.count else { return }
        let url = urls[index]

        // Hard block: never load placeholder/dummy image services.
        // picsum.photos and pravatar.cc are not real video thumbnails.
        // file:// URLs are device-local sandbox paths that break after reinstall.
        // If they slipped through posterCandidates for any reason, skip here.
        let host = url.host ?? ""
        if host.contains("picsum.photos") || host.contains("pravatar.cc") {
            Task { await tryNext() }
            return
        }
        if url.scheme == "file" {
            // Try loading from local filesystem — if the file is gone, skip to next.
            if let uiImage = UIImage(contentsOfFile: url.path) {
                self.image = uiImage.trimmingDarkEdgeBars()
                return
            } else {
                Task { await tryNext() }
                return
            }
        }

        // Check for asset:// URLs first - load from local assets
        if url.scheme == "asset" {
            let assetName = url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !assetName.isEmpty, let ui = UIImage(named: assetName) {
                self.image = ImageCache.shared.store(ui, for: url)
                return
            } else {
                // Asset not found, try next URL
                Task {
                    await tryNext()
                }
                return
            }
        }
        
        if let cached = ImageCache.shared.image(for: url) {
            self.image = cached
            return
        }
        
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                var config = URLSessionConfiguration.ephemeral
                config.requestCachePolicy = .returnCacheDataElseLoad
                config.urlCache = .shared
                let session = URLSession(configuration: config)
                var request = URLRequest(url: url)
                request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) || data.isEmpty {
                    await tryNext()
                    return
                }
                // Skip known service placeholder images.
                // YouTube's default "no thumbnail" placeholder (hqdefault, mqdefault, default)
                // returns HTTP 200 with ~1–2.5 KB of data — not a 404. Any image under 3 KB
                // from a ytimg.com or img.youtube.com host is that placeholder; skip it and
                // try the next candidate (0.jpg is always an auto-generated real frame).
                let isYouTubeHost = url.host?.contains("ytimg.com") == true
                    || url.host?.contains("img.youtube.com") == true
                if isYouTubeHost && data.count < 3_072 {
                    await tryNext()
                    return
                }
                if let ui = UIImage(data: data) {
                    let trimmed = ImageCache.shared.store(ui, for: url)
                    await MainActor.run { self.image = trimmed }
                } else {
                    await tryNext()
                }
            } catch {
                await tryNext()
            }
        }
    }
    
    @MainActor
    private func tryNext() async {
        index += 1
        isLoading = false
        if index < urls.count {
            loadCurrentOrNext()
        }
    }

    // MARK: - Helpers
    private var urlsSignature: String {
        urls.map { $0.absoluteString }.joined(separator: "|")
    }

    private func resetAndLoad() {
        image = nil
        index = 0
        isLoading = false
        loadIfNeeded()
    }
}

extension UIImage {
    /// Drops a thin near-black bar on the edge of a light thumbnail.
    /// A dark frame stays intact when the picture beside the bar is also dark.
    func trimmingDarkEdgeBars() -> UIImage {
        let source = normalizedUp()
        guard let cgImage = source.cgImage else { return self }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 32, height > 32 else { return self }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return self }

        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func luminance(x: Int, y: Int) -> Int {
            let i = (y * width + x) * 4
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])
            return (r * 3 + g * 6 + b) / 10
        }

        func columnStats(_ x: Int) -> (avg: Int, peak: Int) {
            var sum = 0
            var peak = 0
            var count = 0
            let step = max(1, height / 28)
            var y = 0
            while y < height {
                let value = luminance(x: x, y: y)
                sum += value
                peak = max(peak, value)
                count += 1
                y += step
            }
            return (sum / max(count, 1), peak)
        }

        func rowStats(_ y: Int) -> (avg: Int, peak: Int) {
            var sum = 0
            var peak = 0
            var count = 0
            let step = max(1, width / 28)
            var x = 0
            while x < width {
                let value = luminance(x: x, y: y)
                sum += value
                peak = max(peak, value)
                count += 1
                x += step
            }
            return (sum / max(count, 1), peak)
        }

        func isBar(_ stats: (avg: Int, peak: Int)) -> Bool {
            stats.avg < 16 && stats.peak < 40
        }

        let maxX = max(2, width / 10)
        let maxY = max(2, height / 10)
        var left = 0
        while left < maxX, isBar(columnStats(left)) { left += 1 }
        var right = 0
        while right < maxX, isBar(columnStats(width - 1 - right)) { right += 1 }
        var top = 0
        while top < maxY, isBar(rowStats(top)) { top += 1 }
        var bottom = 0
        while bottom < maxY, isBar(rowStats(height - 1 - bottom)) { bottom += 1 }

        if left > 0, columnStats(min(width - 1, left + 2)).avg < 52 { left = 0 }
        if right > 0, columnStats(max(0, width - right - 3)).avg < 52 { right = 0 }
        if top > 0, rowStats(min(height - 1, top + 2)).avg < 52 { top = 0 }
        if bottom > 0, rowStats(max(0, height - bottom - 3)).avg < 52 { bottom = 0 }

        guard left + right + top + bottom > 1 else { return self }
        guard left + right < width - 8, top + bottom < height - 8 else { return self }

        let rect = CGRect(x: left, y: top, width: width - left - right, height: height - top - bottom)
        guard let cropped = cgImage.cropping(to: rect) else { return self }
        return UIImage(cgImage: cropped, scale: source.scale, orientation: .up)
    }

    private func normalizedUp() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        MultiSourceAsyncImage(
            urls: [
                URL(string: "https://invalid.example.com/x.png")!,
                URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")!
            ],
            content: { $0.resizable().scaledToFill() },
            placeholder: {
                Rectangle().fill(Color.gray.opacity(0.25)).shimmer(active: true)
            }
        )
        .frame(width: 160, height: 240)
        .clipped()
        .cornerRadius(12)
    }
    .padding()
    .background(AppTheme.Colors.background)
}