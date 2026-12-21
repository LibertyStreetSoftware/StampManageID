import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Vision

// Shared by the offline catalog builder and live front-photo comparisons.
enum StampFingerprint {
    typealias Bits = SIMD8<UInt64>
    static let revision = VNGenerateImageFeaturePrintRequestRevision2

    private static let planes: [Float] = {
        var seed: UInt64 = 87_342_981_763
        return (0..<(512 * 768)).map { _ in
            seed ^= seed << 13
            seed ^= seed >> 7
            seed ^= seed << 17
            return seed & 1 == 1 ? 1 : -1
        }
    }()

    // Project a centered, fixed-revision feature print onto 512 deterministic planes.
    static func vision(_ image: Data, center: [Float]) throws -> Bits {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = revision
        request.imageCropAndScaleOption = .scaleFit
        try VNImageRequestHandler(data: image, options: [:]).perform([request])
        guard let observation = request.results?.first, observation.elementCount == 768,
            observation.data.count == 3072, center.count == 768
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var vector = [Float](repeating: 0, count: 768)
        observation.data.withUnsafeBytes { bytes in
            let features = bytes.bindMemory(to: Float.self)
            for i in vector.indices { vector[i] = features[i] - center[i] }
        }
        var projection = [Float](repeating: 0, count: 512)
        vDSP_mmul(planes, 1, vector, 1, &projection, 1, 512, 1, 768)
        var bits = Bits.zero
        for j in projection.indices where projection[j] >= 0 {
            bits[j >> 6] |= 1 << (j & 63)
        }
        return bits
    }
    // Two directional comparisons per cell on a 16 x 16 grid, in a window of the printed design.
    // Each comparison uses means of adjacent cells. Integral sums make window shifts inexpensive.
    private static let side = 160, strideN = 161
    private static func integral(_ data: Data) throws -> [Int] {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                src, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                ] as CFDictionary)
        else { throw CocoaError(.fileReadCorruptFile) }
        var gray = [UInt8](repeating: 0, count: side * side)
        try gray.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { throw CocoaError(.fileReadCorruptFile) }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var s = [Int](repeating: 0, count: strideN * strideN)
        for y in 1...side {
            var v = 0
            for x in 1...side {
                v += Int(gray[(y - 1) * side + x - 1])
                s[y * strideN + x] = v + s[(y - 1) * strideN + x]
            }
        }
        return s
    }
    private struct Axis {
        var a: [Int], b: [Int]
        init(_ center: Int, _ size: Int) {
            let edge = center - size / 2
            let step = Double(size) / 18
            let w = Int(step.rounded())
            a = (0..<18).map { max(0, min(side - w, edge + Int((Double($0) * step).rounded()))) }
            b = a.map { $0 + w }
        }
    }
    private static func signature(_ s: [Int], _ xs: Axis, _ ys: Axis, _ cells: inout [Int]) -> SIMD8<UInt64> {
        var out = SIMD8<UInt64>.zero
        for r in 0..<18 {
            let top = ys.a[r] * strideN
            let bot = ys.b[r] * strideN
            for c in 0..<18 {
                let x0 = xs.a[c]
                let x1 = xs.b[c]
                cells[18 * r + c] = s[bot + x1] - s[bot + x0] - s[top + x1] + s[top + x0]
            }
        }
        for r in 0..<16 {
            var value: UInt64 = 0
            for c in 0..<16 {
                let k = (1 + r) * 18 + (1 + c)
                if cells[k + 1] > cells[k - 1] { value |= 1 << (2 * c) }
                if cells[k + 18] > cells[k - 18] { value |= 1 << (2 * c + 1) }
            }
            out[r / 2] |= value << ((r % 2) * 32)
        }
        return out
    }
    static func catalogLines(_ image: Data) throws -> Bits {
        let axis = Axis(80, 116)
        var cells = [Int](repeating: 0, count: 18 * 18)
        return signature(try integral(image), axis, axis, &cells)
    }

    static func windows(_ image: Data, cropped: Bool = false) throws -> [Bits] {
        try lineSamples(image, cropped: cropped).windows
    }

    // Reuse a small, evenly spaced set of crops for the first pass over the
    // catalog. Keep the original alignment search for the shortlisted images.
    static func lineSamples(_ image: Data, cropped: Bool = false) throws -> (windows: [Bits], previews: [Bits]) {
        let sums = try integral(image)
        var axes = [Axis]()
        var centered = [Int](), shifted = [Int]()
        // Block tiles are already framed. Avoid searching all the background
        // offsets used for a camera shot four times in a row.
        for size in stride(from: cropped ? 92 : 76, through: 148, by: 8) {
            let radius = min(cropped ? 8 : 28, (side - size) / 2)
            for center in stride(from: 80 - (radius / 4) * 4, through: 80 + radius, by: 4) {
                if !cropped {
                    if center == 80 && [100, 124, 148].contains(size) { centered.append(axes.count) }
                    if size == 116 && abs(center - 80) == 8 { shifted.append(axes.count) }
                }
                axes.append(Axis(center, size))
            }
        }
        var cells = [Int](repeating: 0, count: 18 * 18)
        var result = [Bits]()
        result.reserveCapacity(axes.count * axes.count)
        for y in axes {
            if Task.isCancelled { return ([], []) }
            for x in axes { result.append(signature(sums, x, y, &cells)) }
        }
        var previews = [Bits]()
        for positions in [centered, shifted] {
            for y in positions {
                for x in positions { previews.append(result[y * axes.count + x]) }
            }
        }
        return (result, previews)
    }
}

// MARK: - Catalog and front photo measurements

/// Independent, broad color evidence only. Never try to identify a printing or shade.
enum StampInk: Int {
    case warm = 0, green = 1, blue = 2, violet = 3

    // Substantial disagreements only. Teal, blue-violet and red-violet straddle bins.
    func conflicts(with other: StampInk) -> Bool {
        switch (self, other) {
        case (.warm, .blue), (.blue, .warm), (.green, .violet), (.violet, .green),
             (.warm, .green), (.green, .warm): return true
        default: return false
        }
    }

    static func family(_ name: String) -> StampInk? {
        var result: StampInk?
        for word in name.lowercased().split(whereSeparator: { !$0.isLetter }) {
            let ink: StampInk
            switch word {
            case "deep", "pale", "dark", "light", "bright", "dull", "dk", "dp", "lt": continue
            case "rose", "red", "carmine", "scarlet", "claret", "vermilion", "vermillion",
                 "orange", "org", "brown", "brn": ink = .warm
            case "green", "emerald", "grn": ink = .green
            case "blue", "indigo", "ultramarine", "ultra", "bl": ink = .blue
            case "violet", "purple", "lilac", "vio": ink = .violet
            default: return nil
            }
            if let result, result != ink { return nil }
            result = ink
        }
        return result
    }

    // Only accept a physical estimate if the reported color independently agrees.
    static func corroborated(_ name: String, front: Data?) -> StampInk? {
        guard let expected = family(name), let front, measure(front) == expected else { return nil }
        return expected
    }

    // Confirm a clear space between two groups of dark lettering. The printed
    // design may be visible in this gap, so reject even a short dark dash.
    static func confirmsMissingHyphen(_ data: Data) -> Bool {
        let side = 240
        guard let rgba = thumbnail(data, side: side) else { return false }
        func ink(_ x: Int, _ y: Int, faint: Bool = false) -> Bool {
            let offset = (y * side + x) * 4
            let r = Int(rgba[offset]), g = Int(rgba[offset + 1]), b = Int(rgba[offset + 2])
            let peak = max(r, g, b)
            return peak <= (faint ? 155 : 110) && peak - min(r, g, b) <= (faint ? 52 : 40)
        }
        var runs = [Range<Int>]()
        var first: Int?
        for y in 140..<217 {
            var count = 0
            for x in 26..<214 where ink(x, y) { count += 1 }
            if count >= 20 {
                if first == nil { first = y }
            } else if let start = first {
                if y - start >= 12 { runs.append(start..<y) }
                first = nil
            }
        }
        guard runs.count == 1, let rows = runs.first, rows.count <= 25 else { return false }
        let columns = (0..<side).map { x in rows.filter { ink(x, $0) }.count }
        let h = rows.count
        var gaps = [Range<Int>]()
        first = nil
        for x in 26..<214 {
            if columns[x] <= 1 {
                if first == nil { first = x }
            } else if let start = first {
                if x - start >= h * 3 / 4 { gaps.append(start..<x) }
                first = nil
            }
        }
        guard gaps.count == 1, let gap = gaps.first, (80...130).contains(gap.lowerBound + gap.count / 2),
              gap.count <= h * 2 else { return false }
        let left = columns[26..<gap.lowerBound]
        let right = columns[gap.upperBound..<214]
        // Both words must have several strong vertical strokes and a
        // legible baseline. Ignore the horizontal rule below the type.
        guard left.filter({ $0 >= h / 2 }).count >= 8, right.filter({ $0 >= h / 2 }).count >= 12 else { return false }
        for y in rows.dropFirst(h / 5).dropLast(h / 4) {
            var length = 0
            for x in (gap.lowerBound + 2)..<(gap.upperBound - 2) {
                length = ink(x, y, faint: true) ? length + 1 : 0
                if length >= 5 { return false }
            }
        }
        return true
    }

    // Two separated groups of three long strokes, flanking a vertical
    // inscription. Many short hatch marks, a frame or a cancel do not count.
    static func pairedTriples(in data: Data) -> Bool {
        let side = 192
        guard let pixels = thumbnail(data, side: side) else { return false }
        var strokes = [Int]()
        for x in 18..<174 {
            var ink = 0
            for y in 18..<174 {
                let i = 4 * (side * y + x)
                if max(pixels[i], pixels[i + 1], pixels[i + 2]) <= 78 { ink += 1 }
            }
            if ink >= 136, x - (strokes.last ?? 0) > 2 { strokes.append(x) }
        }
        guard strokes.count == 6, strokes[2] < 90, strokes[3] > 102,
              (55...94).contains(strokes[3] - strokes[2]) else { return false }
        return [0, 1, 3, 4].allSatisfy { (4...7).contains(strokes[$0 + 1] - strokes[$0]) }
    }

    static func thumbnail(_ data: Data, side: Int = 72) -> [UInt8]? {
        let settings = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 2 * side] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, settings),
              min(image.width, image.height) >= side * 2 / 3,
              let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let ok = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4, space: cs,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            ctx.interpolationQuality = side > 72 ? .high : .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard ok else { return nil }
        return rgba
    }

    // Check for a short, solid strike across a value on pale paper. Avoid
    // border lines, mounts and isolated text strokes. The caller must first
    // establish the design, new price and a catalogued surcharge.
    static func hasValueBar(in data: Data) -> Bool {
        let side = 160
        guard let pixels = thumbnail(data, side: side) else { return false }
        func dark(_ x: Int, _ y: Int) -> Bool {
            let i = (y * side + x) * 4
            return max(pixels[i], pixels[i + 1], pixels[i + 2]) < 105
        }
        func pale(_ x: Int, _ y: Int) -> Bool {
            let i = (y * side + x) * 4
            return min(pixels[i], pixels[i + 1], pixels[i + 2]) > 160
        }
        for y in 10..<(side - 10) {
            var x = 4
            while x < side - 4 {
                guard dark(x, y) else { x += 1; continue }
                let start = x
                while x < side - 4 && dark(x, y) { x += 1 }
                let width = x - start
                guard (11...34).contains(width), start > 5, x < side - 5,
                      pale(start - 2, y), pale(x + 1, y) else { continue }
                // Demand thickness and contrast on both sides. Stems of
                // crossed digits can interrupt either strip of light paper.
                let run = start..<x
                guard run.filter({ dark($0, y + 1) }).count * 5 >= width * 4 else { continue }
                if run.filter({ pale($0, y - 4) && pale($0, y + 5) }).count * 2 >= width {
                    return true
                }
            }
        }
        return false
    }

    // Additional checks for a shortlisted marking. Sample only the interior,
    // where the dark mount and light perforation edges cannot mimic lettering.
    // A pattern can corroborate a transcription, never identify an issue alone.
    enum MarkPattern { case redSides, redLines, darkRising, darkFalling }
    static func supports(_ pattern: MarkPattern, in data: Data) -> Bool {
        guard let pixels = thumbnail(data) else { return false }
        var left = 0, right = 0, middle = 0, rows = [Int](repeating: 0, count: 8)
        var dark = 0, rising = 0, falling = 0
        for y in 8..<64 {
            for x in 8..<64 {
                let offset = (y * 72 + x) * 4
                let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
                if r >= 80, r - max(g, b) >= 50, abs(g - b) < 45 {
                    if x < 24 { left += 1 }
                    else if x >= 48 { right += 1 }
                    else { middle += 1 }
                    rows[y / 9] += 1
                }
                if max(r, g, b) < 100 {
                    dark += 1
                    if abs(x + y - 71) <= 8 { rising += 1 }
                    if abs(x - y) <= 8 { falling += 1 }
                }
            }
        }
        let red = left + middle + right
        switch pattern {
        case .redSides:
            return min(left, right) >= 12 && middle * 5 < red && red < 300
                && rows[2...5].reduce(0, +) * 4 >= red * 3
        case .redLines:
            return (120...850).contains(red) && min(left, right) >= 20 && middle >= 50
                && rows.filter({ $0 >= 15 }).count >= 4
        case .darkRising:
            return red > 1000 && dark >= 35 && rising * 4 >= dark * 3
        case .darkFalling:
            return red < 15 && dark >= 70 && falling * 5 >= dark * 3
        }
    }

    // Look for a minority red ink in a continuous band over a blue design.
    // Ignore margins, isolated flecks and broad red areas of the base artwork.
    enum RedBand { case vertical, diagonal }
    static func redBand(_ data: Data) -> RedBand? {
        guard let rgba = thumbnail(data) else { return nil }
        var red = 0, blue = 0, vertical = 0, diagonal = 0
        var rows = Set<Int>()
        for y in 7..<65 {
            for x in 7..<65 {
                let i = (y * 72 + x) * 4
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                if b - r > 30 { blue += 1 }
                guard r - max(g, b) > 35 else { continue }
                red += 1
                rows.insert(y / 6)
                if abs(x - 36) <= 6 { vertical += 1 }
                if abs(x + y - 71) <= 11 { diagonal += 1 }
            }
        }
        guard red >= 25, blue >= red * 2, rows.count >= 5 else { return nil }
        if vertical * 5 >= red * 4 { return .vertical }
        if diagonal * 5 >= red * 4 { return .diagonal }
        return nil
    }

    // Confirm a reported red inscription on a neutral or cool design. This
    // measures ink placement only, and cannot establish what the text says.
    static func hasRedLettering(_ data: Data, multiline: Bool = false) -> Bool {
        let side = 192
        guard let rgba = thumbnail(data, side: side) else { return false }
        // Ignore the edges. In each three-pixel strip, track how widely
        // the ink is distributed and how often distinct strokes start.
        var rows = [Int](repeating: 0, count: side / 3), columns = rows, starts = rows
        var warm = 0, base = 0, redHue = 0
        for y in 18..<(side - 18) {
            var stroke = false
            for x in 18..<(side - 18) {
                let i = 4 * (y * side + x)
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                if r >= 80, r - max(g, b) >= 45, abs(g - b) < 64 {
                    // Allow some scan tint, but reject predominantly orange or magenta ink.
                    if abs(g - b) * 4 <= r - min(g, b) { redHue += 1 }
                    rows[y / 3] += 1
                    columns[y / 3] |= 1 << (x / 6)
                    if !stroke { starts[y / 3] += 1 }
                    stroke = true
                } else {
                    stroke = false
                    if r - g >= 28 && r > b - 4 { warm += 1 }
                    else if max(g, b) - r >= 22 || max(r, g, b) <= 135 { base += 1 }
                }
            }
        }
        let red = rows.reduce(0, +)
        // Multiline provisional inscriptions occupy more of the base design.
        // Keep the original limits for single and double lines.
        let area = multiline ? 300...3000 : 140...1900
        guard area.contains(red), redHue * 2 > red, warm <= red,
              base >= max(red * 3, 2000) else { return false }
        // Look for lines of separated strokes. Solid bars,
        // isolated spots and scattered cancellation ink are insufficient.
        var lineCount = 0, lettering = 0, y = 0
        while y < rows.count {
            guard rows[y] >= 10 else { y += 1; continue }
            let first = y
            var count = 0, occupied = 0, separated = 0
            while y < rows.count && rows[y] >= 10 {
                count += rows[y]
                occupied |= columns[y]
                if starts[y] >= 10, columns[y].nonzeroBitCount >= 6 { separated += 1 }
                y += 1
            }
            let height = 3 * (y - first), width = 6 * occupied.nonzeroBitCount
            guard (6...42).contains(height), width >= 42, width * 3 >= height * 4,
                  separated >= 2, count >= 100, count * 4 <= width * height * 3 else { continue }
            lineCount += 1
            lettering += count
        }
        return (multiline ? (3...5).contains(lineCount) : lineCount <= 2) && lettering * 3 >= red * 2
    }

    // Shared designs can have the same red surcharge, date and event but a
    // different authority on the last line. Check the projected length and
    // word breaks of that line. This is a veto, not a reading of the letters.
    static func fitsRedInscription(_ data: Data, words: [Substring]) -> Bool {
        let side = 256
        guard (1...2).contains(words.count), words.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) }),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int, width > height, height > 0,
              let pixels = thumbnail(data, side: side) else { return false }
        // A red overprint on green or slate ink can be quite dark. Use
        // channel differences so the underlying engraving remains visible.
        var columns = [Int](repeating: 0, count: side)
        var rows = 0
        for y in stride(from: side * 9 / 10, through: side / 3, by: -1) {
            let red = (side / 10 ... side * 9 / 10).filter { x in
                let i = 4 * (y * side + x)
                let r = Int(pixels[i])
                return r - Int(pixels[i + 1]) >= 17 && r - Int(pixels[i + 2]) >= 7
            }
            if red.count < 4 {
                if rows > 0 { break }
                continue
            }
            if rows == 0 && red.count < 5 { continue }
            rows += 1
            for x in red { columns[x] += 1 }
        }
        guard (8...36).contains(rows) else { return false }
        let occupied = columns.indices.filter { columns[$0] >= rows / 8 }
        guard let first = occupied.first, let last = occupied.last else { return false }
        let aspect = Double(width) / Double(height)
        let gaps = zip(occupied, occupied.dropFirst()).filter {
            Double($1 - $0 - 1) * aspect > Double(rows) * 0.4
        }
        guard gaps.count == words.count - 1 else { return false }
        let starts = [first] + gaps.map { $0.1 }
        let ends = gaps.map { $0.0 } + [last]
        return words.indices.allSatisfy { i in
            let span = Double(ends[i] - starts[i] + 1) * aspect
            let advance = span / Double(rows * words[i].count)
            return (0.50...0.95).contains(advance)
        }
    }

    static func measure(_ data: Data) -> StampInk? {
        guard let rgba = thumbnail(data) else { return nil }
        let side = 72
        // Ignore the border. Estimate paper tint from the brightest tenth of the interior.
        var light = [SIMD4<Int32>](repeating: .zero, count: 256)
        for y in 9..<63 {
            for x in 9..<63 {
                let i = 4 * (side * y + x)
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                light[(r + g + b) / 3] &+= SIMD4(Int32(r), Int32(g), Int32(b), 1)
            }
        }
        var paper = SIMD4<Int32>.zero
        for bucket in light.reversed() {
            paper &+= bucket
            if paper.w >= 292 { break }
        }
        let wr = Int(paper.x / paper.w), wg = Int(paper.y / paper.w), wb = Int(paper.z / paper.w)
        let mean = (wr + wg + wb) / 3
        guard mean >= 150, min(wr, wg, wb) >= 125, max(wr, wg, wb) - min(wr, wg, wb) < 80 else { return nil }

        // Ignore neutral cancel ink, paper and JPEG noise. Require the same family
        // across the interior.
        var tiles = [SIMD4<Int32>](repeating: .zero, count: 9)
        var total = 0
        for y in 9..<63 {
            for x in 9..<63 {
                let i = 4 * (side * y + x)
                let r = Int(rgba[i]) * mean / wr, g = Int(rgba[i + 1]) * mean / wg, b = Int(rgba[i + 2]) * mean / wb
                let high = max(r, g, b), delta = high - min(r, g, b)
                guard high >= 60, delta >= 30, 5 * delta >= high else { continue }
                let weight = min(delta, 100)
                total += weight
                let hue = high == r ? 60 * (g - b) / delta
                    : high == g ? 120 + 60 * (b - r) / delta : 240 + 60 * (r - g) / delta
                let ink: StampInk
                switch hue {
                case -24...46: ink = .warm
                case 70...164: ink = .green
                case 186...250: ink = .blue
                case -50 ... -44, 270...300: ink = .violet
                default: continue
                }
                tiles[(y - 9) / 18 * 3 + (x - 9) / 18][ink.rawValue] += Int32(weight)
            }
        }
        for ink in [StampInk.warm, .green, .blue, .violet] {
            let weights = tiles.map { Int($0[ink.rawValue]) }
            let votes = weights.reduce(0, +)
            if votes >= 18000 && votes * 10 >= 9 * total && weights.filter({ $0 >= 1000 }).count >= 7 {
                return ink
            }
        }
        return nil
    }
}

/// A resolution-independent measure of edge spacing. This is not an absolute
/// perforation gauge. The two bytes describe top/bottom and left/right respectively.
/// 0 = unknown, 1 = apparently smooth, >= 20 = number of cycles in quarter steps.
enum EdgeCycles {
    static func signature(_ data: Data, inspectMargins: Bool = false) -> [UInt8] {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
            let img = CGImageSourceCreateThumbnailAtIndex(
                src, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 440,
                ] as CFDictionary)
        else { return [0, 0] }
        let w = img.width
        let h = img.height
        guard min(w, h) >= 115 else { return [0, 0] }
        var pix = [UInt8](repeating: 0, count: w * h)
        let drawn = pix.withUnsafeMutableBytes { p -> Bool in
            guard
                let ctx = CGContext(
                    data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return [0, 0] }
        return signature(pix, w, h, inspectMargins)
    }
    private static func signature(_ pix: [UInt8], _ w: Int, _ h: Int, _ inspectMargins: Bool) -> [UInt8] {
        var left = w
        var right = 0
        var top = h
        var bottom = 0
        var xs = [Int](repeating: 0, count: w)
        for y in 0..<h {
            var count = 0
            for x in 0..<w where pix[y * w + x] > 138 {
                xs[x] += 1
                count += 1
            }
            if count > w / 7 {
                top = min(top, y)
                bottom = y
            }
        }
        for x in 0..<w where xs[x] > h / 7 {
            left = min(left, x)
            right = x
        }
        let width = right - left + 1
        let height = bottom - top + 1
        guard width > w * 2 / 3, height > h * 2 / 3 else { return [0, 0] }
        func estimate(_ start: Int, _ along: Int, _ inward: Int, _ len: Int, _ margin: Int) -> Double? {
            let skip = len / 15
            let n = len - 2 * skip
            let depth = min(width, height) / 17
            var edge = [Double]()
            for i in skip..<(len - skip) {
                var d = 0
                while d < depth && pix[start + along * i + inward * d] < 130 { d += 1 }
                edge.append(Double(d))
            }
            // Do not confuse a tightly cropped image, light background or weak
            // signal with an imperforate stamp. Require a dark margin on this side,
            // abutting a straight, continuous light edge.
            if margin >= 3 {
                var flat = 0
                for i in skip..<(len - skip) {
                    let offset = start + along * i
                    if edge[i - skip] <= 1 && pix[offset - 3 * inward] < 80
                        && pix[offset - 2 * inward] < 100 && pix[offset + inward] >= 145
                    {
                        flat += 1
                    }
                }
                if flat * 100 >= 94 * n { return 0 }
                // A slightly rotated scan can still provide clear evidence of a
                // continuous edge. Check the dark border and local roughness
                // across the entire side. Short, fine cuts remain ambiguous.
                if inspectMargins, margin >= 5, len >= 160 {
                    let tolerance = max(2, len / 120)
                    var clear = 0
                    var continuous = 0
                    for i in skip..<(len - skip) {
                        let offset = start + along * i
                        if pix[offset - 3 * inward] < 80 && edge[i - skip] < Double(depth) {
                            clear += 1
                        }
                        let j = i - skip
                        let span = max(2, len / 48)
                        if j >= span && j < n - span &&
                            abs(2 * edge[j] - edge[j - span] - edge[j + span]) <= Double(tolerance) {
                            continuous += 1
                        }
                    }
                    if clear * 100 >= 98 * n && continuous * 100 >= 94 * (n - 2 * max(2, len / 48)) { return 0 }
                }
            }
            guard edge.contains(where: { $0 >= 2 }) else { return nil }
            let sorted = edge.sorted()
            let low = sorted[n / 10]
            let high = sorted[n * 9 / 10]
            if high - low < 2 || low > Double(depth) * 0.45 || high >= Double(depth) { return nil }
            edge = edge.map { min(high, max(low, $0)) }
            let mean = edge.reduce(0, +) / Double(n)
            edge = edge.map { $0 - mean }
            // Find dominant periods on [5, 28] normalized cycles.
            var best = 0.0
            var frequency = 0.0
            let energy = edge.reduce(0) { $0 + $1 * $1 }
            for i in 20...min(112, len / 2) {
                let angle = Double(i) * Double.pi / 2 / Double(len)
                let a = cos(angle)
                let b = sin(angle)
                var re = 0.0
                var im = 0.0
                var c = 1.0
                var s = 0.0
                for v in edge {
                    re += v * c
                    im += v * s
                    (c, s) = (c * a - s * b, c * b + s * a)
                }
                let frac = 2 * (re * re + im * im) / (Double(n) * energy)
                if frac > best {
                    best = frac
                    frequency = Double(i) / 4
                }
            }
            return best > 0.36 ? frequency : nil
        }
        func combine(_ a: Double?, _ b: Double?) -> UInt8 {
            guard let a, let b, abs(a - b) <= 0.5 else { return 0 }
            return a == 0 ? 1 : UInt8(((a + b) * 2).rounded())
        }
        return [
            combine(
                estimate(top * w + left, 1, w, width, top), estimate(bottom * w + left, 1, -w, width, h - 1 - bottom)),
            combine(
                estimate(top * w + left, w, 1, height, left), estimate(top * w + right, w, -1, height, w - 1 - right)),
        ]
    }
}

// MARK: - Contrasting surcharge ink

/// A small, scale-independent signature of an added line of type or of dark
/// bars across a printed value. Shared by the catalog builder and front scans.
struct SurchargePrint {
    enum Kind: UInt8 { case redType = 1, darkBars, overprint, darkType }
    let kind: Kind
    let top: Int
    let bottom: Int
    let mask: [UInt8]
    static let byteCount = 3 + 48

    var bytes: [UInt8] { [kind.rawValue, UInt8(top), UInt8(bottom)] + mask }

    init?(bytes: [UInt8]) {
        guard bytes.count == Self.byteCount, let kind = Kind(rawValue: bytes[0]) else { return nil }
        self.kind = kind
        top = Int(bytes[1])
        bottom = Int(bytes[2])
        mask = Array(bytes.dropFirst(3))
    }

    private init(_ kind: Kind, _ top: Int, _ bottom: Int, _ mask: [UInt8]) {
        self.kind = kind
        self.top = top
        self.bottom = bottom
        self.mask = mask
    }

    func distance(to other: Self) -> Int {
        zip(mask, other.mask).reduce(0) { $0 + ($1.0 ^ $1.1).nonzeroBitCount }
    }

    // The existing 48-byte payload holds two 24 × 8 masks. Only one can
    // contain a line of type. The vertical position is relative to the design.
    enum Ink { case red, dark }
    var overprintInk: Ink? {
        guard kind == .overprint else { return nil }
        let red = mask.prefix(24).contains { $0 != 0 }
        let dark = mask.suffix(24).contains { $0 != 0 }
        guard red != dark else { return nil }
        return red ? .red : .dark
    }

    func matchesOverprint(_ other: Self) -> Bool {
        guard let ink = overprintInk, ink == other.overprintInk,
              abs(top - other.top) <= 2, abs(bottom - other.bottom) <= 2 else { return false }
        // A second impression may move sideways by a few millimeters.
        // Compare occupied cells only. Blank paper cannot increase agreement.
        let total = mask.reduce(0) { $0 + $1.nonzeroBitCount } + other.mask.reduce(0) { $0 + $1.nonzeroBitCount }
        func row(_ bytes: [UInt8], _ i: Int) -> Int {
            Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16
        }
        for dx in -2...2 {
            var intersection = 0
            for i in stride(from: 0, to: mask.count, by: 3) {
                intersection += ((row(mask, i) << dx) & row(other.mask, i)).nonzeroBitCount
            }
            if intersection * 8 >= total * 3 { return true }
        }
        return false
    }

    // Measure contrasting lettering separately from the underlying design.
    // A cool-colored frame lets us isolate red even when the price and the
    // strikeouts are in black. Abstain on warm or poorly separated artwork.
    static func measureOverprint(_ data: Data) -> Self? {
        let side = 192
        guard let rgba = StampInk.thumbnail(data, side: side) else { return nil }
        var xs = [Int](repeating: 0, count: side), ys = xs, cool = 0
        for k in 0..<(side * side) {
            let r = Int(rgba[4 * k]), g = Int(rgba[4 * k + 1]), b = Int(rgba[4 * k + 2])
            if max(g, b) - r >= 26, min(g, b) >= r - 8 {
                xs[k % side] += 1
                ys[k / side] += 1
                cool += 1
            }
        }
        guard cool >= side * side / 9 else { return nil }
        func edge(_ counts: [Int]) -> Int {
            var sum = 0
            for i in counts.indices {
                sum += counts[i]
                if sum > cool / 100 { return i }
            }
            return side
        }
        let x0 = edge(xs), x1 = side - edge(xs.reversed())
        let y0 = edge(ys), y1 = side - edge(ys.reversed())
        let width = x1 - x0, height = y1 - y0, area = width * height
        guard min(width, height) >= side * 2 / 3 else { return nil }
        var reds = [Int](repeating: 0, count: 32 * 24), darks = reds
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * side + x) * 4
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                let cell = (y - y0) * 32 / height * 24 + (x - x0) * 24 / width
                if r - max(g, b) >= 40 {
                    reds[cell] += 1
                } else if max(r, g, b) <= 115, max(r, g, b) - min(r, g, b) <= 36, max(g, b) - r < 26 {
                    darks[cell] += 1
                }
            }
        }
        // Never default to black when a red marking is present but ambiguous.
        let red = reds.reduce(0, +) > area / 200
        let cells = red ? reds : darks
        let total = cells.reduce(0, +)
        guard total >= area / 100, total <= area / 7, total * 3 <= cool else { return nil }
        // Require one narrow, wide band of type across the frame. Reject
        // scattered flecks, crossing cancels and near-solid rules.
        var rows = [Int](repeating: 0, count: 32)
        for i in cells.indices where cells[i] * 32 * 24 * 5 >= area {
            rows[i / 24] |= 1 << (i % 24)
        }
        var found: Self?
        var y = 1
        while y < 31 {
            guard rows[y].nonzeroBitCount >= 11 else { y += 1; continue }
            let start = y
            while y < 31 && rows[y].nonzeroBitCount >= 11 { y += 1 }
            guard (2...6).contains(y - start) else { continue }
            let band = rows[start..<y]
            let count = cells[(start * 24)..<(y * 24)].reduce(0, +)
            guard band.reduce(0, |).nonzeroBitCount >= 14,
                  band.allSatisfy({ $0.nonzeroBitCount <= 21 }),
                  count * 3 >= total, !red || count * 10 >= total * 7 else { continue }
            guard found == nil else { return nil }
            var mask = [UInt8](repeating: 0, count: 48)
            for (row, bits) in band.enumerated() {
                let offset = (red ? 0 : 24) + row * 3
                for j in 0..<3 { mask[offset + j] = UInt8(truncatingIfNeeded: bits >> (8 * j)) }
            }
            found = Self(.overprint, start, y - 1, mask)
        }
        return found
    }

    private static let size = 256
    static func measure(_ data: Data) -> Self? {
        measureSurcharge(data) ?? measureOverprint(data) ?? darkType(data)
    }

    // Some surcharges sit entirely inside the design, away from the value
    // bands. Locate the colored frame independently of the black lettering.
    // Use the same 48 bytes as the older masks, at 24 by 16 cells.
    static func darkType(_ data: Data) -> Self? {
        let side = 192
        guard let rgba = StampInk.thumbnail(data, side: side) else { return nil }
        var xs = [Int](repeating: 0, count: side), ys = xs, colored = 0
        var dark = [Int]()
        for k in 0..<(side * side) {
            let r = Int(rgba[k*4]), g = Int(rgba[k*4+1]), b = Int(rgba[k*4+2])
            let high = max(r, g, b), chroma = high - min(r, g, b)
            if chroma >= 42 && high >= 105 {
                xs[k % side] += 1
                ys[k / side] += 1
                colored += 1
            } else if high <= 105 && chroma <= 32 {
                dark.append(k)
            }
        }
        guard colored >= side * side / 8 else { return nil }
        func trim(_ bins: [Int]) -> Int {
            var sum = 0
            for i in bins.indices {
                sum += bins[i]
                if sum > colored / 100 { return i }
            }
            return side
        }
        let x0 = trim(xs), y0 = trim(ys)
        let w = side - trim(xs.reversed()) - x0, h = side - trim(ys.reversed()) - y0
        guard min(w, h) >= side * 2 / 3 else { return nil }
        var cells = [Int](repeating: 0, count: 384)
        for k in dark {
            let x = k % side - x0, y = k / side - y0
            guard x >= 0, y >= 0, x < w, y < h else { continue }
            cells[(y * 16 / h) * 24 + x * 24 / w] += 1
        }
        var mask = [UInt8](repeating: 0, count: 48)
        var top = 16, bottom = 0, count = 0
        for i in cells.indices where cells[i] * 384 * 5 >= w * h {
            mask[i / 8] |= 1 << (i % 8)
            top = min(top, i / 24)
            bottom = max(bottom, i / 24)
            count += 1
        }
        guard (8...85).contains(count), bottom > top else { return nil }
        return Self(.darkType, top, bottom, mask)
    }

    // Compare only occupied cells. Matching areas of blank paper do not
    // count as supporting evidence for either a bar or a numeral.
    // Some scans include a dark mount at one side. Compare the interior
    // type with up to one cell of displacement, without counting blank
    // cells. This can confirm the presence of ink, never its denomination.
    func hasSimilarType(in data: Data) -> Bool {
        guard kind == .darkType, let scan = Self.darkType(data) else { return false }
        func rows(_ bytes: [UInt8]) -> [Int] {
            stride(from: 0, to: bytes.count, by: 3).map { i in
                (Int(bytes[i]) | Int(bytes[i+1]) << 8 | Int(bytes[i+2]) << 16) & 0x3ffffc
            }
        }
        let lhs = rows(mask), rhs = rows(scan.mask)
        let a = lhs.reduce(0) { $0 + $1.nonzeroBitCount }
        let b = rhs.reduce(0) { $0 + $1.nonzeroBitCount }
        guard min(a, b) >= 16, max(a, b) <= 2 * min(a, b) else { return false }
        for dy in -1...1 {
            for dx in -1...1 {
                var common = 0
                for i in lhs.indices where rhs.indices.contains(i + dy) {
                    common += ((lhs[i] << dx) & rhs[i + dy]).nonzeroBitCount
                }
                if 3 * common >= 2 * min(a, b), 2 * common >= max(a, b) { return true }
            }
        }
        return false
    }

    func agreesWithDarkInk(in front: Data) -> Bool {
        guard kind == .darkBars || kind == .darkType,
              let scan = kind == .darkType ? Self.darkType(front) : Self.measureSurcharge(front),
              scan.kind == kind else { return false }
        let printed = mask.reduce(0) { $0 + $1.nonzeroBitCount }
        let seen = scan.mask.reduce(0) { $0 + $1.nonzeroBitCount }
        let shared = (printed + seen - distance(to: scan)) / 2
        return min(printed, seen) >= 8 && max(printed, seen) <= 90
            && shared * 4 >= min(printed, seen) * 3 && shared * 3 >= max(printed, seen)
    }

    private static func measureSurcharge(_ data: Data) -> Self? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              min(image.width, image.height) >= 144 else { return nil }
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard ok else { return nil }
        // Use the dominant printed ink to estimate the frame independently
        // of blank margins, dark backgrounds and most cancellation marks.
        var red = 0, blue = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i])
            if r - Int(pixels[i + 1]) >= 40 { red += 1 }
            if Int(pixels[i + 2]) - r >= 40 { blue += 1 }
        }
        let redType = blue > red * 2
        guard (redType || red > blue * 2), max(red, blue) > size * size / 12 else { return nil }
        var xs = [Int](repeating: 0, count: size), ys = xs
        var ink = [Int](repeating: 0, count: size * size)
        for k in ink.indices {
            let i = k * 4, r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if (redType ? b - r : r - g) >= 40 {
                xs[k % size] += 1
                ys[k / size] += 1
            }
            ink[k] = max(0, redType ? r - max(g, b) : 200 - max(r, g, b))
        }
        let trim = max(red, blue) / 100
        func edge(_ counts: [Int]) -> Int {
            var total = 0
            for i in counts.indices {
                total += counts[i]
                if total > trim { return i }
            }
            return size
        }
        let x0 = edge(xs), x1 = size - edge(xs.reversed())
        let y0 = edge(ys), y1 = size - edge(ys.reversed())
        let width = x1 - x0, height = y1 - y0
        guard width >= size * 2 / 3, height >= size * 2 / 3 else { return nil }
        var histogram = [Int](repeating: 0, count: 256)
        for y in y0..<y1 {
            for x in x0..<x1 { histogram[ink[y * size + x]] += 1 }
        }
        // A robust peak avoids choosing a cutoff based on isolated specks.
        var count = 0, peak = 0
        for i in histogram.indices.reversed() {
            count += histogram[i]
            if count >= 100 { peak = i; break }
        }
        guard peak >= (redType ? 60 : 100) else { return nil }
        var mask = [UInt8](repeating: 0, count: 48)
        if !redType {
            // Compare spatial coverage of crossing bars in the two value
            // bands. Keep the center out of the comparison (often canceled).
            var cells = [Int](repeating: 0, count: 384)
            for y in y0..<y1 {
                let row = (y - y0) * 32 / height
                if row >= 8 && row < 24 { continue }
                for x in x0..<x1 where ink[y * size + x] * 5 >= peak * 3 {
                    cells[(row < 8 ? row : row - 16) * 24 + (x - x0) * 24 / width] += 1
                }
            }
            for i in cells.indices where cells[i] * 24 * 32 * 5 > width * height {
                mask[i / 8] |= 1 << (i % 8)
            }
            let top = mask.prefix(24).reduce(0) { $0 + $1.nonzeroBitCount }
            let bottom = mask.suffix(24).reduce(0) { $0 + $1.nonzeroBitCount }
            guard bottom >= 8 else { return nil }
            return Self(.darkBars, top, bottom, mask)
        }
        // Isolate the strongest line of red print, separate from the strikeouts.
        var rows = [Int](repeating: 0, count: size)
        for y in y0..<y1 {
            for x in x0..<x1 where ink[y * size + x] * 2 >= peak { rows[y] += 1 }
        }
        var start = 0, end = 0, total = 0, y = y0
        while y < y1 {
            if rows[y] < 2 { y += 1; continue }
            let first = y
            var last = y, mass = 0
            while y < y1 && y - last <= 3 {
                if rows[y] >= 2 { last = y; mass += rows[y] }
                y += 1
            }
            if mass > total { start = first; end = last + 1; total = mass }
        }
        guard total >= 160, (16...84).contains(end - start) else { return nil }
        var left = x1, right = x0
        for y in start..<end {
            for x in x0..<x1 where ink[y * size + x] * 2 >= peak {
                left = min(left, x)
                right = max(right, x + 1)
            }
        }
        guard (24...180).contains(right - left) else { return nil }
        var sums = [Int](repeating: 0, count: 384), samples = sums
        for y in start..<end {
            for x in left..<right {
                let i = (y - start) * 16 / (end - start) * 24 + (x - left) * 24 / (right - left)
                sums[i] += min(peak, ink[y * size + x])
                samples[i] += 1
            }
        }
        for i in sums.indices where sums[i] * 2 > samples[i] * peak {
            mask[i / 8] |= 1 << (i % 8)
        }
        return Self(.redType, (start - y0) * 255 / height, (end - y0) * 255 / height, mask)
    }
}

extension StampInk {
    enum DiagonalInk: String { case black, red }

    // A dark base or a reddish design can fill the frame. Require a narrow
    // rising band of the claimed ink across several sections of the stamp.
    // Neither an isolated postmark nor the absence of red establishes black.
    static func risingInk(in data: Data) -> DiagonalInk? {
        let side = 144
        guard let pixels = thumbnail(data, side: side) else { return nil }
        struct Band {
            var total = 0, diagonal = 0
            var sections = [Int](repeating: 0, count: 8)
            mutating func count(_ x: Int, _ y: Int) {
                total += 1
                if abs(x + y - 143) <= 18 {
                    diagonal += 1
                    sections[(x - 16) / 14] += 1
                }
            }
            var concentrated: Bool {
                (220...1500).contains(diagonal) && diagonal * 4 >= total * 3
                    && sections.filter { $0 >= 18 }.count >= 5
            }
        }
        var black = Band(), red = Band()
        for y in 16..<128 {
            for x in 16..<128 {
                let offset = (y * side + x) * 4
                let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
                let peak = max(r, g, b)
                if peak < 112 && peak - min(r, g, b) < 32 {
                    black.count(x, y)
                } else if r > 110 && r - max(g, b) > 55 && abs(g - b) < 58 {
                    red.count(x, y)
                }
            }
        }
        if black.concentrated && red.diagonal < 100 { return .black }
        if red.concentrated && black.diagonal < 100 { return .red }
        return nil
    }
}
