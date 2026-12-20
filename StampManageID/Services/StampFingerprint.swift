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

    static func windows(_ image: Data) throws -> [Bits] {
        let sums = try integral(image)
        var axes = [Axis]()
        for size in stride(from: 76, through: 148, by: 8) {
            let radius = min(28, (side - size) / 2)
            for center in stride(from: 80 - (radius / 4) * 4, through: 80 + radius, by: 4) {
                axes.append(Axis(center, size))
            }
        }
        var cells = [Int](repeating: 0, count: 18 * 18)
        var result = [Bits]()
        result.reserveCapacity(axes.count * axes.count)
        for y in axes {
            if Task.isCancelled { return [] }
            for x in axes { result.append(signature(sums, x, y, &cells)) }
        }
        return result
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

    static func measure(_ data: Data) -> StampInk? {
        let settings = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 144] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, settings),
              min(image.width, image.height) >= 48,
              let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let side = 72
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let ok = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4, space: cs,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard ok else { return nil }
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
    enum Kind: UInt8 { case redType = 1, darkBars }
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

    private static let size = 256
    static func measure(_ data: Data) -> Self? {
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
