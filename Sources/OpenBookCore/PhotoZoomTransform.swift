import CoreGraphics

/// The pinch midpoint is in photo coordinates. Keep the point originally
/// between the fingers under their moving midpoint, within the photo edges.
public struct PhotoZoomTransform: Equatable, Sendable {
    public let scale: CGFloat
    public let offset: CGSize

    public init(size: CGSize, start: CGPoint, current: CGPoint, magnification: CGFloat) {
        let factor = magnification.isFinite ? min(6, max(1, magnification)) : 1
        func displacement(_ length: CGFloat, _ anchor: CGFloat, _ position: CGFloat) -> CGFloat {
            guard length > 0, length.isFinite, anchor.isFinite, position.isFinite else { return 0 }
            let limit = length * (factor - 1) / 2
            let delta = position - anchor + (length / 2 - anchor) * (factor - 1)
            return min(limit, max(-limit, delta))
        }
        scale = factor
        offset = CGSize(width: displacement(size.width, start.x, current.x),
                        height: displacement(size.height, start.y, current.y))
    }
}
