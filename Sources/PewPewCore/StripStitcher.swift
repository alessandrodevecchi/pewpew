import CoreGraphics

/// Joins frames whose whole width scrolls together. `ScrollStitcher` finds that part of
/// the area and hands it the frames cropped to it.
///
/// Each frame shows the same area after some scrolling. The stitcher finds how many pixel
/// rows the content moved since the last frame it matched, and keeps the rows it has not
/// seen yet. Rows are compared by hash: scrolled content draws the same pixels, while the
/// rows a hover highlight or a scrollbar changes simply do not match. A frame matches when
/// most of its rows agree with the last frame at one offset.
struct StripStitcher {
    typealias Step = ScrollStitcher.Step

    let maxHeight: Int
    /// Document rows covered so far: row 0 is the top of the first frame.
    private(set) var top = 0
    private(set) var bottom = 0
    var height: Int { bottom - top }

    private var pieces: [(y: Int, image: CGImage)] = []
    /// Plain rows at each end, beyond the first frame. Scrolling past the end of a page
    /// bounces and shows empty space there; 48 rows or more are left out of the image,
    /// fewer are a gap between lines and stay.
    private var plainAbove = 0
    private var plainBelow = 0
    private var last: Rows?
    private var lastY = 0
    private var moved = false
    private var size = (width: 0, height: 0)
    private var space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    init(maxHeight: Int) {
        self.maxHeight = maxHeight
    }

    mutating func add(_ frame: CGImage) -> Step {
        guard let last else {
            guard let rows = Rows(frame) else { return .lost }
            size = (frame.width, frame.height)
            space = frame.colorSpace ?? space
            pieces = [(0, frame)]
            self.last = rows
            bottom = frame.height
            return .first
        }
        guard frame.width == size.width, frame.height == size.height else { return .lost }
        guard height < maxHeight else { return .full }
        guard let rows = Rows(frame) else { return .lost }
        guard let dy = Self.offset(from: last, to: rows) else {
            // Before any scrolling the first frame may have caught the screen changing,
            // such as a window still appearing: start again from this frame.
            if !moved {
                pieces = [(0, frame)]
                self.last = rows
                return .first
            }
            return .lost
        }
        self.last = rows
        if dy == 0 { return .same }
        moved = true
        let y = lastY + dy
        lastY = y
        var added = 0
        let h = size.height
        if y + h > bottom {
            let count = min(y + h - bottom, maxHeight - height)
            if count > 0, let strip = Self.copy(frame, rows: (bottom - y)..<(bottom - y + count), space: space) {
                pieces.append((bottom, strip))
                bottom += count
                added += count
                let plain = rows.plain[(bottom - count - y)..<(bottom - y)]
                let trailing = plain.reversed().prefix { $0 }.count
                plainBelow = trailing == count ? plainBelow + count : trailing
            }
        }
        if y < top {
            let count = min(top - y, maxHeight - height)
            if count > 0, let strip = Self.copy(frame, rows: (top - y - count)..<(top - y), space: space) {
                pieces.append((top - count, strip))
                top -= count
                added += count
                let plain = rows.plain[(top - y)..<(top - y + count)]
                let leading = plain.prefix { $0 }.count
                plainAbove = leading == count ? plainAbove + count : leading
            }
        }
        return added == 0 && height >= maxHeight ? .full : .added(added)
    }

    /// The document row at the top of `image()`.
    var shownTop: Int { top + (plainAbove >= 48 ? plainAbove : 0) }

    /// The joined image, top to bottom.
    func image() -> CGImage? {
        let above = plainAbove >= 48 ? plainAbove : 0, below = plainBelow >= 48 ? plainBelow : 0
        let shown = height - above - below
        guard shown > 0, let ctx = CGContext(
            data: nil, width: size.width, height: shown, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for piece in pieces {
            // Document rows go down; Core Graphics goes up from the bottom.
            let rect = CGRect(x: 0, y: bottom - below - piece.y - piece.image.height, width: size.width, height: piece.image.height)
            ctx.draw(piece.image, in: rect)
        }
        return ctx.makeImage()
    }

    /// A copy of some rows, so the strip does not keep the whole frame in memory.
    static func copy(_ frame: CGImage, rows: Range<Int>, space: CGColorSpace) -> CGImage? {
        guard let crop = frame.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: frame.width, height: rows.count)),
              let ctx = CGContext(
                data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        return ctx.makeImage()
    }

    // MARK: Matching

    /// One hash per pixel row. Rows of a single color (gaps between lines of text) match
    /// anywhere, so they neither vote nor count when checking an offset.
    struct Rows {
        var hashes: [UInt64]
        var plain: [Bool]

        init?(_ image: CGImage) {
            let w = image.width, h = image.height
            guard w > 0, h > 0, let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let data = ctx.data else { return nil }
            let pixels = data.bindMemory(to: UInt32.self, capacity: w * h)
            // Overlay scrollbars appear at the right edge while scrolling: leave them out.
            let used = w - min(32, w / 8)
            hashes = []
            plain = []
            hashes.reserveCapacity(h)
            plain.reserveCapacity(h)
            // The bitmap's first row in memory is the top of the image.
            for row in 0..<h {
                let start = pixels + row * w
                var hash: UInt64 = 0xcbf2_9ce4_8422_2325
                var same = true
                let first = start[0]
                for x in 0..<used {
                    let p = start[x]
                    hash = (hash ^ UInt64(p)) &* 0x100_0000_01b3
                    same = same && p == first
                }
                hashes.append(hash)
                plain.append(same)
            }
        }
    }

    /// How many rows the content moved from `a` to `b`: row `j` of `b` shows row `j + dy`
    /// of `a`. Positive when scrolling down.
    static func offset(from a: Rows, to b: Rows) -> Int? {
        if score(a, b, 0) ?? 0 >= 0.9 { return 0 }
        var index: [UInt64: [Int]] = [:]
        for (i, hash) in a.hashes.enumerated() where !a.plain[i] {
            index[hash, default: []].append(i)
        }
        // Rows that appear once or twice vote for an offset; repeated rows say little.
        var votes: [Int: Int] = [:]
        for (j, hash) in b.hashes.enumerated() where !b.plain[j] {
            guard let list = index[hash], list.count <= 2 else { continue }
            for i in list { votes[i - j, default: 0] += 1 }
        }
        let candidates = votes.filter { $0.value >= 3 }.sorted { $0.value > $1.value }.prefix(5)
        var best: (dy: Int, score: Double)?
        for (dy, _) in candidates {
            guard let s = score(a, b, dy), s >= 0.5 else { continue }
            if best == nil || s > best!.score { best = (dy, s) }
        }
        return best?.dy
    }

    /// The share of `b`'s overlapping rows with content that equal `a` at offset `dy`.
    static func score(_ a: Rows, _ b: Rows, _ dy: Int) -> Double? {
        let h = b.hashes.count
        var counted = 0, matched = 0
        for j in max(0, -dy)..<min(h, h - dy) where !b.plain[j] {
            counted += 1
            if a.hashes[j + dy] == b.hashes[j] { matched += 1 }
        }
        return counted >= 8 ? Double(matched) / Double(counted) : nil
    }
}
