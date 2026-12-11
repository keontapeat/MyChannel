import SwiftUI
import UIKit

/// Media-area touch router for the story viewer.
/// Returns nil from hit testing in the header and footer bands so SwiftUI buttons receive those touches.
struct StoryViewerTouchSurface: UIViewRepresentable {
    var topInset: CGFloat
    var bottomInset: CGFloat
    var onSingleTap: (CGPoint, CGSize) -> Void
    var onDoubleTap: () -> Void
    var onLongPressChanged: (Bool) -> Void
    var onDragChanged: (CGSize) -> Void
    var onDragEnded: (CGSize) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> PassthroughView {
        let view = PassthroughView()
        view.backgroundColor = .clear
        view.coordinator = context.coordinator

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.cancelsTouchesInView = false

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1

        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: PassthroughView, context: Context) {
        context.coordinator.parent = self
        uiView.topInset = topInset
        uiView.bottomInset = bottomInset
    }

    final class PassthroughView: UIView {
        weak var coordinator: Coordinator?
        var topInset: CGFloat = 180
        var bottomInset: CGFloat = 170

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard bounds.contains(point) else { return nil }
            if point.y < topInset || point.y > bounds.height - bottomInset {
                return nil
            }
            return self
        }
    }

    final class Coordinator: NSObject {
        var parent: StoryViewerTouchSurface

        init(parent: StoryViewerTouchSurface) {
            self.parent = parent
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view else { return }
            parent.onSingleTap(recognizer.location(in: view), view.bounds.size)
        }

        @objc func handleDoubleTap() {
            parent.onDoubleTap()
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                parent.onLongPressChanged(true)
            case .ended, .cancelled, .failed:
                parent.onLongPressChanged(false)
            default:
                break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            let translation = recognizer.translation(in: recognizer.view)
            let size = CGSize(width: translation.x, height: translation.y)
            switch recognizer.state {
            case .changed:
                parent.onDragChanged(size)
            case .ended, .cancelled:
                parent.onDragEnded(size)
            default:
                break
            }
        }
    }
}
