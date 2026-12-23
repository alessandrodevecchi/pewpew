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

    /// The joined column of the stitched image must be exactly the page rows from `from`
    /// to `to`.
    func expectPage(_ s: ScrollStitcher, from: Int, to: Int) {
        var image = s.image()!
        if let x = s.area?.x, x.count < image.width {
            image = image.cropping(to: CGRect(x: x.lowerBound, y: 0, width: x.count, height: image.height))!
        }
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

    /// Random "text" that never moves, as in a sidebar or a header.
    static func still(_ w: Int, _ h: Int, seed: UInt32) -> CGImage {
        var pixels = [UInt32](repeating: 0xFF30_2040, count: w * h)
        var s = seed
        for i in 0..<(w * h) {
            s = s &* 1_664_525 &+ 1_013_904_223
            if (s >> 16) % 4 == 0 { pixels[i] = 0xFF00_0000 | (s >> 8) }
        }
        let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    /// Draws images stacked from the top, each at its x.
    func compose(_ w: Int, _ h: Int, _ parts: [(image: CGImage, x: Int, y: Int)]) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for p in parts {
            ctx.draw(p.image, in: CGRect(x: p.x, y: h - p.y - p.image.height, width: p.image.width, height: p.image.height))
        }
        return ctx.makeImage()!
    }

    @Test func aStillColumnBesideTheScrollingOneIsLeftOut() {
        let side = Self.still(100, Self.frameHeight, seed: 7)
        let w = 100 + Self.width
        func shot(_ y: Int) -> CGImage { compose(w, Self.frameHeight, [(side, 0, 0), (frame(at: y), 100, 0)]) }
        var s = ScrollStitcher()
        _ = s.add(shot(0))
        #expect(s.add(shot(0)) == .same)
        #expect(s.add(shot(120)) == .added(120))
        #expect(s.add(shot(260)) == .added(140))
        #expect(s.area?.x == 100..<w)
        expectPage(s, from: 0, to: 260 + Self.frameHeight)
    }

    @Test func theStillPartsKeepTheFirstFrame() {
        // A sidebar and a header stay as the first frame showed them; the column scrolls up
        // and down past them, with transparent space under and over the sidebar.
        let side = Self.still(100, Self.frameHeight - 40, seed: 7), header = Self.still(100 + Self.width, 40, seed: 3)
        let w = 100 + Self.width, h = Self.frameHeight
        func shot(_ y: Int) -> CGImage { compose(w, h, [(side, 0, 40), (frame(at: y), 100, 0), (header, 0, 0)]) }
        var s = ScrollStitcher()
        for y in [500, 500, 380, 300, 450, 580, 700] { _ = s.add(shot(y)) }
        #expect(s.area == .init(x: 100..<w, y: 40..<h))
        let body = (700 + h) - (300 + 40)
        let expected = compose(w, 40 + body, [
            (header, 0, 0),
            (frame(at: 300 + 40, body), 100, 40),
            (side, 0, 40 + (500 - 300)),
        ])
        let image = s.image()!
        #expect(image.width == w)
        #expect(image.height == expected.height)
        #expect(bytes(image) == bytes(expected))
        // Transparent under the sidebar, below where the first frame ended.
        let px = bytes(image), bottomLeft = ((image.height - 1) * w) * 4
        #expect(px[bottomLeft + 3] == 0)
    }

    @Test func twoTextColumnsJoinTheOneThatScrolls() {
        // Like a channel next to a thread: both hold text, the user scrolls one of them.
        let other = frame(at: 1500)
        let w = 2 * Self.width + 1
        let divider = Self.still(1, Self.frameHeight, seed: 9)
        for scrollLeft in [true, false] {
            func shot(_ y: Int) -> CGImage {
                scrollLeft
                    ? compose(w, Self.frameHeight, [(frame(at: y), 0, 0), (divider, Self.width, 0), (other, Self.width + 1, 0)])
                    : compose(w, Self.frameHeight, [(other, 0, 0), (divider, Self.width, 0), (frame(at: y), Self.width + 1, 0)])
            }
            var s = ScrollStitcher()
            for y in [0, 0, 60, 150, 260, 300] { _ = s.add(shot(y)) }
            #expect(s.area?.x == (scrollLeft ? 0..<Self.width : (Self.width + 1)..<w))
            expectPage(s, from: 0, to: 300 + Self.frameHeight)
        }
    }

    /// Two text columns with a divider; the right one shows the page from row 1500 down.
    func columns(_ left: Int, _ right: Int) -> CGImage {
        compose(2 * Self.width + 1, Self.frameHeight, [
            (frame(at: left), 0, 0), (Self.still(1, Self.frameHeight, seed: 9), Self.width, 0), (frame(at: right), Self.width + 1, 0),
        ])
    }

    /// The image is one column joined exactly, whichever was followed.
    func expectOneColumn(_ s: ScrollStitcher, left: (Int, Int), right: (Int, Int)) {
        if s.area?.x == 0..<Self.width {
            expectPage(s, from: left.0, to: left.1 + Self.frameHeight)
        } else {
            #expect(s.area?.x == (Self.width + 1)..<(2 * Self.width + 1))
            expectPage(s, from: right.0, to: right.1 + Self.frameHeight)
        }
    }

    @Test func bothColumnsScrollingAtOnceFollowsOne() {
        // Opposite directions, different amounts, from the first move on.
        var s = ScrollStitcher()
        for (l, r) in [(0, 2100), (60, 2060), (130, 2000), (200, 1950), (260, 1900)] { _ = s.add(columns(l, r)) }
        expectOneColumn(s, left: (0, 260), right: (1900, 2100))
    }

    @Test func theOtherColumnScrollingLaterIsIgnored() {
        var s = ScrollStitcher()
        // The right column scrolls up, then the left one starts scrolling down and back up.
        for (l, r) in [(0, 2100), (0, 2040), (50, 1980), (120, 1900), (40, 1850)] { _ = s.add(columns(l, r)) }
        #expect(s.area?.x == (Self.width + 1)..<(2 * Self.width + 1))
        expectPage(s, from: 1850, to: 2100 + Self.frameHeight)
    }

    @Test func anotherColumnScrollingIsReported() {
        var s = ScrollStitcher()
        // The right column scrolls; the left one holds still for a while, then scrolls too.
        var r = 2100
        for _ in 0..<10 {
            _ = s.add(columns(0, r))
            r -= 20
        }
        #expect(!s.otherColumnMoved)
        for l in stride(from: 30, through: 300, by: 30) {
            _ = s.add(columns(l, r))
            r -= 20
        }
        #expect(s.otherColumnMoved)
        expectPage(s, from: r + 20, to: 2100 + Self.frameHeight)
    }

    @Test func aStillHeaderAndFooterAppearOnce() {
        let header = Self.still(Self.width, 40, seed: 3), footer = Self.still(Self.width, 50, seed: 5)
        let h = Self.frameHeight
        func shot(_ y: Int) -> CGImage { compose(Self.width, h, [(frame(at: y), 0, 0), (header, 0, 0), (footer, 0, h - 50)]) }
        var s = ScrollStitcher()
        for y in [0, 90, 200, 330] { _ = s.add(shot(y)) }
        #expect(s.area?.y == 40..<(h - 50))
        #expect(s.area?.x == 0..<Self.width)
        let expected = compose(Self.width, 40 + (330 + h - 50 - 40) + 50, [
            (header, 0, 0), (frame(at: 40, 330 + h - 50 - 40), 0, 40), (footer, 0, 40 + 330 + h - 90),
        ])
        let image = s.image()!
        #expect(image.height == expected.height)
        #expect(bytes(image) == bytes(expected))
    }

    /// A plain image in the page's background or another color.
    func plain(_ w: Int, _ h: Int, _ color: CGColor = CGColor(red: 240 / 255, green: 240 / 255, blue: 240 / 255, alpha: 1)) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    @Test func theBounceAtTheTopOfThePageIsLeftOut() {
        let h = Self.frameHeight
        // Scrolled past the top: empty space above the first row, then back.
        func bounce(_ k: Int) -> CGImage { compose(Self.width, h, [(plain(Self.width, k), 0, 0), (frame(at: 0, h - k), 0, k)]) }
        var s = ScrollStitcher()
        for y in [400, 250, 100, 0] { _ = s.add(frame(at: y)) }
        for k in [60, 90, 30] { _ = s.add(bounce(k)) }
        _ = s.add(frame(at: 0))
        expectPage(s, from: 0, to: 400 + h)
    }

    @Test func theLineUnderAStillHeaderIsNotRepeatedScrollingUp() {
        let h = Self.frameHeight
        let header = Self.still(Self.width, 40, seed: 3), line = plain(Self.width, 2, CGColor(gray: 0.8, alpha: 1))
        func shot(_ y: Int) -> CGImage { compose(Self.width, h, [(frame(at: y), 0, 0), (header, 0, 0), (line, 0, 40)]) }
        var s = ScrollStitcher()
        for y in [600, 500, 380, 260] { _ = s.add(shot(y)) }
        #expect(s.area?.y == 42..<h)
        let expected = compose(Self.width, 42 + (600 + h) - (260 + 42), [
            (header, 0, 0), (line, 0, 40), (frame(at: 260 + 42, (600 + h) - (260 + 42)), 0, 42),
        ])
        let image = s.image()!
        #expect(image.height == expected.height)
        #expect(bytes(image) == bytes(expected))
    }

    @Test func aBorderDrawnOverTheContentIsNotRepeated() {
        // Like a chat thread: a line under the header drawn over the content, which shows
        // through where the line stops.
        let h = Self.frameHeight
        let header = Self.still(Self.width, 40, seed: 3), line = plain(Self.width - 60, 1, CGColor(gray: 0.85, alpha: 1))
        func shot(_ y: Int) -> CGImage { compose(Self.width, h, [(frame(at: y), 0, 0), (header, 0, 0), (line, 0, 40)]) }
        var s = ScrollStitcher()
        for y in [600, 520, 430, 350, 260, 180] { _ = s.add(shot(y)) }
        let image = s.image()!
        // Below the header, the page with nothing repeated. The line goes with the content
        // under it, and the row under the line in the last frame stays out.
        #expect(s.area == .init(x: 0..<Self.width, y: 40..<h))
        #expect(image.height == 40 + (600 + h) - (180 + 41))
        let body = image.cropping(to: CGRect(x: 0, y: 40, width: Self.width, height: image.height - 40))!
        #expect(bytes(body) == bytes(frame(at: 180 + 41, body.height)))
    }

    @Test func aWideSidebarWithAFewChangingRowsIsNotFollowed() {
        // A sidebar wider than the column, where a few rows change from frame to frame,
        // such as a highlight: they can line up at a small offset by chance.
        let sw = 300, w = sw + Self.width, h = Self.frameHeight
        let sidebar = Self.still(sw, h, seed: 7), mark = Self.still(sw, 12, seed: 11)
        func shot(_ n: Int, _ y: Int) -> CGImage {
            compose(w, h, [(sidebar, 0, 0), (mark, 0, 100 + 4 * (n % 2)), (frame(at: y), sw, 0)])
        }
        var s = ScrollStitcher()
        var y = 900
        for n in 0..<4 { _ = s.add(shot(n, y)) }
        for n in 4..<16 {
            y -= 40
            _ = s.add(shot(n, y))
        }
        #expect(s.area?.x == sw..<w)
        expectPage(s, from: y, to: 900 + h)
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
