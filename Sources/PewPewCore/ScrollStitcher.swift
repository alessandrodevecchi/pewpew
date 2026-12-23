import CoreGraphics

/// Joins the frames of a scrolling area into one tall image.
///
/// The area may hold more than the part that scrolls: a sidebar or a second column next
/// to it, a header above it, a message field below it. Until the content first moves, the
/// stitcher only keeps the latest frame. At the first move it compares the two frames in
/// vertical bands to find the columns that moved, then the rows at the top and bottom of
/// those columns that stayed still. From then on it joins only the moving part. The image
/// is the whole area: the joined part grows, and everything else keeps what the frame
/// before the first move showed, with transparent space beside the joined part where that
/// frame has nothing to show.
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
    /// The frame before the first move: the still parts come from it.
    private var still: CGImage?
    /// The parts beside the joined column, checked now and then for scrolling.
    private var sides: [(x: Range<Int>, pixels: Pixels)] = []
    private var framesSinceCheck = 0

    /// A column beside the joined one scrolled too. Only one column is joined: the user can
    /// capture the other one separately and combine the two in the editor.
    public private(set) var otherColumnMoved = false

    public init(maxHeight: Int = 30_000) {
        self.maxHeight = maxHeight
        strip = StripStitcher(maxHeight: maxHeight)
    }

    /// Height of the image so far, in pixels.
    public var height: Int {
        guard area != nil else { return last?.height ?? 0 }
        guard let area, let still else { return 0 }
        return still.height - area.y.count + strip.height
    }

    public mutating func add(_ frame: CGImage) -> Step {
        if let area {
            guard frame.width == last?.width, frame.height == last?.height,
                  let part = frame.cropping(to: Self.rect(area)) else { return .lost }
            framesSinceCheck += 1
            if !otherColumnMoved && framesSinceCheck >= 6 {
                framesSinceCheck = 0
                checkSides(frame)
                if otherColumnMoved && strip.height - area.y.count < area.y.count / 8 {
                    // The part followed barely moved, maybe by chance, and another one
                    // scrolls: start again, to follow that one.
                    restart(from: frame)
                    return .first
                }
            }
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
            still = StripStitcher.copy(last, rows: 0..<last.height, space: Self.space(last))
            strip = StripStitcher(maxHeight: maxHeight - (frame.height - found.y.count))
            // Columns at least 64 pixels wide beside the joined one may scroll later.
            sides = [0..<found.x.lowerBound, found.x.upperBound..<frame.width].compactMap { x in
                guard x.count >= 64, let crop = frame.cropping(to: CGRect(x: x.lowerBound, y: 0, width: x.count, height: frame.height)),
                      let pixels = Pixels(crop) else { return nil }
                return (x, pixels)
            }
            self.lastPixels = nil
            guard let before = last.cropping(to: Self.rect(found)), let after = frame.cropping(to: Self.rect(found)) else { return .lost }
            _ = strip.add(before)
            return strip.add(after)
        }
    }

    private mutating func restart(from frame: CGImage) {
        area = nil
        still = nil
        sides = []
        otherColumnMoved = false
        framesSinceCheck = 0
        strip = StripStitcher(maxHeight: maxHeight)
        last = frame
        lastPixels = Pixels(frame)
    }

    private mutating func checkSides(_ frame: CGImage) {
        for (i, side) in sides.enumerated() {
            guard let crop = frame.cropping(to: CGRect(x: side.x.lowerBound, y: 0, width: side.x.count, height: frame.height)),
                  let pixels = Pixels(crop) else { continue }
            let m = Self.motion(from: side.pixels, to: pixels)
            #if DEBUG
            Self.debugNote = "side \(side.x): \(String(describing: m))"
            #endif
            if case .moved = m { otherColumnMoved = true }
            sides[i].pixels = pixels
        }
    }

    /// The joined image, top to bottom.
    public func image() -> CGImage? {
        guard let area, let still else { return last }
        guard let body = strip.image() else { return nil }
        let w = still.width, head = area.y.lowerBound, foot = still.height - area.y.upperBound
        let h = head + body.height + foot
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: Self.space(still), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Rows go down from the top; Core Graphics goes up from the bottom.
        func draw(_ image: CGImage, x: Int, top: Int) {
            ctx.draw(image, in: CGRect(x: x, y: h - top - image.height, width: image.width, height: image.height))
        }
        // Beside the joined part, the still frame's rows stay where that frame sits in it.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: foot, width: w, height: body.height))
        for x in [0..<area.x.lowerBound, area.x.upperBound..<w] where !x.isEmpty {
            if let side = still.cropping(to: CGRect(x: x.lowerBound, y: head, width: x.count, height: area.y.count)) {
                draw(side, x: x.lowerBound, top: head - strip.shownTop)
            }
        }
        ctx.restoreGState()
        draw(body, x: area.x.lowerBound, top: head)
        if head > 0, let header = still.cropping(to: CGRect(x: 0, y: 0, width: w, height: head)) {
            draw(header, x: 0, top: 0)
        }
        if foot > 0, let footer = still.cropping(to: CGRect(x: 0, y: area.y.upperBound, width: w, height: foot)) {
            draw(footer, x: 0, top: head + body.height)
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
        /// header, are left out: they say the band holds still parts. A band with nothing
        /// but such rows is still and scores 0.
        func score(_ other: Bands, band b: Int, dy: Int) -> Double? {
            var counted = 0, matched = 0, still = 0
            for y in max(0, -dy)..<min(height, height - dy) where !plain[y * count + b] {
                let here = hashes[y * count + b]
                let moved = other.hashes[(y + dy) * count + b] == here
                if !moved && other.hashes[y * count + b] == here {
                    still += 1
                    continue
                }
                counted += 1
                if moved { matched += 1 }
            }
            // Mostly still with a few rows that changed, such as a highlight fading in a
            // sidebar, or a sparse column under a header: the few rows can match somewhere
            // else by chance, so the band says nothing.
            if still > counted && counted >= 8 { return nil }
            if counted >= 8 { return Double(matched) / Double(counted) }
            // Content that only stayed where it was: a still band, not a plain one.
            return still >= 8 ? 0 : nil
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
        // For each offset, the bands that move by it, the bands that do something else
        // (stay, or move by another offset), and plain bands that could be either. The
        // moving part is the run of moving and plain bands with the most moving ones.
        var best: (dy: Int, moving: [Bool], bands: Int, votes: Int)?
        for (dy, n) in votes.filter({ $0.value >= 3 }).sorted(by: { $0.value > $1.value }).prefix(5) {
            let scores = (0..<bb.count).map { bb.score(ba, band: $0, dy: dy) }
            // The run spans its first to its last moving band: plain bands at its ends may
            // belong to the next column, and the pixels decide them.
            var run: (start: Int, end: Int, count: Int)?
            var start: Int?, end = 0, count = 0
            for band in 0...bb.count {
                let other = band == bb.count || (scores[band].map { $0 < 0.6 } ?? false)
                if other {
                    if let start, count > (run?.count ?? 0) { run = (start, end, count) }
                    start = nil
                    count = 0
                } else if (scores[band] ?? 0) >= 0.6 {
                    if start == nil { start = band }
                    end = band + 1
                    count += 1
                }
            }
            guard let run else { continue }
            if best == nil || run.count > best!.bands || (run.count == best!.bands && n > best!.votes) {
                best = (dy, (0..<bb.count).map { $0 >= run.start && $0 < run.end }, run.count, n)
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
        // A plain row, such as the line under a header, is still when it stays and the row
        // that scrolled into its place differs; plain rows matching both ways could be either.
        func stillRow(_ y: Int) -> Bool? {
            let inside = y + dy >= 0 && y + dy < h
            let shifted = inside && ha[y + dy] == hb[y].0
            let still = ha[y] == hb[y].0
            if hb[y].1 && (shifted == still || !inside) { return nil }
            // After a small scroll, a row can equal the one next to it: it matches both ways
            // and could be either.
            if still && shifted { return nil }
            return still
        }
        // The most common color of the moving part: its background.
        var counts: [UInt32: Int] = [:]
        for y in stride(from: 0, to: h, by: 4) {
            for x in stride(from: x0, to: x1, by: 8) { counts[b[x, y], default: 0] += 1 }
        }
        let background = counts.max { $0.value < $1.value }?.key
        // A plain row that stayed, right against a still block and not of the background
        // color, such as the line under a header, joins the block even when the row that
        // would scroll into its place is outside the frame.
        func edge(_ y: Int) -> Bool { hb[y].1 && ha[y] == hb[y].0 && b[x0, y] != background }

        var top = 0, bottom = h
        // Plain rows could be either: they extend a still block but do not start one.
        var y = 0
        while y < h, stillRow(y) != false {
            if stillRow(y) == true || (y == top && top > 0 && edge(y)) { top = y + 1 }
            y += 1
        }
        y = h - 1
        while y >= 0, stillRow(y) != false {
            if stillRow(y) == true || (y == bottom - 1 && bottom < h && edge(y)) { bottom = y }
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
        // Growing, a column joins when it moves and holds nothing that stays in place: a
        // row or two that do not scroll cleanly, such as a border drawn over the content,
        // are allowed; the text at the edge of a still column next to it is not.
        func isMoving(_ x: Int) -> Bool {
            var still = 0, moved = 0
            for y in rows {
                let v = b[x, y], here = v == a[x, y], shifted = v == a[x, y + dy]
                if here && !shifted { still += 1 }
                if shifted && !here { moved += 1 }
            }
            return shares(x).moved >= 0.9 && (still <= 2 || still <= moved) && !border(x)
        }
        // A column of one color that is not the background, such as the line between two
        // panes, ends the part.
        func border(_ x: Int) -> Bool {
            guard let first = rows.first else { return false }
            let v = b[x, first]
            return v != background && rows.allSatisfy { b[x, $0] == v }
        }
        // Shrink past every column that does not clearly move by `dy` (still, plain, or
        // moving by another amount), then grow back over plain and moving ones: a plain
        // margin goes with the moving part only when it touches it.
        // The bands already decided the part; the pixels adjust each edge, by at most one
        // band inward and four outward, over plain margins the bands could not decide.
        func movesClearly(_ x: Int) -> Bool { let s = shares(x); return s.moved >= 0.7 && s.moved > s.still }
        let (b0, b1) = (x0, x1)
        while x0 < min(b0 + bw, x1 - 1) && !movesClearly(x0) { x0 += 1 }
        while x1 > max(b1 - bw, x0 + 1) && !movesClearly(x1 - 1) { x1 -= 1 }
        while x0 > max(0, b0 - 4 * bw) && isMoving(x0 - 1) { x0 -= 1 }
        while x1 < min(w, b1 + 4 * bw) && isMoving(x1) { x1 += 1 }
        #if DEBUG
        debugNote = "dy=\(dy) bands=\(moving.map { $0 ? "1" : "0" }.joined()) rows=\(rows.count) " +
            (x1..<min(w, x1 + 4)).map { "x\($0):\(shares($0))" }.joined(separator: " ")
        #endif
        return Area(x: x0..<x1, y: top..<bottom)
    }
}
