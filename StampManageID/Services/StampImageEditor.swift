import CoreGraphics
import CoreVideo
import UIKit
import Vision

/// Holds the exact JPEG the collector reviewed, without retaining a decoded image.
final class SavedStampCrop: Sendable {
    let previewURL: URL
    private let source: URL
    private let revision: Revision

    private struct Revision: Equatable, Sendable {
        let inode: UInt64
        let size: UInt64
        let modified: Date

        init(at url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let inode = attributes[.systemFileNumber] as? UInt64,
                  let size = attributes[.size] as? UInt64,
                  let modified = attributes[.modificationDate] as? Date else { throw CocoaError(.fileReadUnknown) }
            self.inode = inode
            self.size = size
            self.modified = modified
        }
    }

    private init(source: URL, revision: Revision, previewURL: URL) {
        self.source = source
        self.revision = revision
        self.previewURL = previewURL
    }

    deinit { ImageStorage.deleteTemporaryFile(at: previewURL) }

    @concurrent
    static func prepare(at source: URL) async throws -> SavedStampCrop? {
        try autoreleasepool {
            try Task.checkCancellation()
            let revision = try Revision(at: source)
            guard let image = UIImage(contentsOfFile: source.path) else { throw CocoaError(.fileReadCorruptFile) }
            let framed = StampImageEditor.automaticallyFramed(image)
            try Task.checkCancellation()
            guard let framed else { return nil }
            let preview = try ImageStorage.saveTemporaryJPEG(ImageStorage.storedJPEGData(for: framed))
            let crop = SavedStampCrop(source: source, revision: revision, previewURL: preview)
            try Task.checkCancellation()
            return crop
        }
    }

    @concurrent
    func save() async throws {
        try Task.checkCancellation()
        let data = try Data(contentsOf: previewURL)
        // A later edit or deletion takes precedence over an outstanding preview.
        guard try Revision(at: source) == revision else { throw CocoaError(.fileWriteUnknown) }
        try Task.checkCancellation()
        try data.write(to: source, options: .atomic)
    }
}

enum StampImageEditor {
    static func flip(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().flippedHorizontally()
    }

    static func rotate90(_ image: UIImage) -> UIImage {
        rotateRight(image)
    }

    static func rotateLeft(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().rotated(radians: -.pi / 2)
    }

    static func rotateRight(_ image: UIImage) -> UIImage {
        image.normalizedForStampEditing().rotated(radians: .pi / 2)
    }

    static func straighten(_ image: UIImage) -> UIImage {
        let normalizedImage = image.normalizedForStampEditing()
        guard let angle = straighteningAngle(for: normalizedImage), abs(angle) > 0.6 else {
            return normalizedImage
        }
        return normalizedImage.rotated(radians: angle * .pi / 180)
    }

    static func crop(_ image: UIImage) -> UIImage {
        let normalizedImage = image.normalizedForStampEditing()
        guard let cropRect = foregroundCropRect(for: normalizedImage) else {
            return normalizedImage
        }
        return normalizedImage.cropped(to: cropRect) ?? normalizedImage
    }

    @concurrent
    static func straightenAndCrop(_ image: UIImage) async -> UIImage {
        automaticallyFramed(image) ?? image
    }

    /// Return nil when there isn't a reliable single stamp to frame. Render
    /// directly from the original pixels so the perforations stay sharp.
    static func automaticallyFramed(_ image: UIImage) -> UIImage? {
        autoreleasepool {
            guard !Task.isCancelled, let original = image.normalizedForStampEditing().cgImage,
                  let quad = StampCenteringAnalyzer.singleStampOutline(in: original),
                  !Task.isCancelled else { return nil }
            return quad.padded(by: 0.035).perspectiveCorrected(in: original)
        }
    }

    /// Prepares a stamp photo for eBay/HipStamp/social infographics:
    /// optionally replaces the messy background outside the stamp perforations with pure pitch black (#000000)
    /// and/or tightly auto-crops the image so the stamp fills ~90% of the frame.
    static func prepareForInfographic(
        _ image: UIImage,
        tightCrop: Bool,
        pitchBlackBackground: Bool
    ) -> UIImage {
        let normalized = image.normalizedForStampEditing()
        guard tightCrop || pitchBlackBackground else { return normalized }

        let workImage = normalized.resizedForStampEditing(maxDimension: 1600)
        guard let cg = workImage.cgImage else { return normalized }
        let width = cg.width
        let height = cg.height
        guard width >= 24, height >= 24 else { return normalized }

        guard let rgba = extractSRGBBytes(from: cg, width: width, height: height) else { return normalized }

        // 1. Obtain foreground alpha mask (0...255): prefer iOS 17+ Neural Engine Vision subject mask,
        //    falling back seamlessly to fast CPU exterior flood-fill segmentation.
        let alphaMask: [UInt8]
        if let visionAlpha = visionForegroundAlphaMask(for: cg, width: width, height: height) {
            alphaMask = visionAlpha
        } else if let cpuAlpha = cpuExteriorFloodAlphaMask(rgba: rgba, width: width, height: height) {
            alphaMask = cpuAlpha
        } else {
            return normalized
        }

        // 2. Find tight bounding box of the stamp foreground (alpha >= 128)
        var minX = width, maxX = 0, minY = height, maxY = 0
        var fgCount = 0
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where alphaMask[row + x] >= 128 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                fgCount += 1
            }
        }

        let totalPixels = width * height
        guard fgCount >= totalPixels / 25,
              maxX - minX >= 16,
              maxY - minY >= 16 else {
            return normalized
        }

        // 3. Apply pitch-black background compositing if requested
        var processedRGBA = rgba
        if pitchBlackBackground {
            for i in 0..<totalPixels {
                let a = Int(alphaMask[i])
                let byte = i * 4
                if a == 0 {
                    processedRGBA[byte] = 0
                    processedRGBA[byte + 1] = 0
                    processedRGBA[byte + 2] = 0
                    processedRGBA[byte + 3] = 255
                } else if a < 255 {
                    processedRGBA[byte] = UInt8((Int(rgba[byte]) * a) / 255)
                    processedRGBA[byte + 1] = UInt8((Int(rgba[byte + 1]) * a) / 255)
                    processedRGBA[byte + 2] = UInt8((Int(rgba[byte + 2]) * a) / 255)
                    processedRGBA[byte + 3] = 255
                } else {
                    processedRGBA[byte + 3] = 255
                }
            }
        }

        // 4. Compute output dimensions (tight symmetrical crop or original size)
        let stampW = maxX - minX + 1
        let stampH = maxY - minY + 1
        let outW: Int
        let outH: Int
        let offsetX: Int
        let offsetY: Int

        if tightCrop {
            let pad = max(10, Int((Double(min(stampW, stampH)) * 0.045).rounded()))
            if pitchBlackBackground {
                // Symmetrical pitch-black collar so the stamp sits dead center with zero clipped perf tips
                outW = stampW + pad * 2
                outH = stampH + pad * 2
                offsetX = minX - pad
                offsetY = minY - pad
            } else {
                let cMinX = max(0, minX - pad)
                let cMaxX = min(width - 1, maxX + pad)
                let cMinY = max(0, minY - pad)
                let cMaxY = min(height - 1, maxY + pad)
                outW = cMaxX - cMinX + 1
                outH = cMaxY - cMinY + 1
                offsetX = cMinX
                offsetY = cMinY
            }
        } else {
            outW = width
            outH = height
            offsetX = 0
            offsetY = 0
        }

        var outBytes = [UInt8](repeating: 0, count: outW * outH * 4)
        for y in 0..<outH {
            let sy = offsetY + y
            let dstRow = y * outW * 4
            for x in 0..<outW {
                let sx = offsetX + x
                let dst = dstRow + x * 4
                if sx >= 0, sx < width, sy >= 0, sy < height {
                    let src = (sy * width + sx) * 4
                    outBytes[dst] = processedRGBA[src]
                    outBytes[dst + 1] = processedRGBA[src + 1]
                    outBytes[dst + 2] = processedRGBA[src + 2]
                    outBytes[dst + 3] = 255
                } else {
                    outBytes[dst] = 0
                    outBytes[dst + 1] = 0
                    outBytes[dst + 2] = 0
                    outBytes[dst + 3] = 255
                }
            }
        }

        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(outBytes) as CFData),
              let outCG = CGImage(
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: outW * 4,
                space: space,
                bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return normalized
        }
        return UIImage(cgImage: outCG, scale: 1, orientation: .up)
    }

    private static func extractSRGBBytes(from cgImage: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: buf.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: info
                  ) else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }

    private static func visionForegroundAlphaMask(for cgImage: CGImage, width: Int, height: Int) -> [UInt8]? {
        guard #available(iOS 17.0, *) else { return nil }
        do {
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            guard let observation = request.results?.first,
                  !observation.allInstances.isEmpty else {
                return nil
            }
            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
            CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }

            let mW = CVPixelBufferGetWidth(maskBuffer)
            let mH = CVPixelBufferGetHeight(maskBuffer)
            let bytesPerRow = CVPixelBufferGetBytesPerRow(maskBuffer)
            guard let base = CVPixelBufferGetBaseAddress(maskBuffer), mW > 0, mH > 0 else { return nil }

            let pixelFormat = CVPixelBufferGetPixelFormatType(maskBuffer)
            var alpha = [UInt8](repeating: 0, count: width * height)
            var fgCount = 0

            for y in 0..<height {
                let sy = min(mH - 1, (y * mH) / height)
                let rowPtr = base.advanced(by: sy * bytesPerRow)
                let dstRow = y * width
                for x in 0..<width {
                    let sx = min(mW - 1, (x * mW) / width)
                    let rawVal: Float
                    if pixelFormat == kCVPixelFormatType_OneComponent32Float {
                        rawVal = rowPtr.assumingMemoryBound(to: Float.self)[sx]
                    } else {
                        rawVal = Float(rowPtr.assumingMemoryBound(to: UInt8.self)[sx]) / 255.0
                    }
                    // Crisp ramp keeps perf tips sharp while eliminating background haze
                    let clamped: Float
                    if rawVal <= 0.22 {
                        clamped = 0
                    } else if rawVal >= 0.72 {
                        clamped = 1
                    } else {
                        clamped = (rawVal - 0.22) / 0.50
                    }
                    let u8 = UInt8(clamping: Int((clamped * 255).rounded()))
                    alpha[dstRow + x] = u8
                    if u8 >= 128 { fgCount += 1 }
                }
            }

            let coverage = Double(fgCount) / Double(width * height)
            guard coverage >= 0.08 && coverage <= 0.96 else { return nil }
            return alpha
        } catch {
            return nil
        }
    }

    /// Fast CPU exterior flood-fill segmentation fallback for textured/solid backgrounds
    /// (preserves all interior dark stamp ink & cancels by flooding strictly from the outer border).
    private static func cpuExteriorFloodAlphaMask(rgba: [UInt8], width: Int, height: Int) -> [UInt8]? {
        let count = width * height
        func rgb(_ idx: Int) -> (Int, Int, Int) {
            let b = idx * 4
            return (Int(rgba[b]), Int(rgba[b + 1]), Int(rgba[b + 2]))
        }
        func dist(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
            max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
        }
        func lum(_ c: (Int, Int, Int)) -> Double {
            0.2126 * Double(c.0) + 0.7152 * Double(c.1) + 0.0722 * Double(c.2)
        }

        // Sample border pixels and isolate the dominant background cluster
        var perim: [(Int, Int, Int)] = []
        let step = max(1, max(width, height) / 140)
        for x in stride(from: 0, to: width, by: step) {
            perim.append(rgb(x))
            perim.append(rgb((height - 1) * width + x))
        }
        for y in stride(from: 0, to: height, by: step) {
            perim.append(rgb(y * width))
            perim.append(rgb(y * width + width - 1))
        }
        guard !perim.isEmpty else { return nil }

        let sortedByLum = perim.sorted { lum($0) < lum($1) }
        let medianLum = lum(sortedByLum[sortedByLum.count / 2])
        let dominantBand: [(Int, Int, Int)]
        if medianLum <= 145 {
            dominantBand = Array(sortedByLum.prefix(max(4, sortedByLum.count * 55 / 100)))
        } else {
            dominantBand = Array(sortedByLum.suffix(max(4, sortedByLum.count * 55 / 100)))
        }
        let bgR = dominantBand.map(\.0).sorted()[dominantBand.count / 2]
        let bgG = dominantBand.map(\.1).sorted()[dominantBand.count / 2]
        let bgB = dominantBand.map(\.2).sorted()[dominantBand.count / 2]
        let bg = (bgR, bgG, bgB)

        let dists = dominantBand.map { dist($0, bg) }.sorted()
        let noise = dists[Int(Double(dists.count - 1) * 0.85)]
        let bgTol = min(56, max(20, Int(Double(noise) * 2.2 + 12)))
        let edgeBarrier = max(22, Int(Double(noise) * 1.8 + 14))

        var isExterior = [Bool](repeating: false, count: count)
        var queue = [Int](repeating: 0, count: count)
        var head = 0
        var tail = 0

        func seed(_ idx: Int) {
            guard !isExterior[idx], dist(rgb(idx), bg) <= bgTol + 10 else { return }
            isExterior[idx] = true
            queue[tail] = idx
            tail += 1
        }
        for x in 0..<width { seed(x); seed((height - 1) * width + x) }
        for y in 0..<height { seed(y * width); seed(y * width + width - 1) }

        while head < tail {
            let p = queue[head]
            head += 1
            let pColor = rgb(p)
            let x = p % width

            func stepTo(_ n: Int) {
                guard !isExterior[n] else { return }
                let nColor = rgb(n)
                guard dist(nColor, bg) <= bgTol, dist(nColor, pColor) <= edgeBarrier else { return }
                isExterior[n] = true
                queue[tail] = n
                tail += 1
            }
            if x > 0 { stepTo(p - 1) }
            if x < width - 1 { stepTo(p + 1) }
            if p >= width { stepTo(p - width) }
            if p < count - width { stepTo(p + width) }
        }

        // Keep only the largest foreground connected component (drops stray dust specks on the desk/stockbook!)
        var labels = [Int32](repeating: 0, count: count)
        var currentLabel: Int32 = 0
        var bestLabel: Int32 = 0
        var bestArea = 0

        for start in 0..<count where !isExterior[start] && labels[start] == 0 {
            currentLabel += 1
            labels[start] = currentLabel
            queue[0] = start
            var h = 0, t = 1
            while h < t {
                let p = queue[h]; h += 1
                let x = p % width
                func visit(_ n: Int) {
                    guard !isExterior[n], labels[n] == 0 else { return }
                    labels[n] = currentLabel
                    queue[t] = n
                    t += 1
                }
                if x > 0 { visit(p - 1) }
                if x < width - 1 { visit(p + 1) }
                if p >= width { visit(p - width) }
                if p < count - width { visit(p + width) }
            }
            if t > bestArea {
                bestArea = t
                bestLabel = currentLabel
            }
        }

        let coverage = Double(bestArea) / Double(count)
        guard bestLabel > 0, coverage >= 0.08, coverage <= 0.98 else { return nil }

        // Smooth 3x3 edge anti-aliasing so perf teeth blend naturally onto pitch black
        var hardMask = [UInt8](repeating: 0, count: count)
        for i in 0..<count where labels[i] == bestLabel { hardMask[i] = 255 }

        var smoothAlpha = hardMask
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let idx = row + x
                // Only soften boundary pixels (keep solid interior 255 and solid exterior 0 untouched)
                let center = hardMask[idx]
                let n = hardMask[idx - width]
                let s = hardMask[idx + width]
                let w = hardMask[idx - 1]
                let e = hardMask[idx + 1]
                if center != n || center != s || center != w || center != e {
                    let sum = Int(center) * 2 + Int(n) + Int(s) + Int(w) + Int(e)
                    smoothAlpha[idx] = UInt8(sum / 6)
                }
            }
        }
        return smoothAlpha
    }

    private static func straighteningAngle(for image: UIImage) -> CGFloat? {
        let analysisImage = image.resizedForStampEditing(maxDimension: 900)
        guard let imageData = RGBAStampImageData(image: analysisImage) else { return nil }
        let mask = stampMask(from: imageData)
        guard let component = largestComponent(in: mask, width: imageData.width, height: imageData.height) else { return nil }

        let points = sampledPoints(from: mask, component: component, width: imageData.width, height: imageData.height)
        guard points.count >= 20 else { return nil }

        let center = CGPoint(
            x: points.reduce(0) { $0 + $1.x } / CGFloat(points.count),
            y: points.reduce(0) { $0 + $1.y } / CGFloat(points.count)
        )

        var bestAngle: CGFloat = 0
        var bestArea = CGFloat.greatestFiniteMagnitude
        var angle: CGFloat = -45
        while angle <= 45 {
            let area = rotatedBoundingArea(points: points, center: center, degrees: angle)
            if area < bestArea {
                bestArea = area
                bestAngle = angle
            }
            angle += 0.5
        }

        return bestAngle
    }

    private static func foregroundCropRect(for image: UIImage) -> CGRect? {
        let analysisImage = image.resizedForStampEditing(maxDimension: 900)
        guard let imageData = RGBAStampImageData(image: analysisImage) else { return nil }
        let mask = stampMask(from: imageData)
        guard let component = largestComponent(in: mask, width: imageData.width, height: imageData.height) else { return nil }

        let imageArea = CGFloat(imageData.width * imageData.height)
        guard (component.rect.width * component.rect.height) / imageArea >= 0.08 else { return nil }

        let padding = max(8, min(component.rect.width, component.rect.height) * 0.05)
        let paddedRect = component.rect.insetBy(dx: -padding, dy: -padding).clamped(to: CGSize(width: imageData.width, height: imageData.height))
        let scaleX = image.size.width / CGFloat(imageData.width)
        let scaleY = image.size.height / CGFloat(imageData.height)
        return CGRect(
            x: paddedRect.minX * scaleX,
            y: paddedRect.minY * scaleY,
            width: paddedRect.width * scaleX,
            height: paddedRect.height * scaleY
        ).integral.clamped(to: image.size)
    }

    private static func stampMask(from imageData: RGBAStampImageData) -> [Bool] {
        let backgroundColor = imageData.averageBorderColor()
        let globalLuminance = imageData.averageLuminance()
        let threshold = max(32, backgroundColor.noiseFloor + 16)
        var mask = Array(repeating: false, count: imageData.width * imageData.height)

        for index in mask.indices {
            let color = imageData.color(at: index)
            let distance = color.distance(to: backgroundColor)
            let luminanceDelta = abs(color.luminance - backgroundColor.luminance)
            let cplusplusBlackWhiteSignal = color.luminance > globalLuminance
            mask[index] = distance > threshold || luminanceDelta > 30 || cplusplusBlackWhiteSignal
        }

        return dilated(mask, width: imageData.width, height: imageData.height, radius: 1)
    }

    private static func sampledPoints(from mask: [Bool], component: StampImageComponent, width: Int, height: Int) -> [CGPoint] {
        let sampleStep = max(1, min(width, height) / 240)
        var points: [CGPoint] = []
        let minX = max(0, Int(component.rect.minX))
        let maxX = min(width - 1, Int(component.rect.maxX))
        let minY = max(0, Int(component.rect.minY))
        let maxY = min(height - 1, Int(component.rect.maxY))

        for y in stride(from: minY, through: maxY, by: sampleStep) {
            for x in stride(from: minX, through: maxX, by: sampleStep) {
                guard mask[y * width + x] else { continue }
                if isMaskBoundary(mask: mask, x: x, y: y, width: width, height: height) {
                    points.append(CGPoint(x: x, y: y))
                }
            }
        }

        return points
    }

    private static func isMaskBoundary(mask: [Bool], x: Int, y: Int, width: Int, height: Int) -> Bool {
        let neighbors = [
            (x - 1, y),
            (x + 1, y),
            (x, y - 1),
            (x, y + 1)
        ]
        for (neighborX, neighborY) in neighbors {
            guard neighborX >= 0, neighborX < width, neighborY >= 0, neighborY < height else { return true }
            if !mask[neighborY * width + neighborX] {
                return true
            }
        }
        return false
    }

    private static func rotatedBoundingArea(points: [CGPoint], center: CGPoint, degrees: CGFloat) -> CGFloat {
        let radians = degrees * .pi / 180
        let cosine = cos(radians)
        let sine = sin(radians)
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for point in points {
            let x = point.x - center.x
            let y = point.y - center.y
            let rotatedX = center.x + (cosine * x) - (sine * y)
            let rotatedY = center.y + (sine * x) + (cosine * y)
            minX = min(minX, rotatedX)
            minY = min(minY, rotatedY)
            maxX = max(maxX, rotatedX)
            maxY = max(maxY, rotatedY)
        }

        return max(1, maxX - minX) * max(1, maxY - minY)
    }

    private static func dilated(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        var output = mask
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                let minY = max(0, y - radius)
                let maxY = min(height - 1, y + radius)
                let minX = max(0, x - radius)
                let maxX = min(width - 1, x + radius)
                for neighborY in minY...maxY {
                    for neighborX in minX...maxX {
                        output[neighborY * width + neighborX] = true
                    }
                }
            }
        }
        return output
    }

    private static func largestComponent(in mask: [Bool], width: Int, height: Int) -> StampImageComponent? {
        var visited = Array(repeating: false, count: mask.count)
        var bestComponent: StampImageComponent?
        let minimumPixels = max(120, (width * height) / 350)

        for index in mask.indices where mask[index] && !visited[index] {
            var stack = [index]
            visited[index] = true
            var count = 0
            var minX = width
            var minY = height
            var maxX = 0
            var maxY = 0

            while let current = stack.popLast() {
                count += 1
                let x = current % width
                let y = current / width
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)

                let neighbors = [current - 1, current + 1, current - width, current + width]
                for neighbor in neighbors where neighbor >= 0 && neighbor < mask.count && !visited[neighbor] && mask[neighbor] {
                    let neighborX = neighbor % width
                    if abs(neighborX - x) <= 1 {
                        visited[neighbor] = true
                        stack.append(neighbor)
                    }
                }
            }

            guard count >= minimumPixels else { continue }
            let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            let component = StampImageComponent(rect: rect, pixelCount: count)
            if bestComponent == nil || component.pixelCount > bestComponent!.pixelCount {
                bestComponent = component
            }
        }

        return bestComponent
    }
}

private struct StampImageComponent {
    let rect: CGRect
    let pixelCount: Int
}

private struct StampPixelColor {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    var luminance: CGFloat {
        (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
    }

    var saturation: CGFloat {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        guard maximum > 0 else { return 0 }
        return (maximum - minimum) / maximum
    }

    var noiseFloor: CGFloat {
        max(18, saturation * 80)
    }

    func distance(to other: StampPixelColor) -> CGFloat {
        let redDelta = red - other.red
        let greenDelta = green - other.green
        let blueDelta = blue - other.blue
        return sqrt((redDelta * redDelta) + (greenDelta * greenDelta) + (blueDelta * blueDelta))
    }
}

private struct RGBAStampImageData {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(image: UIImage) {
        guard let cgImage = image.cgImage else { return nil }
        width = cgImage.width
        height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var data = Array(repeating: UInt8(0), count: height * bytesPerRow)
        guard let context = CGContext(
            data: &data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = data
    }

    func color(at index: Int) -> StampPixelColor {
        let offset = index * 4
        return StampPixelColor(
            red: CGFloat(bytes[offset]),
            green: CGFloat(bytes[offset + 1]),
            blue: CGFloat(bytes[offset + 2])
        )
    }

    func averageLuminance() -> CGFloat {
        guard width > 0, height > 0 else { return 128 }
        var sum: CGFloat = 0
        for index in 0..<(width * height) {
            sum += color(at: index).luminance
        }
        return sum / CGFloat(width * height)
    }

    func averageBorderColor() -> StampPixelColor {
        let inset = max(4, min(width, height) / 18)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var count: CGFloat = 0

        for y in 0..<height {
            for x in 0..<width where x < inset || x >= width - inset || y < inset || y >= height - inset {
                let color = color(at: y * width + x)
                red += color.red
                green += color.green
                blue += color.blue
                count += 1
            }
        }

        guard count > 0 else { return StampPixelColor(red: 0, green: 0, blue: 0) }
        return StampPixelColor(red: red / count, green: green / count, blue: blue / count)
    }
}

private extension CGRect {
    func clamped(to size: CGSize) -> CGRect {
        let clampedX = max(0, min(origin.x, size.width))
        let clampedY = max(0, min(origin.y, size.height))
        let maxWidth = max(0, size.width - clampedX)
        let maxHeight = max(0, size.height - clampedY)
        return CGRect(
            x: clampedX,
            y: clampedY,
            width: max(1, min(width, maxWidth)),
            height: max(1, min(height, maxHeight))
        )
    }
}

extension UIImage {
    func resizedForStampEditing(maxDimension: CGFloat) -> UIImage {
        let longestSide = max(size.width, size.height)
        guard longestSide > maxDimension else { return self }

        let scaleRatio = maxDimension / longestSide
        let targetSize = CGSize(width: size.width * scaleRatio, height: size.height * scaleRatio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

private extension UIImage {
    func normalizedForStampEditing() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func rotated(radians: CGFloat) -> UIImage {
        let rotatedBounds = CGRect(origin: .zero, size: size)
            .applying(CGAffineTransform(rotationAngle: radians))
            .integral
        let outputSize = CGSize(width: abs(rotatedBounds.width), height: abs(rotatedBounds.height))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: outputSize.width / 2, y: outputSize.height / 2)
            cgContext.rotate(by: radians)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }

    func flippedHorizontally() -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: size.width, y: 0)
            cgContext.scaleBy(x: -1, y: 1)
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func cropped(to rect: CGRect) -> UIImage? {
        guard let cgImage else { return nil }
        let scaleAdjustedRect = CGRect(
            x: rect.origin.x * scale,
            y: rect.origin.y * scale,
            width: rect.size.width * scale,
            height: rect.size.height * scale
        ).integral
        guard let croppedCGImage = cgImage.cropping(to: scaleAdjustedRect) else { return nil }
        return UIImage(cgImage: croppedCGImage, scale: scale, orientation: .up)
    }
}
