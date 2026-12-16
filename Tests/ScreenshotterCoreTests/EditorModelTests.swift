import CoreGraphics
import Foundation
import Testing
@testable import ScreenshotterCore

@Suite struct EditorModelTests {
    let helper = ComposerTests()

    /// Center of the pixels whose red channel is below 60 inside `rect` (y counted from the bottom).
    func darkCentroid(_ image: CGImage, in rect: CGRect) -> CGPoint? {
        var sx: CGFloat = 0, sy: CGFloat = 0, n: CGFloat = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let p = helper.pixel(image, x, image.height - 1 - y)
                if p[0] < 60, p[3] > 200 { sx += CGFloat(x); sy += CGFloat(y); n += 1 }
            }
        }
        return n > 0 ? CGPoint(x: sx / n, y: sy / n) : nil
    }

    @Test func everyCounterNumberIsCenteredInItsCircle() throws {
        let base = helper.solid(400, 200, .white)
        let centers = [CGPoint(x: 60, y: 60), CGPoint(x: 200, y: 140), CGPoint(x: 330, y: 70)]
        var annotations = [Annotation.text("Hi", topLeft: CGPoint(x: 10, y: 190), color: .blue, size: 20)]
        for (i, c) in centers.enumerated() {
            annotations.append(.counter(i + 1, at: c, color: .red, fill: .black, size: 60))
        }
        let out = try #require(ImageComposer.compose(base: base, annotations: annotations, beautify: .plain))
        for c in centers {
            let centroid = try #require(darkCentroid(out, in: CGRect(x: c.x - 16, y: c.y - 16, width: 32, height: 32)))
            #expect(abs(centroid.x - c.x) < 5 && abs(centroid.y - c.y) < 5, "number off center at \(c): \(centroid)")
        }
    }

    @Test func cropKeepsOnlyTheChosenArea() throws {
        let ctx = ImageComposer.makeContext(width: 100, height: 100)!
        ctx.setFillColor(RGBA.white.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(RGBA.black.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 100)) // dark left border
        let base = ctx.makeImage()!
        let result = try #require(ImageComposer.compose(base: base, crop: CGRect(x: 10, y: 0, width: 90, height: 100),
                                                        annotations: [], beautify: .plain))
        #expect(result.image.width == 90 && result.image.height == 100)
        #expect(helper.pixel(result.image, 0, 50) == [255, 255, 255, 255])
        #expect(result.offset == CGPoint(x: -10, y: 0))
    }

    @Test func growCanvasAddsSpaceWhereAnArrowSticksOut() throws {
        let base = helper.solid(100, 100, .white)
        let arrow = Annotation.arrow(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 160, y: 50), color: .red, width: 4)
        var options = BeautifyOptions.plain
        options.autoExpand = true
        let result = try #require(ImageComposer.compose(base: base, crop: nil, annotations: [arrow], beautify: options))
        #expect(result.image.width > 160)          // grew on the right
        #expect(result.image.height == 100)         // nothing sticks out at the top or bottom
        #expect(result.offset == .zero)             // left edge unchanged
        let tip = helper.pixel(result.image, 155, 49)
        #expect(tip[0] > 200 && tip[1] < 120)       // the arrow is drawn in the new space
    }

    @Test func annotationsAreDrawnInThePadding() throws {
        let base = helper.solid(100, 100, .white)
        let options = BeautifyOptions(background: .graphite, padding: 0.2, cornerRadius: 0, shadow: false)
        let box = Annotation.rectangle(CGRect(x: -15, y: -15, width: 10, height: 10), color: .red, fill: .red, width: 2)
        let result = try #require(ImageComposer.compose(base: base, crop: nil, annotations: [box], beautify: options))
        #expect(result.offset == CGPoint(x: 20, y: 20))
        let inPadding = helper.pixel(result.image, 10, result.image.height - 1 - 10)
        #expect(inPadding[0] > 200 && inPadding[1] < 120)
    }

    @Test func transparentBackgroundLeavesClearPadding() throws {
        let base = helper.solid(100, 100, .white)
        let options = BeautifyOptions(background: .transparent, padding: 0.1, cornerRadius: 0, shadow: false)
        let out = try #require(ImageComposer.compose(base: base, annotations: [], beautify: options))
        #expect(out.width == 120)
        #expect(helper.pixel(out, 2, 2)[3] == 0)
        #expect(helper.pixel(out, 60, 60) == [255, 255, 255, 255])
    }

    @Test func hitTestingFollowsTheShape() {
        let outline = Annotation.rectangle(CGRect(x: 0, y: 0, width: 100, height: 100), color: .red, width: 4)
        #expect(outline.hitTest(CGPoint(x: 0, y: 50), tolerance: 3))
        #expect(!outline.hitTest(CGPoint(x: 50, y: 50), tolerance: 3)) // empty middle is not the shape
        var filled = outline
        filled.fill = .yellow
        #expect(filled.hitTest(CGPoint(x: 50, y: 50), tolerance: 3))
        let line = Annotation.line(from: .zero, to: CGPoint(x: 100, y: 100), color: .red, width: 4)
        #expect(line.hitTest(CGPoint(x: 51, y: 49), tolerance: 3))
        #expect(!line.hitTest(CGPoint(x: 80, y: 20), tolerance: 3))
    }

    @Test func handlesReshapeAndMovingKeepsTheShape() {
        let box = Annotation.rectangle(CGRect(x: 10, y: 10, width: 50, height: 30), color: .red, width: 4)
        let resized = box.movingHandle(2, to: CGPoint(x: 100, y: 80)) // top-right corner
        #expect(resized.box == CGRect(x: 10, y: 10, width: 90, height: 70))
        let moved = box.moved(by: CGVector(dx: 5, dy: -5))
        #expect(moved.box == CGRect(x: 15, y: 5, width: 50, height: 30))
        let arrow = Annotation.arrow(from: .zero, to: CGPoint(x: 10, y: 0), color: .red, width: 2)
        #expect(arrow.movingHandle(1, to: CGPoint(x: 30, y: 30)).end == CGPoint(x: 30, y: 30))
    }
}
