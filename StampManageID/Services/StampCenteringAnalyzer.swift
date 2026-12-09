import UIKit

enum StampCenteringAnalyzer {
    enum Issue: Error, Sendable {
        case unclearStampOutline
        case unclearDesign
        case clippedStamp
        case perspective
        case multipleStamps
    }

    enum Grade: Sendable {
        case average
        case fine
        case fineToVeryFine
        case veryFine
        case extremelyFine
        case superb
    }

    struct Measurement: Sendable {
        let left: CGFloat
        let right: CGFloat
        let top: CGFloat
        let bottom: CGFloat
        let grade: Grade?

        var leftPercent: Int { Int((100 * left / (left + right)).rounded()) }
        var rightPercent: Int { 100 - leftPercent }
        var topPercent: Int { Int((100 * top / (top + bottom)).rounded()) }
        var bottomPercent: Int { 100 - topPercent }
    }

    struct Analysis: Sendable {
        let image: UIImage
        let imageSize: CGSize
        let stampBounds: CGRect?
        let designBounds: CGRect?
        let issue: Issue?
        fileprivate let geometry: Geometry?
        fileprivate let sourceScale: CGFloat

        /// Bounds use working-image pixels with the origin in the upper-left corner.
        func measure(stampBounds: CGRect, designBounds: CGRect) -> Measurement? {
            switch issue {
            case .clippedStamp, .perspective, .multipleStamps:
                return nil
            case .unclearStampOutline, .unclearDesign, nil:
                break
            }

            guard CGRect(origin: .zero, size: imageSize).contains(stampBounds),
                  let margins = Margins(stamp: stampBounds, design: designBounds) else { return nil }

            // A manually drawn stamp outline provides ratios, but no verified edge profile.
            let grade = geometry.flatMap { geometry in
                geometry.frame == stampBounds ? geometry.grade(for: designBounds, margins: margins) : nil
            }
            return Measurement(left: margins.left / sourceScale, right: margins.right / sourceScale,
                               top: margins.top / sourceScale, bottom: margins.bottom / sourceScale, grade: grade)
        }
    }

    private enum ImageError: Error {
        case unreadableImage
    }

    static func analyze(_ image: UIImage) throws -> Analysis {
        try Task.checkCancellation()
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide.isFinite, longestSide > 0, image.size.width > 0, image.size.height > 0 else {
            throw ImageError.unreadableImage
        }

        // Match the sampling resolution of the website tool while bounding memory use on large scans.
        let sourceScale = min(1, 1440 / (longestSide * image.scale))
        let scale = image.scale * sourceScale
        let sourceSize = CGSize(width: max(1, (image.size.width * scale).rounded()),
                                height: max(1, (image.size.height * scale).rounded()))
        let source = render(size: sourceSize) { _ in
            image.draw(in: CGRect(origin: .zero, size: sourceSize))
        }
        let geometry: Geometry
        do {
            geometry = try register(Pixels(source))
        } catch let issue as Issue {
            return Analysis(image: source, imageSize: sourceSize, stampBounds: nil, designBounds: nil,
                            issue: issue, geometry: nil, sourceScale: sourceScale)
        }

        let straightened = render(size: geometry.imageSize) { context in
            context.translateBy(x: -geometry.origin.x, y: -geometry.origin.y)
            context.rotate(by: -geometry.rotation.angle)
            source.draw(at: .zero)
        }
        let design = try detectDesign(in: Pixels(straightened), geometry: geometry)
        return Analysis(image: straightened, imageSize: geometry.imageSize, stampBounds: geometry.frame,
                        designBounds: design, issue: design == nil ? .unclearDesign : nil,
                        geometry: geometry, sourceScale: sourceScale)
    }

    static func sampleImage() -> UIImage {
        render(size: CGSize(width: 740, height: 820)) { context in
            let paper = UIColor(red: 246 / 255, green: 235 / 255, blue: 214 / 255, alpha: 1).cgColor
            context.setFillColor(paper)
            context.fill(CGRect(x: 70, y: 70, width: 600, height: 680))

            context.setFillColor(background.cgColor)
            for x in stride(from: 90, to: 670, by: 40) {
                context.fillEllipse(in: CGRect(x: x - 12, y: 58, width: 24, height: 24))
                context.fillEllipse(in: CGRect(x: x - 12, y: 738, width: 24, height: 24))
            }
            for y in stride(from: 97, to: 750, by: 48) {
                context.fillEllipse(in: CGRect(x: 56, y: y - 14, width: 28, height: 28))
                context.fillEllipse(in: CGRect(x: 656, y: y - 14, width: 28, height: 28))
            }

            context.setFillColor(UIColor(red: 36 / 255, green: 89 / 255, blue: 77 / 255, alpha: 1).cgColor)
            context.fill(CGRect(x: 142, y: 169, width: 440, height: 500))
            context.setStrokeColor(paper)
            context.setLineWidth(3)
            context.stroke(CGRect(x: 162, y: 189, width: 400, height: 460))
            context.setFillColor(paper)
            context.fillEllipse(in: CGRect(x: 385, y: 269, width: 42, height: 42))
            context.addLines(between: [CGPoint(x: 192, y: 516), CGPoint(x: 322, y: 350),
                                       CGPoint(x: 381, y: 433), CGPoint(x: 424, y: 379),
                                       CGPoint(x: 532, y: 516)])
            context.closePath()
            context.fillPath()
        }
    }

    private static let background = UIColor(white: 37 / 255, alpha: 1)

    private static func render(size: CGSize, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(background.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            draw(context)
        }
    }

    private struct RGB {
        let red: Int
        let green: Int
        let blue: Int

        var brightness: Double { 0.2126 * Double(red) + 0.7152 * Double(green) + 0.0722 * Double(blue) }

        func distance(to color: RGB) -> Int {
            max(abs(red - color.red), abs(green - color.green), abs(blue - color.blue))
        }

        static func median(of colors: [RGB]) -> RGB {
            RGB(red: percentile(colors.map(\.red), at: 0.5),
                green: percentile(colors.map(\.green), at: 0.5),
                blue: percentile(colors.map(\.blue), at: 0.5))
        }
    }

    private struct Pixels {
        let width: Int
        let height: Int
        let rgba: [UInt8]

        init(_ image: UIImage) throws {
            guard let source = image.cgImage else { throw ImageError.unreadableImage }
            let width = source.width
            let height = source.height
            var data = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = data.withUnsafeMutableBytes { buffer in
                let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                             bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                             bitmapInfo: info) else { return false }
                context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { throw ImageError.unreadableImage }
            self.width = width
            self.height = height
            rgba = data
        }

        func color(at pixel: Int) -> RGB {
            let byte = pixel * 4
            return RGB(red: Int(rgba[byte]), green: Int(rgba[byte + 1]), blue: Int(rgba[byte + 2]))
        }

        func color(at point: CGPoint) -> RGB {
            color(at: Int(point.y) * width + Int(point.x))
        }
    }

    private struct Silhouette {
        let mask: [Bool]
        let outline: [CGPoint]
        let area: Int
    }

    private static func silhouette(for pixels: Pixels) throws -> Silhouette {
        let (width, height) = (pixels.width, pixels.height)
        let pixelCount = width * height
        let interval = max(1, max(width, height) / 180)
        var perimeter: [RGB] = []
        for x in stride(from: 0, to: width, by: interval) {
            perimeter.append(pixels.color(at: x))
            perimeter.append(pixels.color(at: (height - 1) * width + x))
        }
        for y in stride(from: 0, to: height, by: interval) {
            perimeter.append(pixels.color(at: y * width))
            perimeter.append(pixels.color(at: y * width + width - 1))
        }

        let background = RGB.median(of: perimeter)
        let noise = percentile(perimeter.map { $0.distance(to: background) }, at: 0.85)
        guard background.brightness <= 140, noise <= 34 else { throw Issue.unclearStampOutline }
        let threshold = max(28, Int(2.6 * Double(noise) + 10))
        var foreground = [Bool](repeating: false, count: pixelCount)
        for y in 0..<height {
            try Task.checkCancellation()
            for pixel in (y * width)..<((y + 1) * width) {
                foreground[pixel] = pixels.color(at: pixel).distance(to: background) > threshold
            }
        }

        // A single allocation serves every flood fill, including scans with scattered dust.
        var labels = [Int32](repeating: 0, count: pixelCount)
        var queue = [Int](repeating: 0, count: pixelCount)
        var label: Int32 = 0
        var largestLabel: Int32 = 0
        var largestArea = 0
        var secondArea = 0
        for start in 0..<pixelCount where foreground[start] && labels[start] == 0 {
            try Task.checkCancellation()
            label += 1
            labels[start] = label
            queue[0] = start
            var head = 0
            var tail = 1

            func visit(_ index: Int) {
                guard foreground[index], labels[index] == 0 else { return }
                labels[index] = label
                queue[tail] = index
                tail += 1
            }

            while head < tail {
                let pixel = queue[head]
                head += 1
                let x = pixel % width
                if x > 0 { visit(pixel - 1) }
                if x < width - 1 { visit(pixel + 1) }
                if pixel >= width { visit(pixel - width) }
                if pixel < pixelCount - width { visit(pixel + width) }
            }

            if tail > largestArea {
                largestLabel = label
                secondArea = largestArea
                largestArea = tail
            } else {
                secondArea = max(secondArea, tail)
            }
        }
        guard Double(largestArea) >= max(250, Double(pixelCount) * 0.018) else { throw Issue.unclearStampOutline }
        guard Double(secondArea) <= Double(largestArea) * 0.48 else { throw Issue.multipleStamps }

        var outline: [CGPoint] = []
        for y in 0..<height {
            try Task.checkCancellation()
            var first: Int?
            var last = 0
            for x in 0..<width {
                let index = y * width + x
                foreground[index] = labels[index] == largestLabel
                if foreground[index] {
                    first = first ?? x
                    last = x
                }
            }
            guard let first else { continue }
            guard first >= 2, last < width - 2, y >= 2, y < height - 2 else { throw Issue.clippedStamp }
            outline.append(CGPoint(x: CGFloat(first) + 0.5, y: CGFloat(y) + 0.5))
            outline.append(CGPoint(x: CGFloat(last) + 0.5, y: CGFloat(y) + 0.5))
        }
        return Silhouette(mask: foreground, outline: outline, area: largestArea)
    }

    fileprivate struct Rotation: Sendable {
        let angle: CGFloat
        let cosine: CGFloat
        let sine: CGFloat
        let bounds: CGRect

        init(degrees: CGFloat, outline: [CGPoint]) {
            angle = degrees * .pi / 180
            let cosine = cos(angle)
            let sine = sin(angle)
            self.cosine = cosine
            self.sine = sine
            var minX = CGFloat.infinity
            var minY = CGFloat.infinity
            var maxX = -CGFloat.infinity
            var maxY = -CGFloat.infinity
            for point in outline {
                let x = point.x * cosine + point.y * sine
                let y = point.y * cosine - point.x * sine
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
            bounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }

        var area: CGFloat { bounds.width * bounds.height }

        func sourcePoint(_ point: CGPoint, origin: CGPoint) -> CGPoint {
            let x = point.x + origin.x
            let y = point.y + origin.y
            return CGPoint(x: x * cosine - y * sine, y: x * sine + y * cosine)
        }
    }

    private enum Side: Int, CaseIterable {
        case top, bottom, left, right

        var isHorizontal: Bool { self == .top || self == .bottom }

        func point(on bounds: CGRect, position: CGFloat, depth: CGFloat) -> CGPoint {
            switch self {
            case .top: CGPoint(x: bounds.minX + position, y: bounds.minY + depth)
            case .bottom: CGPoint(x: bounds.minX + position, y: bounds.maxY - depth)
            case .left: CGPoint(x: bounds.minX + depth, y: bounds.minY + position)
            case .right: CGPoint(x: bounds.maxX - depth, y: bounds.minY + position)
            }
        }
    }

    fileprivate struct Margins {
        let left: CGFloat
        let right: CGFloat
        let top: CGFloat
        let bottom: CGFloat

        init?(stamp: CGRect, design: CGRect) {
            guard design.width >= 2, design.height >= 2, stamp.contains(design) else { return nil }
            left = design.minX - stamp.minX
            right = stamp.maxX - design.maxX
            top = design.minY - stamp.minY
            bottom = stamp.maxY - design.maxY
            guard left + right > 0, top + bottom > 0 else { return nil }
        }

        var minimum: CGFloat { min(left, right, top, bottom) }
    }

    fileprivate struct Geometry: Sendable {
        let bounds: CGRect
        let frame: CGRect
        let origin: CGPoint
        let rotation: Rotation
        let profiles: [[Int]]
        let imageSize: CGSize

        func grade(for design: CGRect, margins: Margins) -> Grade? {
            guard let fromBounds = Margins(stamp: bounds, design: design) else { return nil }
            let clearances = Side.allCases.map { side -> CGFloat in
                let profile = profiles[side.rawValue]
                let inset = CGFloat(profile.count) * 0.07
                let start = side.isHorizontal ? fromBounds.left : fromBounds.top
                let end = CGFloat(profile.count) - (side.isHorizontal ? fromBounds.right : fromBounds.bottom)
                let lower = Int(max(start, inset).rounded(.up))
                let upper = Int(min(end, CGFloat(profile.count) - inset).rounded(.down))
                let margin = [fromBounds.top, fromBounds.bottom, fromBounds.left, fromBounds.right][side.rawValue]
                guard lower < upper else { return margin }
                return margin - CGFloat(percentile(profile[lower..<upper], at: 0.88))
            }
            let horizontal = abs(margins.left / (margins.left + margins.right) - 0.5)
            let vertical = abs(margins.top / (margins.top + margins.bottom) - 0.5)
            let clearance = (clearances.min() ?? 0) / min(frame.width, frame.height)
            if clearance < -0.004 { return .average }
            if clearance < 0.014 || horizontal > 0.22 || vertical > 0.25 { return .fine }
            if clearance < 0.027 || horizontal > 0.13 || vertical > 0.18 { return .fineToVeryFine }
            if clearance < 0.034 || horizontal > 0.065 || vertical > 0.105 { return .veryFine }
            if horizontal <= 0.022 && vertical <= 0.025 && clearance >= 0.04 { return .superb }
            return .extremelyFine
        }
    }

    private static func register(_ pixels: Pixels) throws -> Geometry {
        let subject = try silhouette(for: pixels)
        var best = Rotation(degrees: 0, outline: subject.outline)

        func search(from start: CGFloat, to end: CGFloat, step: CGFloat) {
            for degrees in stride(from: start, through: end + 0.0001, by: step) {
                let candidate = Rotation(degrees: degrees, outline: subject.outline)
                if candidate.area < best.area { best = candidate }
            }
        }

        search(from: -45, to: 45, step: 2)
        let coarseDegrees = best.angle * 180 / .pi
        search(from: max(-45, coarseDegrees - 2), to: min(45, coarseDegrees + 2), step: 0.15)

        let width = best.bounds.width.rounded() + 1
        let height = best.bounds.height.rounded() + 1
        guard min(width, height) >= 32, CGFloat(subject.area) / (width * height) >= 0.52 else {
            throw Issue.unclearStampOutline
        }
        let trim = min(36, max(6, (min(width, height) * 0.07).rounded()))
        let bounds = CGRect(x: trim, y: trim, width: width, height: height)
        let origin = CGPoint(x: best.bounds.minX - trim - 0.5, y: best.bounds.minY - trim - 0.5)
        let profiles = Side.allCases.map { side in
            let length = Int(side.isHorizontal ? width : height)
            let depthLimit = Int((side.isHorizontal ? height : width) * 0.25)
            return (0..<length).map { position in
                for depth in -2..<depthLimit {
                    let point = side.point(on: bounds, position: CGFloat(position) + 0.5, depth: CGFloat(depth) + 0.5)
                    let source = best.sourcePoint(point, origin: origin)
                    if source.x >= 0, source.y >= 0, source.x < CGFloat(pixels.width), source.y < CGFloat(pixels.height),
                       subject.mask[Int(source.y) * pixels.width + Int(source.x)] {
                        return depth
                    }
                }
                return depthLimit
            }
        }

        for profile in profiles {
            let length = CGFloat(profile.count)
            let baselines = [0.12, 0.31, 0.50, 0.69].map { start in
                percentile(profile[Int(length * start)..<Int((length * (start + 0.18)).rounded(.up))], at: 0.25)
            }
            if CGFloat((baselines.max() ?? 0) - (baselines.min() ?? 0)) > max(5, length * 0.025) {
                throw Issue.perspective
            }
        }

        // Reference the typical tooth tip or cut edge so individual stray fibers do not move the frame.
        let insets = profiles.map { profile in
            let length = CGFloat(profile.count)
            return CGFloat(percentile(profile[Int(length * 0.12)..<Int((length * 0.88).rounded(.up))], at: 0.18))
        }
        let frame = CGRect(x: trim + insets[Side.left.rawValue], y: trim + insets[Side.top.rawValue],
                           width: width - insets[Side.left.rawValue] - insets[Side.right.rawValue],
                           height: height - insets[Side.top.rawValue] - insets[Side.bottom.rawValue])
        return Geometry(bounds: bounds, frame: frame, origin: origin, rotation: best, profiles: profiles,
                        imageSize: CGSize(width: width + 2 * trim, height: height + 2 * trim))
    }

    private static func detectDesign(in image: Pixels, geometry: Geometry) throws -> CGRect? {
        let bounds = geometry.bounds
        let profiles = geometry.profiles
        let marginGuard = max(2, Int((min(geometry.frame.width, geometry.frame.height) * 0.009).rounded()))
        var paperSamples: [RGB] = []
        for side in Side.allCases {
            let profile = profiles[side.rawValue]
            let length = CGFloat(profile.count)
            for position in stride(from: Int(length * 0.15), to: Int((length * 0.85).rounded(.up)), by: 3) {
                let point = side.point(on: bounds, position: CGFloat(position) + 0.5,
                                       depth: CGFloat(profile[position] + marginGuard) + 0.5)
                paperSamples.append(image.color(at: point))
            }
        }
        let paper = RGB.median(of: paperSamples)
        let variation = percentile(paperSamples.map { $0.distance(to: paper) }, at: 0.65)
        guard variation <= 42 else { return nil }
        let threshold = max(25, Int((Double(variation) * 2.6 + 12).rounded(.up)))
        let (width, height) = (Int(bounds.width), Int(bounds.height))
        var columns = [Int](repeating: 0, count: width)
        var rows = [Int](repeating: 0, count: height)
        for y in 0..<height {
            try Task.checkCancellation()
            let rowStart = (Int(bounds.minY) + y) * image.width + Int(bounds.minX)
            for x in 0..<width {
                guard y >= profiles[Side.top.rawValue][x] + marginGuard,
                      y < height - profiles[Side.bottom.rawValue][x] - marginGuard,
                      x >= profiles[Side.left.rawValue][y] + marginGuard,
                      x < width - profiles[Side.right.rawValue][y] - marginGuard,
                      image.color(at: rowStart + x).distance(to: paper) >= threshold else { continue }
                columns[x] += 1
                rows[y] += 1
            }
        }

        let horizontal = inkExtent(in: columns, crossLength: height)
        let vertical = inkExtent(in: rows, crossLength: width)
        let design = CGRect(x: Int(bounds.minX) + horizontal.lowerBound, y: Int(bounds.minY) + vertical.lowerBound,
                            width: horizontal.count, height: vertical.count)
        guard design.width >= geometry.frame.width * 0.35, design.height >= geometry.frame.height * 0.35,
              let margins = Margins(stamp: geometry.frame, design: design), margins.minimum >= CGFloat(marginGuard) else {
            return nil
        }
        return design
    }

    private static func inkExtent(in counts: [Int], crossLength: Int) -> Range<Int> {
        let minimum = max(3, Int((Double(crossLength) * 0.09).rounded(.up)),
                          Int((Double(percentile(counts, at: 0.78)) * 0.16).rounded(.up)))
        let strong = inkSpan(in: counts, minimum: minimum)
        if Double(strong.count) >= Double(counts.count) * 0.35 { return strong }

        // A thin printed frame can be continuous even with little ink between its parallel sides.
        let weak = inkSpan(in: counts, minimum: max(2, Int((Double(crossLength) * 0.014).rounded(.up))))
        let reach = max(4, Int((Double(counts.count) * 0.04).rounded()))
        let first = weak.lowerBound..<min(weak.upperBound, weak.lowerBound + reach)
        let last = max(weak.lowerBound, weak.upperBound - reach)..<weak.upperBound
        let anchored = counts[first].contains { $0 >= minimum } && counts[last].contains { $0 >= minimum }
        return anchored ? weak : strong
    }

    private static func inkSpan(in counts: [Int], minimum: Int) -> Range<Int> {
        let bridge = max(3, Int((Double(counts.count) * 0.045).rounded()))
        var best = 0..<0
        var start = 0
        var previous = -bridge - 1
        for index in counts.indices where counts[index] >= minimum {
            if index - previous > bridge { start = index }
            if index + 1 - start > best.count { best = start..<(index + 1) }
            previous = index
        }
        return best
    }

    private static func percentile<Values: Collection>(_ values: Values, at fraction: Double) -> Values.Element
    where Values.Element: Comparable {
        let sorted = values.sorted()
        return sorted[Int(Double(sorted.count - 1) * fraction)]
    }
}
