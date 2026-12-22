import CoreGraphics
import Foundation
import Testing
@testable import PewPewCore

@Suite struct BoardTests {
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

    let red: [UInt8] = [255, 0, 0, 255], blue: [UInt8] = [0, 0, 255, 255], clear: [UInt8] = [0, 0, 0, 0]

    @Test func oneImageMatchesTheSingleCapturePath() {
        let base = solid(20, 10, RGBA(1, 0, 0))
        var layer = ImageLayer(image: base)
        layer.crop = CGRect(x: 2, y: 2, width: 10, height: 6)
        let options = BeautifyOptions(background: .white, padding: 0.2, cornerRadius: 2)
        let board = ImageComposer.compose(layers: [layer], annotations: [], beautify: options)!
        let single = ImageComposer.compose(base: base, crop: layer.crop, annotations: [], beautify: options)!
        #expect(board.image.width == single.image.width && board.image.height == single.image.height)
        #expect(board.offset == single.offset)
    }

    @Test func imagesSitWhereTheyArePlacedWithTransparentGaps() {
        let top = ImageLayer(image: solid(20, 10, RGBA(1, 0, 0)))
        let below = ImageLayer(image: solid(10, 10, RGBA(0, 0, 1)), origin: CGPoint(x: 0, y: -15))
        let out = ImageComposer.compose(layers: [top, below], annotations: [], beautify: .plain)!
        #expect(out.image.width == 20 && out.image.height == 25)
        #expect(out.offset == CGPoint(x: 0, y: 15))
        #expect(pixel(out.image, 5, 2) == red)
        #expect(pixel(out.image, 5, 20) == blue)
        #expect(pixel(out.image, 5, 12) == clear) // the gap
        #expect(pixel(out.image, 15, 20) == clear) // beside the narrower image
    }

    @Test func theBackgroundFillsTheGaps() {
        let a = ImageLayer(image: solid(10, 10, RGBA(1, 0, 0)))
        let b = ImageLayer(image: solid(10, 10, RGBA(0, 0, 1)), origin: CGPoint(x: 20, y: 0))
        let out = ImageComposer.compose(layers: [a, b], annotations: [], beautify: BeautifyOptions(background: .black, padding: 0.1, shadow: false))!
        #expect(out.image.width == 32 && out.image.height == 12)
        #expect(pixel(out.image, 16, 6)[3] == 255) // gap painted
        #expect(pixel(out.image, 16, 6) != red && pixel(out.image, 16, 6) != blue)
    }

    @Test func laterImagesCoverEarlierOnes() {
        let a = ImageLayer(image: solid(10, 10, RGBA(1, 0, 0)))
        let b = ImageLayer(image: solid(10, 10, RGBA(0, 0, 1)), origin: CGPoint(x: 5, y: 0))
        let out = ImageComposer.compose(layers: [a, b], annotations: [], beautify: .plain)!
        #expect(pixel(out.image, 7, 5) == blue)
        let swapped = ImageComposer.compose(layers: [b, a], annotations: [], beautify: .plain)!
        #expect(pixel(swapped.image, 7, 5) == red)
    }

    @Test func everyImageGetsRoundedCorners() {
        let a = ImageLayer(image: solid(20, 20, RGBA(1, 0, 0)))
        let b = ImageLayer(image: solid(20, 20, RGBA(0, 0, 1)), origin: CGPoint(x: 30, y: 0))
        let out = ImageComposer.compose(layers: [a, b], annotations: [], beautify: BeautifyOptions(cornerRadius: 6))!
        #expect(pixel(out.image, 0, 0) == clear)
        #expect(pixel(out.image, 30, 0) == clear)
        #expect(pixel(out.image, 10, 10) == red)
        #expect(pixel(out.image, 40, 10) == blue)
    }

    @Test func croppingKeepsTheVisiblePixelsInPlace() {
        var layer = ImageLayer(image: solid(20, 20, RGBA(1, 0, 0)), origin: CGPoint(x: 100, y: 50))
        layer.setCrop(board: CGRect(x: 105, y: 52, width: 10, height: 8))
        #expect(layer.crop == CGRect(x: 5, y: 2, width: 10, height: 8))
        #expect(layer.frame == CGRect(x: 105, y: 52, width: 10, height: 8))
        layer.setCrop(board: CGRect(x: 90, y: 40, width: 100, height: 100))
        #expect(layer.crop == CGRect(x: 0, y: 0, width: 20, height: 20)) // kept inside the image
    }

    @Test func annotationsFollowTheBoardOrigin() {
        let a = ImageLayer(image: solid(10, 10, RGBA(1, 1, 1)), origin: CGPoint(x: -30, y: 0))
        let b = ImageLayer(image: solid(10, 10, RGBA(1, 1, 1)))
        let mark = Annotation.rectangle(CGRect(x: 2, y: 2, width: 6, height: 6), color: RGBA(0, 0, 1), fill: RGBA(0, 0, 1), width: 1)
        let out = ImageComposer.compose(layers: [a, b], annotations: [mark], beautify: .plain)!
        #expect(out.offset == CGPoint(x: 30, y: 0))
        #expect(pixel(out.image, 35, 5) == blue) // on the second image
        #expect(pixel(out.image, 5, 5) == [255, 255, 255, 255])
    }

    @Test func aScaledImageTakesItsBoardSize() {
        let a = ImageLayer(image: solid(20, 20, RGBA(1, 0, 0)))
        let b = ImageLayer(image: solid(10, 5, RGBA(0, 0, 1)), origin: CGPoint(x: 0, y: -10), scale: 2)
        let out = ImageComposer.compose(layers: [a, b], annotations: [], beautify: .plain)!
        #expect(out.image.width == 20 && out.image.height == 30)
        #expect(pixel(out.image, 18, 25) == blue)
    }
}
