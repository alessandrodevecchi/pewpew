import CoreGraphics

/// Joins the frames of a scrolling area into one tall image.
///
/// The area may hold more than the part that scrolls: a sidebar or a second column next
/// to it, a header above it, a message field below it. Until the content first moves, the
/// stitcher only keeps the latest frame. At the first move it compares the two frames in
/// vertical bands to find the columns that moved, then the rows at the top and bottom of
/// those columns that stayed still. From then on it joins only the moving part, and the
/// image is that part with the still header and footer once, above and below it.
public struct ScrollStitcher {
    public enum Step: Equatable {
        /// The first frame, or a new first frame before anything scrolled.
        case first
        /// The content has not moved.
        case same
        /// The content moved and this many new rows were added.
        case added(Int)
        /// No offset matches the last frame, usually because it scrolled too far at once.
        /// The next frames are compared with the last frame that matched.
        case lost
        /// The image reached `maxHeight`; later frames are ignored.
        case full
    }

    /// The part of the frame that scrolls, in pixels from the top left, and the still
    /// rows above and below it.
    public struct Area: Equatable {
        public var x: Range<Int>
        public var y: Range<Int>
    }

    public let maxHeight: Int
    public private(set) var area: Area?
    #if DEBUG
    nonisolated(unsafe) public static var debugNote = ""
    #endif

    private var last: CGImage?
    private var lastPixels: Pixels?
    private var strip: StripStitcher
    private var header: CGImage?
    private var footer: CGImage?

    public init(maxHeight: Int = 30_000) {
        self.maxHeight = maxHeight
        strip = StripStitcher(maxHeight: maxHeight)
    }

    /// Height of the image so far, in pixels.
    public var height: Int {
        guard area != nil else { return last?.height ?? 0 }
        return (header?.height ?? 0) + strip.height + (footer?.height ?? 0)
    }

    public mutating func add(_ frame: CGImage) -> Step {
        if let area {
            guard frame.width == last?.width, frame.height == last?.height,
                  let part = frame.cropping(to: Self.rect(area)) else { return .lost }
            return strip.add(part)
        }
        guard let pixels = Pixels(frame) else { return .lost }
        guard let lastPixels, let last, frame.width == last.width, frame.height == last.height else {
            self.last = frame
            self.lastPixels = pixels
            return .first
        }
        switch Self.motion(from: lastPixels, to: pixels) {
        case .same:
            self.last = frame
            self.lastPixels = pixels
            return .same
        case nil:
            // Nothing scrolled yet, so this frame may show what the user meant to start
            // from, such as after a window finished appearing: start again from it.
            self.last = frame
            self.lastPixels = pixels
            return .first
        case .moved(let found):
            area = found
            let columns = CGRect(x: found.x.lowerBound, y: 0, width: found.x.count, height: frame.height)
            if found.y.lowerBound > 0 {
                header = StripStitcher.copy(last.cropping(to: columns)!, rows: 0..<found.y.lowerBound, space: Self.space(last))
            }
            if found.y.upperBound < frame.height {
                footer = StripStitcher.copy(last.cropping(to: columns)!, rows: found.y.upperBound..<frame.height, space: Self.space(last))
            }
            strip = StripStitcher(maxHeight: maxHeight - (header?.height ?? 0) - (footer?.height ?? 0))
            self.lastPixels = nil
            guard let before = last.cropping(to: Self.rect(found)), let after = frame.cropping(to: Self.rect(found)) else { return .lost }
            _ = strip.add(before)
            return strip.add(after)
        }
    }

    /// The joined image, top to bottom.
    public func image() -> CGImage? {
        guard area != nil else { return last }
        guard let body = strip.image() else { return nil }
        let parts = [header, body, footer].compactMap { $0 }
        let h = parts.reduce(0) { $0 + $1.height }
        guard let ctx = CGContext(data: nil, width: body.width, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: Self.space(body), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var top = 0
        for part in parts {
            ctx.draw(part, in: CGRect(x: 0, y: h - top - part.height, width: part.width, height: part.height))
            top += part.height
        }
        return ctx.makeImage()
    }

    private static func rect(_ area: Area) -> CGRect {
        CGRect(x: area.x.lowerBound, y: area.y.lowerBound, width: area.x.count, height: area.y.count)
    }

    private static func space(_ image: CGImage) -> CGColorSpace {
        image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
    }

    // MARK: Finding the part that scrolls

    struct Pixels {
        let width: Int, height: Int
        var data: [UInt32]

        init?(_ image: CGImage) {
            width = image.width
            height = image.height
            guard width > 0, height > 0 else { return nil }
            data = [UInt32](repeating: 0, count: width * height)
            let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
                guard let ctx = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: ScrollStitcher.space(image),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                // The bitmap's first row in memory is the top of the image.
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            guard drawn else { return nil }
        }

        subscript(x: Int, y: Int) -> UInt32 { data[y * width + x] }
    }

    /// One hash per row of each vertical band. A band whose row is a single color says
    /// nothing about movement, so that row neither votes nor counts.
    struct Bands {
        static let width = 32
        let count: Int, height: Int
        var hashes: [UInt64]
        var plain: [Bool]

        init(_ p: Pixels) {
            count = max(1, p.width / Self.width)
            height = p.height
            hashes = [UInt64](repeating: 0, count: count * p.height)
            plain = [Bool](repeating: true, count: count * p.height)
            for y in 0..<p.height {
                for b in 0..<count {
                    let x1 = b == count - 1 ? p.width : (b + 1) * Self.width
                    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
                    let first = p[b * Self.width, y]
                    var same = true
                    for x in (b * Self.width)..<x1 {
                        let v = p[x, y]
                        hash = (hash ^ UInt64(v)) &* 0x100_0000_01b3
                        same = same && v == first
                    }
                    hashes[y * count + b] = hash
                    plain[y * count + b] = same
                }
            }
        }

        /// Share of band `b`'s rows with content that equal `other` at offset `dy`, or nil
        /// when too few rows have content. Rows that stayed where they were, such as a
        /// header, are left out: they say the band holds still parts, not that it is still.
        func score(_ other: Bands, band b: Int, dy: Int) -> Double? {
            var counted = 0, matched = 0
            for y in max(0, -dy)..<min(height, height - dy) where !plain[y * count + b] {
                let here = hashes[y * count + b]
                let moved = other.hashes[(y + dy) * count + b] == here
                if !moved && other.hashes[y * count + b] == here { continue }
                counted += 1
                if moved { matched += 1 }
            }
            return counted >= 8 ? Double(matched) / Double(counted) : nil
        }
    }

    enum Motion: Equatable {
        case same
        case moved(Area)
    }

    /// How the content changed from `a` to `b`: nothing, or which part moved. Row `y` of the
    /// moving part of `b` shows row `y + dy` of `a`.
    static func motion(from a: Pixels, to b: Pixels) -> Motion? {
        let ba = Bands(a), bb = Bands(b)
        var counted = 0, matched = 0
        for i in 0..<bb.hashes.count where !bb.plain[i] {
            counted += 1
            if ba.hashes[i] == bb.hashes[i] { matched += 1 }
        }
        if counted == 0 || Double(matched) / Double(counted) >= 0.9 { return .same }

        // Rows that appear once or twice in a band vote for an offset.
        var votes: [Int: Int] = [:]
        for band in 0..<ba.count {
            var index: [UInt64: [Int]] = [:]
            for y in 0..<ba.height where !ba.plain[y * ba.count + band] {
                index[ba.hashes[y * ba.count + band], default: []].append(y)
            }
            for y in 0..<bb.height where !bb.plain[y * bb.count + band] {
                guard let list = index[bb.hashes[y * bb.count + band]], list.count <= 2 else { continue }
                for i in list where i != y { votes[i - y, default: 0] += 1 }
            }
        }
        var best: (dy: Int, moving: [Bool], bands: Int, votes: Int)?
        for (dy, n) in votes.filter({ $0.value >= 3 }).sorted(by: { $0.value > $1.value }).prefix(5) {
            let moving = (0..<bb.count).map { (bb.score(ba, band: $0, dy: dy) ?? 0) >= 0.6 }
            let count = moving.filter { $0 }.count
            guard count > 0 else { continue }
            if best == nil || count > best!.bands || (count == best!.bands && n > best!.votes) {
                best = (dy, moving, count, n)
            }
        }
        guard let best else { return nil }
        return .moved(area(a, b, dy: best.dy, moving: best.moving))
    }

    /// The columns between the first and last moving band, adjusted to the pixel, and the
    /// still rows at their top and bottom.
    static func area(_ a: Pixels, _ b: Pixels, dy: Int, moving: [Bool]) -> Area {
        let w = a.width, h = a.height, bw = Bands.width
        let first = moving.firstIndex(of: true)!, last = moving.lastIndex(of: true)!
        var x0 = first * bw
        var x1 = last == moving.count - 1 ? w : (last + 1) * bw

        // First the rows of the moving bands that stayed where they were, at the top and
        // the bottom.
        func rowHash(_ p: Pixels, _ y: Int) -> (UInt64, Bool) {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            let first = p[x0, y]
            var same = true
            for x in x0..<x1 {
                let v = p[x, y]
                hash = (hash ^ UInt64(v)) &* 0x100_0000_01b3
                same = same && v == first
            }
            return (hash, same)
        }
        let ha = (0..<h).map { rowHash(a, $0).0 }
        let hb = (0..<h).map { rowHash(b, $0) }
        func stillRow(_ y: Int) -> Bool? {
            if hb[y].1 { return nil }
            let shifted = y + dy >= 0 && y + dy < h && ha[y + dy] == hb[y].0
            return ha[y] == hb[y].0 && !shifted
        }
        var top = 0, bottom = h
        // Plain rows could be either: they extend a still block but do not start one.
        var y = 0
        while y < h, stillRow(y) != false {
            if stillRow(y) == true { top = y + 1 }
            y += 1
        }
        y = h - 1
        while y >= 0, stillRow(y) != false {
            if stillRow(y) == true { bottom = y }
            y -= 1
        }
        // A "header" or "footer" that large is more likely content that did not change.
        if top > h * 2 / 5 { top = 0 }
        if h - bottom > h * 2 / 5 { bottom = h }
        if bottom - top < h / 5 { top = 0; bottom = h }
        // Then the columns, adjusted to the pixel, over the rows between the still parts.
        // Only rows with content that did not stay where they were: plain rows, like an
        // empty strip above the text, would make a moving column look still.
        let rows = (max(top, top - dy)..<max(max(top, top - dy), min(bottom, bottom - dy))).filter { stillRow($0) == false }
        // A column moved when most of it matches at the offset; still when it matches
        // only where it was. A plain column matches both and goes with the moving part.
        func shares(_ x: Int) -> (still: Double, moved: Double) {
            var still = 0, moved = 0
            for y in rows {
                let v = b[x, y]
                if v == a[x, y] { still += 1 }
                if v == a[x, y + dy] { moved += 1 }
            }
            return (Double(still) / Double(max(1, rows.count)), Double(moved) / Double(max(1, rows.count)))
        }
        func isMoving(_ x: Int) -> Bool { let s = shares(x); return s.moved >= 0.7 && s.moved >= s.still }
        // Shrink past every column that does not clearly move by `dy` (still, plain, or
        // moving by another amount), then grow back over plain and moving ones: a plain
        // margin goes with the moving part only when it touches it.
        func movesClearly(_ x: Int) -> Bool { let s = shares(x); return s.moved >= 0.7 && s.moved > s.still }
        while x1 - x0 > 1 && !movesClearly(x0) { x0 += 1 }
        while x1 - x0 > 1 && !movesClearly(x1 - 1) { x1 -= 1 }
        while x0 > 0 && isMoving(x0 - 1) { x0 -= 1 }
        while x1 < w && isMoving(x1) { x1 += 1 }
        #if DEBUG
        debugNote = "dy=\(dy) bands=\(moving.map { $0 ? "1" : "0" }.joined()) rows=\(rows.count) " +
            (x1..<min(w, x1 + 4)).map { "x\($0):\(shares($0))" }.joined(separator: " ")
        #endif
        return Area(x: x0..<x1, y: top..<bottom)
    }
}
