import CoreGraphics
import Testing
import OpenBookCore

struct PhotoZoomTests {
    @Test func keepsSubjectUnderMovingFingers() {
        let size = CGSize(width: 400, height: 600)
        let start = CGPoint(x: 100, y: 450)
        let current = CGPoint(x: 130, y: 390)
        let zoom = PhotoZoomTransform(size: size, start: start, current: current, magnification: 3)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        #expect(center.x + (start.x - center.x) * zoom.scale + zoom.offset.width == current.x)
        #expect(center.y + (start.y - center.y) * zoom.scale + zoom.offset.height == current.y)
    }

    @Test func limitsPanAndScaleAndResetsBelowOne() {
        let size = CGSize(width: 600, height: 200)
        let far = CGPoint(x: -5000, y: 5000)
        let zoom = PhotoZoomTransform(size: size, start: .zero, current: far, magnification: 9)
        #expect(zoom.scale == 6)
        #expect(zoom.offset == CGSize(width: -1500, height: 500))
        for scale in [0.8, 1, CGFloat.nan] {
            let reset = PhotoZoomTransform(size: size, start: .zero, current: far, magnification: scale)
            #expect(reset.scale == 1 && reset.offset == .zero)
        }
    }
}
