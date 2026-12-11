import SwiftUI
import AVFoundation

struct RawPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> RawPlayerContainerView {
        let view = RawPlayerContainerView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = NativePiPController.shared.claims(player) ? nil : player
        return view
    }

    func updateUIView(_ uiView: RawPlayerContainerView, context: Context) {
        uiView.playerLayer.player = NativePiPController.shared.claims(player) ? nil : player
        uiView.playerLayer.videoGravity = videoGravity
    }

    final class RawPlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
