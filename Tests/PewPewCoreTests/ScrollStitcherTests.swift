import CoreGraphics
import Testing
@testable import PewPewCore

@Suite struct ScrollStitcherTests {
    static let width = 240, frameHeight = 300

    /// A tall page like a chat: lines of "text" (random blocks) with blank gaps between them.
    static let page: CGImage = {
        let w = width, h = 3000
        var pixels = [UInt32](repeating: 0xFFF0_F0F0, count: w * h)
        var seed: UInt32 = 12345
        func next() -> UInt32 { seed = seed &* 1_664_525 &+ 1_013_904_223; return seed }
        var y = 0
        while y < h {
            let lineHeight = 10 + Int(next() % 8)
            for row in y..<min(h, y + lineHeight) {
                for x in 4..<(w - 40) where next() % 3 == 0 {
                    pixels[row * w + x] = 0xFF00_0000 | (next() & 0x00FF_FFFF)
                }
            }
            y += lineHeight + 4 + Int(next() % 10)
        }
        let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }()

    /// The screen area when the page is scrolled to `y`.
    func frame(at y: Int, _ height: Int = frameHeight) -> CGImage {
        Self.page.cropping(to: CGRect(x: 0, y: y, width: Self.width, height: height))!
    }

    func bytes(_ image: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = CGContext(data: &out, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return out
    }

    func stitch(_ positions: [Int]) -> (ScrollStitcher, [ScrollStitcher.Step]) {
        var s = ScrollStitcher()
        let steps = positions.map { s.add(frame(at: $0)) }
        return (s, steps)
    }

    /// The stitched image must be exactly the page rows from `from` to `to`.
    func expectPage(_ s: ScrollStitcher, from: Int, to: Int) {
        let image = s.image()!
        #expect(image.height == to - from)
        #expect(bytes(image) == bytes(frame(at: from, to - from)))
    }

    @Test func scrollingDownJoinsThePage() {
        let positions = [0, 1, 40, 41, 120, 380, 650, 651, 900, 1180]
        let (s, steps) = stitch(positions)
        #expect(steps.first == .first)
        #expect(steps.dropFirst().allSatisfy { if case .added = $0 { true } else { false } })
        expectPage(s, from: 0, to: 1180 + Self.frameHeight)
    }

    @Test func scrollingUpJoinsThePage() {
        let (s, _) = stitch([2000, 1900, 1700, 1450, 1449, 1200])
        expectPage(s, from: 1200, to: 2000 + Self.frameHeight)
        #expect(s.top == -800)
    }

    @Test func goingBackAddsNothing() {
        let (s, steps) = stitch([0, 200, 400, 250, 100, 300, 550])
        #expect(steps[3] == .added(0) && steps[4] == .added(0))
        expectPage(s, from: 0, to: 550 + Self.frameHeight)
    }

    @Test func anUnchangedFrameIsSame() {
        let (_, steps) = stitch([500, 500])
        #expect(steps == [.first, .same])
    }

    @Test func aJumpWithoutOverlapIsLostUntilAFrameMatchesAgain() {
        let (s, steps) = stitch([0, 200, 900, 450, 700])
        #expect(steps[2] == .lost)
        #expect(steps[3] == .added(250) && steps[4] == .added(250))
        expectPage(s, from: 0, to: 700 + Self.frameHeight)
    }

    @Test func aFirstFrameThatNeverMatchesIsReplaced() {
        var s = ScrollStitcher()
        // The first frame caught something else on screen, before any scrolling.
        _ = s.add(frame(at: 2400))
        #expect(s.add(frame(at: 0)) == .first)
        #expect(s.add(frame(at: 100)) == .added(100))
        expectPage(s, from: 0, to: 100 + Self.frameHeight)
    }

    @Test func aHoverHighlightDoesNotBreakTheMatch() {
        var s = ScrollStitcher()
        _ = s.add(frame(at: 0))
        // The message under the pointer gets a tinted background in the next frame.
        let next = frame(at: 90)
        let ctx = CGContext(data: nil, width: next.width, height: next.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(next, in: CGRect(x: 0, y: 0, width: next.width, height: next.height))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 0.1))
        ctx.fill(CGRect(x: 0, y: 100, width: next.width, height: 60))
        #expect(s.add(ctx.makeImage()!) == .added(90))
    }

    @Test func stopsAtTheMaximumHeight() {
        var s = ScrollStitcher(maxHeight: 500)
        _ = s.add(frame(at: 0))
        #expect(s.add(frame(at: 150)) == .added(150))
        #expect(s.add(frame(at: 300)) == .added(50))
        #expect(s.add(frame(at: 450)) == .full)
        #expect(s.height == 500)
    }
}
