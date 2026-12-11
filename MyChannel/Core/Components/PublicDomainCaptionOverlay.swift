import SwiftUI

/// Shows the next public-domain film in the last 20 seconds, with a way to stay here.
struct PublicDomainUpNextBanner: View {
    let video: Video

    @ObservedObject private var player = GlobalVideoPlayerManager.shared
    @ObservedObject private var autoplay = PublicDomainAutoplay.shared

    private var remaining: TimeInterval {
        max(0, player.duration - player.currentTime)
    }

    private var isVisible: Bool {
        guard video.id.hasPrefix("movie-ia-pd-"),
              autoplay.upcoming != nil,
              player.duration > 60,
              remaining <= 20,
              remaining > 0.5 else { return false }
        return true
    }

    var body: some View {
        VStack {
            Spacer()
            if isVisible, let next = autoplay.upcoming {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Up next · \(Int(remaining.rounded()))s")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                        Text(next.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(detailLine(for: next))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("Play now") {
                        HapticManager.shared.impact(style: .medium)
                        NotificationCenter.default.post(name: .publicDomainPlayNow, object: next.id)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white, in: Capsule())
                    .accessibilityLabel("Play \(next.title) now")
                    Button("Cancel") {
                        HapticManager.shared.impact(style: .light)
                        autoplay.cancel(for: video.id)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.16), in: Capsule())
                    .accessibilityLabel("Cancel up next")
                }
                .padding(12)
                .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 24)
                .padding(.bottom, 88)
            }
        }
    }

    private func detailLine(for movie: FreeMovie) -> String {
        var parts: [String] = []
        if movie.year > 0 { parts.append(String(movie.year)) }
        if !movie.director.isEmpty { parts.append(movie.director) }
        if movie.runtime > 0 { parts.append(movie.formattedRuntime) }
        return parts.joined(separator: " · ")
    }
}

extension Notification.Name {
    static let publicDomainPlayNow = Notification.Name("mychannel.publicDomainPlayNow")
}

/// Draws WebVTT cues for a public-domain film while the global player is running.
/// Archive captions are a separate file, so they are not inside the mp4.
struct PublicDomainCaptionOverlay: View {
    let video: Video

    @ObservedObject private var player = GlobalVideoPlayerManager.shared
    @ObservedObject private var autoplay = PublicDomainAutoplay.shared
    @State private var cues: [Cue] = []

    var body: some View {
        VStack {
            Spacer()
            if autoplay.captionsEnabled, let line = activeLine {
                Text(line)
                    .font(.system(size: autoplay.captionSize, weight: .semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 28)
                    .padding(.bottom, 36)
                    .accessibilityLabel(line)
            }
        }
        .allowsHitTesting(false)
        .task(id: video.id) {
            cues = await Self.loadCues(from: video)
        }
    }

    private var activeLine: String? {
        let time = player.currentTime
        guard let cue = cues.last(where: { time >= $0.start && time <= $0.end }) else { return nil }
        let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private struct Cue {
        let start: TimeInterval
        let end: TimeInterval
        let text: String
    }

    private static func loadCues(from video: Video) async -> [Cue] {
        guard video.id.hasPrefix("movie-ia-pd-"),
              let raw = video.subtitles?.first?.url,
              let url = URL(string: raw) else { return [] }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let body = String(data: data, encoding: .utf8) else { return [] }
            return parse(body)
        } catch {
            return []
        }
    }

    private static func parse(_ body: String) -> [Cue] {
        var cues: [Cue] = []
        var pendingTimes: (TimeInterval, TimeInterval)?
        var lines: [String] = []
        func flush() {
            if let times = pendingTimes {
                let text = lines.joined(separator: " ")
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                if !text.isEmpty {
                    cues.append(Cue(start: times.0, end: times.1, text: text))
                }
            }
            pendingTimes = nil
            lines = []
        }
        for rawLine in body.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
                continue
            }
            if line.hasPrefix("WEBVTT") || line.hasPrefix("NOTE") { continue }
            if line.contains("-->") {
                flush()
                let parts = line.components(separatedBy: "-->")
                if parts.count >= 2, let start = timestamp(parts[0]), let end = timestamp(parts[1]) {
                    pendingTimes = (start, end)
                }
                continue
            }
            if pendingTimes != nil, !line.allSatisfy(\.isNumber) {
                lines.append(line)
            }
        }
        flush()
        return cues
    }

    private static func timestamp(_ raw: String) -> TimeInterval? {
        let token = raw.split(separator: " ").first.map(String.init) ?? raw
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        let pieces = trimmed.split(separator: ":").map(String.init)
        guard pieces.count == 2 || pieces.count == 3 else { return nil }
        let secondsPart = pieces.last ?? "0"
        let seconds = Double(secondsPart.replacingOccurrences(of: ",", with: ".")) ?? 0
        if pieces.count == 2 {
            let minutes = Double(pieces[0]) ?? 0
            return minutes * 60 + seconds
        }
        let hours = Double(pieces[0]) ?? 0
        let minutes = Double(pieces[1]) ?? 0
        return hours * 3600 + minutes * 60 + seconds
    }
}
