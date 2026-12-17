import CoreGraphics
import Foundation
import Testing
@testable import PewPewCore

@Suite struct ComposerTests {
    /// A solid image of the given color.
    func solid(_ w: Int, _ h: Int, _ color: RGBA) -> CGImage {
        let ctx = ImageComposer.makeContext(width: w, height: h)!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// RGBA bytes of the pixel at (x, y), y counted from the top row.
    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return bytes
    }

    @Test func rectFromDragIsNormalized() {
        let r = Annotation.rect(from: CGPoint(x: 50, y: 10), to: CGPoint(x: 10, y: 40))
        #expect(r == CGRect(x: 10, y: 10, width: 40, height: 30))
    }

    @Test func arrowHeadPointsBackFromTip() {
        let (l, r) = Annotation.arrowHead(tail: CGPoint(x: 0, y: 0), tip: CGPoint(x: 100, y: 0), length: 20)
        #expect(l.x < 100 && r.x < 100)
        #expect(abs(l.y + r.y) < 0.001) // symmetric around the shaft
    }

    @Test func frameWrapsTheCaptureAndShiftsTheOffset() {
        let previous = ImageComposer.frameRenderer
        defer { ImageComposer.frameRenderer = previous }
        // A fake frame: 10 px wider and 30 px taller, the image 4 px from the left and 20 px from the bottom.
        ImageComposer.frameRenderer = { image, _, _ in
            let ctx = ImageComposer.makeContext(width: image.width + 10, height: image.height + 30)!
            ctx.setFillColor(RGBA(0, 0, 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: image.width + 10, height: image.height + 30))
            ctx.draw(image, in: CGRect(x: 4, y: 20, width: image.width, height: image.height))
            return Composition(image: ctx.makeImage()!, offset: CGPoint(x: 4, y: 20))
        }
        let base = solid(20, 10, RGBA(1, 0, 0))
        let out = ImageComposer.compose(base: base, crop: nil, annotations: [], beautify: BeautifyOptions(frame: .handheld))!
        #expect(out.image.width == 30 && out.image.height == 40)
        #expect(out.offset == CGPoint(x: 4, y: 20))
        #expect(pixel(out.image, 5, 40 - 21) == [255, 0, 0, 255]) // inside the image
        #expect(pixel(out.image, 1, 1) == [0, 0, 255, 255]) // the frame
    }

    @Test func noAnnotationsAndPlainBeautifyReturnsInput() {
        let base = solid(10, 10, .white)
        let out = ImageComposer.compose(base: base, annotations: [], beautify: .plain)
        #expect(out === base)
    }

    @Test func rectangleIsDrawnOnTheImage() throws {
        let base = solid(100, 100, .white)
        let out = try #require(ImageComposer.compose(
            base: base,
            annotations: [.rectangle(CGRect(x: 10, y: 10, width: 80, height: 80), color: .red, width: 6)],
            beautify: .plain))
        let edge = pixel(out, 50, 10) // top edge of the rectangle (y from top)
        #expect(edge[0] > 200 && edge[1] < 120)
        let center = pixel(out, 50, 50)
        #expect(center == [255, 255, 255, 255])
    }

    @Test func beautifyAddsPaddingBackgroundAndRoundedCorners() throws {
        let base = solid(200, 100, .white)
        let options = BeautifyOptions(background: .graphite, padding: 0.1, cornerRadius: 20, shadow: false)
        let out = try #require(ImageComposer.compose(base: base, annotations: [], beautify: options))
        #expect(out.width == 220 && out.height == 120) // 10% of the shorter side on each edge
        let corner = pixel(out, 10, 10) // the capture's own corner, cut by the radius
        #expect(corner[0] < 120) // background shows through
        let inside = pixel(out, 110, 60)
        #expect(inside == [255, 255, 255, 255])
    }

    @Test func pixelateChangesOnlyTheRegion() throws {
        // Left half black, right half white: pixelating across the border mixes them.
        let ctx = ImageComposer.makeContext(width: 64, height: 64)!
        ctx.setFillColor(RGBA.white.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        ctx.setFillColor(RGBA.black.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 64))
        let base = ctx.makeImage()!
        let out = try #require(ImageComposer.compose(
            base: base, annotations: [.pixelate(CGRect(x: 20, y: 0, width: 32, height: 32))], beautify: .plain))
        #expect(pixel(out, 5, 5) == [0, 0, 0, 255])        // outside, top-left: untouched black
        #expect(pixel(out, 60, 5) == [255, 255, 255, 255]) // outside, top-right: untouched white
        let mixed = pixel(out, 30, 50) // inside, on the black/white border: a gray block
        #expect(mixed[0] > 20 && mixed[0] < 235)
    }

    @Test func pngRoundTripKeepsSizeAndDPI() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageComposer.writePNG(solid(30, 20, .red), to: url, dpi: 144)
        let loaded = try #require(ImageComposer.loadImage(url))
        #expect(loaded.width == 30 && loaded.height == 20)
        #expect(ImageComposer.dpi(of: url) == 144)
    }
}
