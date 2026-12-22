import OpenBookCore
import SwiftUI

/// A window-local copy of the loaded Image outside the clipped carousel.
@MainActor @Observable
final class PhotoZoom {
    struct Presentation {
        let id = UUID()
        let owner: UUID
        let image: Image
        let frame: CGRect
        let anchor: CGPoint
        var transform: PhotoZoomTransform
        var returning = false
    }

    private(set) var current: Presentation?

    func update(owner: UUID, image: Image, frame: () -> CGRect, anchor: CGPoint,
                midpoint: CGPoint, scale: CGFloat) {
        if current == nil || current?.returning == true {
            let rect = frame()
            guard !rect.isEmpty, !rect.isInfinite else { return }
            current = Presentation(owner: owner, image: image, frame: rect, anchor: anchor,
                                   transform: .init(size: rect.size, start: anchor, current: midpoint, magnification: scale))
            return
        }
        guard let photo = current, photo.owner == owner else { return }
        current?.transform = .init(size: photo.frame.size, start: photo.anchor, current: midpoint, magnification: scale)
    }

    func finish(owner: UUID, animated: Bool) {
        guard let photo = current, photo.owner == owner else { return }
        guard animated else { current = nil; return }
        guard !photo.returning else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            current?.returning = true
        } completion: {
            if self.current?.id == photo.id { self.current = nil }
        }
    }

    func cancel() { current = nil }
}

private struct PhotoZoomHost: ViewModifier {
    @State private var zoom = PhotoZoom()
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .environment(zoom)
            .overlay {
                GeometryReader { proxy in
                    if let photo = zoom.current {
                        let origin = proxy.frame(in: .global).origin
                        let offset = photo.returning ? CGSize.zero : photo.transform.offset
                        ZStack {
                            Color.black.opacity(photo.returning ? 0 : 0.4)
                            photo.image.resizable()
                                .allowedDynamicRange(FeedAppearance.mediaDynamicRange)
                                .scaledToFit()
                                .frame(width: photo.frame.width, height: photo.frame.height)
                                .scaleEffect(photo.returning ? 1 : photo.transform.scale)
                                .position(x: photo.frame.midX - origin.x + offset.width,
                                          y: photo.frame.midY - origin.y + offset.height)
                        }
                        .id(photo.id)
                        .transition(.identity)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onChange(of: phase) { _, value in if value != .active { zoom.cancel() } }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in zoom.cancel() }
    }
}

private struct PhotoZoomGesture: ViewModifier {
    let image: Image
    let frame: () -> CGRect
    @Environment(PhotoZoom.self) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var owner = UUID()
    #if os(macOS)
    @GestureState private var pinching = false
    #endif

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .overlay {
                PinchSurface(changed: { midpoint, scale in
                    zoom.update(owner: owner, image: image, frame: frame, anchor: midpoint,
                                midpoint: midpoint, scale: scale)
                }, ended: { zoom.finish(owner: owner, animated: !reduceMotion) })
                .accessibilityHidden(true)
            }
            #else
            .simultaneousGesture(MagnifyGesture()
                .updating($pinching) { _, state, _ in state = true }
                .onChanged { value in
                    let size = frame().size
                    let anchor = CGPoint(x: size.width * value.startAnchor.x, y: size.height * value.startAnchor.y)
                    zoom.update(owner: owner, image: image, frame: frame, anchor: anchor,
                                midpoint: anchor, scale: value.magnification)
                })
            .onChange(of: pinching) { _, active in
                if !active { zoom.finish(owner: owner, animated: !reduceMotion) }
            }
            #endif
            .onDisappear { zoom.finish(owner: owner, animated: false) }
    }
}

extension View {
    func photoZoomHost() -> some View { modifier(PhotoZoomHost()) }
    func photoZoom(image: Image, frame: @escaping () -> CGRect) -> some View {
        modifier(PhotoZoomGesture(image: image, frame: frame))
    }
}

#if os(iOS)
/// Track both fingers with one recognizer so a single finger remains free for
/// vertical scrolling, page swipes and double taps.
private struct PinchSurface: UIViewRepresentable {
    let changed: (CGPoint, CGFloat) -> Void
    let ended: () -> Void

    final class Surface: UIView {
        var callbacks: PinchSurface?

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                guard gesture.numberOfTouches == 2 else { return }
                callbacks?.changed(gesture.location(in: self), gesture.scale)
            case .ended, .cancelled, .failed:
                callbacks?.ended()
            default: break
            }
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isMultipleTouchEnabled = true
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: view, action: #selector(Surface.pinch(_:))))
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.callbacks = self }
}
#endif
