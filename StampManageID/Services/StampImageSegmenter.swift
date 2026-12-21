import CoreGraphics
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

enum StampImageSegmenter {
    /// Return separate whole stamps for Bulk ID. Ignore cut-off stamps on album pages
    /// and keep a single piece of paper intact even when it contains multiple designs.
    static func automaticallySeparatedImages(from image: UIImage) throws -> [UIImage] {
        try autoreleasepool {
            try Task.checkCancellation()
            let original = image.normalizedForSegmentation()
            let source = original.resizedForSegmentation(maxDimension: segmentationMaxDimension)
            guard let cgImage = source.cgImage, let page = SeparatorPage(image: cgImage, cameraBackdrop: true) else { return [] }
            let album = try page.albumCrops(from: source, original: original)
            if album.count >= 2 { return album }

            let components = connectedComponents(in: page.closedMask, width: page.width, height: page.height)
            let minimumSide = max(18, CGFloat(min(page.width, page.height)) * 0.07)
            let photoArea = CGFloat(page.width * page.height)
            let regions = components.compactMap { component -> CGRect? in
                let rect = component.rect
                guard min(rect.width, rect.height) >= minimumSide,
                      rect.area >= photoArea * 0.009,
                      rect.minX > 1, rect.minY > 1,
                      rect.maxX < CGFloat(page.width - 1), rect.maxY < CGFloat(page.height - 1),
                      (0.32...3.1).contains(rect.width / rect.height),
                      CGFloat(component.area) / rect.area >= 0.46 else { return nil }
                return rect
            }
            try Task.checkCancellation()
            let quads = separatorRectangles(in: cgImage)
            let sourceScale = CGAffineTransform(scaleX: page.sourceScaleX, y: page.sourceScaleY)
            let sourceBounds = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
            // Region labeling can merge a stamp into a similarly colored patch of background.
            // In that case, accept quadrilaterals with foreground just inside their edges and
            // camera backdrop just outside. This rejects most decorative frames inside a stamp.
            let outlines = quads.filter { quad in
                let box = quad.bounds
                return box.area >= sourceBounds.area * 0.009 && box.area <= sourceBounds.area * 0.84
                    && sourceBounds.contains(box) && page.hasStampBorder(quad)
            }.sorted { $0.bounds.area > $1.bounds.area }
            var distinct: [StampQuad] = []
            for quad in outlines where !distinct.contains(where: { $0.bounds.intersectionRatio(with: quad.bounds) > 0.35 }) {
                distinct.append(quad)
            }
            // A faint stamp can have a complete foreground silhouette but no Vision rectangle.
            // Keep such unmatched silhouettes, without counting the printed frame as a second stamp.
            let silhouetteBoxes = regions.map { $0.applying(sourceScale) }.filter { box in
                !distinct.contains { $0.bounds.intersectionRatio(with: box) > 0.35 }
            }
            let boxes = distinct.map(\.bounds) + silhouetteBoxes
            guard (2...maximumStampSegments).contains(boxes.count),
                  !hasEnclosingOutline(around: boxes, in: quads, sourceBounds: sourceBounds) else { return [] }
            let inverse = sourceScale.inverted()
            let sampleBoxes = boxes.map { $0.applying(inverse).integral.intersection(CGRect(x: 0, y: 0, width: page.width, height: page.height)) }
            var crops: [UIImage] = []
            for box in separatorReadingOrder(boxes) {
                try Task.checkCancellation()
                if let quad = distinct.first(where: { $0.bounds == box }) {
                    // Preserve perforations while excluding neighboring stamps.
                    var crop: UIImage?
                    for margin in [0.04, 0.02, 0.0] {
                        let padded = quad.padded(by: margin)
                        guard padded.corners.allSatisfy(sourceBounds.contains),
                              boxes.allSatisfy({ $0 == box || !padded.bounds.intersects($0) }) else { continue }
                        crop = padded.perspectiveCorrected(in: cgImage)
                            ?? cgImage.cropping(to: padded.bounds.integral).map { UIImage(cgImage: $0) }
                        if crop != nil { break }
                    }
                    guard let crop else { return [] }
                    crops.append(crop)
                } else {
                    guard let index = boxes.firstIndex(of: box),
                          let crop = page.cutout(sampleBoxes[index], among: sampleBoxes, rectangles: quads, from: cgImage) else { return [] }
                    crops.append(crop)
                }
            }
            return crops
        }
    }

    private static func hasEnclosingOutline(around boxes: [CGRect], in quads: [StampQuad], sourceBounds: CGRect) -> Bool {
        // Two illustrations within one enclosing stamp are not two separate stamps.
        quads.contains { quad in
            let enclosed = boxes.filter { quad.contains([$0.center]) && quad.bounds.intersection($0).area > $0.area * 0.85 }
            return enclosed.count >= 2 && quad.bounds.area < sourceBounds.area * 0.9
        }
    }

    static func images(from image: UIImage) throws -> [UIImage] {
        try autoreleasepool {
            try croppedStampImages(from: image).map(\.image)
        }
    }

    static func separatedImages(from image: UIImage) throws -> [UIImage] {
        try autoreleasepool {
            try Task.checkCancellation()
            let source = image.normalizedForSegmentation().resizedForSegmentation(maxDimension: segmentationMaxDimension)
            guard let cgImage = source.cgImage, let page = SeparatorPage(image: cgImage) else { return [] }

            let components = connectedComponents(in: page.closedMask, width: page.width, height: page.height)
            let regions = page.stampRegions(components)
            guard regions.count >= 2 else { return [] }

            let rows = separatorReadingOrder(regions)
            let rectangles = separatorRectangles(in: cgImage)
            let cutouts = try rows.compactMap { rect in
                try Task.checkCancellation()
                return page.cutout(rect, among: rows, rectangles: rectangles, from: cgImage)
            }
            return cutouts.count >= 2 ? cutouts : []
        }
    }

    private static func separatorRectangles(in image: CGImage) -> [StampQuad] {
        let request = VNDetectRectanglesRequest()
        request.minimumConfidence = 0.6
        request.minimumAspectRatio = 0.29
        request.minimumSize = 0.035
        request.quadratureTolerance = 30
        request.maximumObservations = 48
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
            return (request.results ?? []).map { StampQuad(observation: $0, image: image) }
        } catch {
            return []
        }
    }

    private static func separatorReadingOrder(_ regions: [CGRect]) -> [CGRect] {
        var rows: [[CGRect]] = []
        for rect in regions.sorted(by: { $0.midY < $1.midY }) {
            if let index = rows.firstIndex(where: { row in
                guard let first = row.first else { return false }
                return abs(first.midY - rect.midY) < min(first.height, rect.height) * 0.5
            }) {
                rows[index].append(rect)
            } else {
                rows.append([rect])
            }
        }
        return rows.flatMap { $0.sorted(by: { $0.midX < $1.midX }) }
    }

    private static func croppedStampImages(from image: UIImage) throws -> [(image: UIImage, bounds: CGRect, confidence: VNConfidence)] {
        guard let cgImage = image
            .normalizedForSegmentation()
            .resizedForSegmentation(maxDimension: segmentationMaxDimension)
            .cgImage else { return [] }

        let request = VNDetectRectanglesRequest()
        request.minimumConfidence = 0.45
        request.minimumAspectRatio = 0.35
        request.maximumAspectRatio = 2.8
        request.minimumSize = 0.08
        request.maximumObservations = 24
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        try handler.perform([request])

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let rectangleObservations = request.results ?? []
        var rectangleCandidates = rectangleObservations.map { observation in
            candidate(from: observation, imageSize: imageSize)
        }
        rectangleCandidates = rectangleCandidates.filter { candidate in
            candidate.pixelRect.width >= 120
                && candidate.pixelRect.height >= 120
                && candidate.normalizedArea >= 0.015
                && candidate.normalizedArea <= 0.8
        }
        rectangleCandidates = splitLikelyMultiStampCandidates(rectangleCandidates, in: cgImage, imageSize: imageSize)
        rectangleCandidates = removeMultiStampContainerCandidates(rectangleCandidates)
        rectangleCandidates.sort { $0.confidence > $1.confidence }

        let rectangleCropCandidates = cropCandidatesForFullyVisibleStamps(from: rectangleCandidates, imageSize: imageSize)
        let foregroundCandidates = foregroundStampCandidates(from: cgImage, imageSize: imageSize)
        let selectedCandidates = mergedStampCandidates(rectangleCropCandidates + foregroundCandidates)
        guard selectedCandidates.count >= 2 else { return [] }

        return try croppedStampImages(from: cgImage, candidates: selectedCandidates, imageSize: imageSize)
    }

    private static func foregroundStampCandidates(from cgImage: CGImage, imageSize: CGSize) -> [SegmentCandidate] {
        let sampleMaxDimension: CGFloat = 520
        let sampleScale = min(1, sampleMaxDimension / max(imageSize.width, imageSize.height))
        let sampleWidth = max(1, Int(imageSize.width * sampleScale))
        let sampleHeight = max(1, Int(imageSize.height * sampleScale))
        let bytesPerPixel = 4
        let bytesPerRow = sampleWidth * bytesPerPixel
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(
            data: nil,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else {
            return []
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        var mask = Array(repeating: false, count: sampleWidth * sampleHeight)
        for y in 0..<sampleHeight {
            for x in 0..<sampleWidth {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let red = CGFloat(data[offset]) / 255
                let green = CGFloat(data[offset + 1]) / 255
                let blue = CGFloat(data[offset + 2]) / 255
                let maximum = max(red, green, blue)
                let minimum = min(red, green, blue)
                let brightness = maximum
                let saturation = maximum > 0 ? (maximum - minimum) / maximum : 0

                mask[y * sampleWidth + x] = (saturation > 0.10 && brightness < 0.98) || brightness < 0.72
            }
        }

        let dilationRadius = max(4, min(sampleWidth, sampleHeight) / 80)
        let connectedMask = dilatedMask(mask, width: sampleWidth, height: sampleHeight, radius: dilationRadius)
        let components = connectedComponents(in: connectedMask, width: sampleWidth, height: sampleHeight)
        let minimumSide = max(54, Int(min(CGFloat(sampleWidth), CGFloat(sampleHeight)) * 0.045))
        let sourceBounds = CGRect(origin: .zero, size: imageSize)

        let candidates = components.compactMap { component -> SegmentCandidate? in
            let sampleRect = component.rect
            guard sampleRect.width >= CGFloat(minimumSide),
                  sampleRect.height >= CGFloat(minimumSide),
                  component.area >= minimumSide * minimumSide / 2 else {
                return nil
            }

            let pixelRect = CGRect(
                x: CGFloat(sampleRect.minX) / sampleScale,
                y: CGFloat(sampleRect.minY) / sampleScale,
                width: CGFloat(sampleRect.width) / sampleScale,
                height: CGFloat(sampleRect.height) / sampleScale
            )
            let aspectRatio = pixelRect.width / max(pixelRect.height, 1)
            let normalizedArea = pixelRect.area / max(imageSize.width * imageSize.height, 1)

            guard aspectRatio >= 0.28,
                  aspectRatio <= 3.2,
                  normalizedArea >= 0.006,
                  normalizedArea <= 0.45 else {
                return nil
            }

            let margin = max(min(pixelRect.width, pixelRect.height) * 0.22, minimumPerforationMargin)
            let cropRect = pixelRect
                .insetBy(dx: -margin, dy: -margin)
                .integral
                .clamped(to: imageSize)

            guard cropRect.width >= 80,
                  cropRect.height >= 80,
                  sourceBounds.intersects(cropRect) else {
                return nil
            }

            return SegmentCandidate(
                pixelRect: cropRect,
                normalizedArea: cropRect.area / max(imageSize.width * imageSize.height, 1),
                confidence: 0.5
            )
        }

        return candidates
    }

    private static func cropCandidatesForFullyVisibleStamps(from candidates: [SegmentCandidate], imageSize: CGSize) -> [SegmentCandidate] {
        let selectedCandidates = Array(removeOverlappingCandidates(candidates).prefix(maximumStampSegments))
        return selectedCandidates.compactMap { candidate in
            guard let cropRect = cropRectForFullyVisibleStamp(for: candidate, among: selectedCandidates, imageSize: imageSize) else {
                return nil
            }

            return SegmentCandidate(
                pixelRect: cropRect,
                normalizedArea: cropRect.area / max(imageSize.width * imageSize.height, 1),
                confidence: candidate.confidence
            )
        }
    }

    private static func mergedStampCandidates(_ candidates: [SegmentCandidate]) -> [SegmentCandidate] {
        let plausibleCandidates = candidates.filter { candidate in
            candidate.pixelRect.width >= 80
                && candidate.pixelRect.height >= 80
                && candidate.normalizedArea >= 0.004
                && candidate.normalizedArea <= 0.55
        }
        let preferredCandidates = plausibleCandidates.sorted {
            if abs($0.normalizedArea - $1.normalizedArea) > 0.02 {
                return $0.normalizedArea < $1.normalizedArea
            }
            return $0.confidence > $1.confidence
        }

        var selected: [SegmentCandidate] = []
        for candidate in preferredCandidates {
            let overlapsExisting = selected.contains { existing in
                candidate.pixelRect.intersectionRatio(with: existing.pixelRect) > 0.42
            }
            if !overlapsExisting {
                selected.append(candidate)
            }
        }

        return selected.sorted {
            if abs($0.pixelRect.minY - $1.pixelRect.minY) > 30 {
                return $0.pixelRect.minY < $1.pixelRect.minY
            }
            return $0.pixelRect.minX < $1.pixelRect.minX
        }
        .prefix(maximumStampSegments)
        .map { $0 }
    }

    private static func croppedStampImages(from cgImage: CGImage, candidates: [SegmentCandidate], imageSize: CGSize) throws -> [(image: UIImage, bounds: CGRect, confidence: VNConfidence)] {
        try candidates.map { candidate in
            let cropRect = candidate.pixelRect.integral.clamped(to: imageSize)
            guard let croppedImage = cgImage.cropping(to: cropRect) else {
                throw CocoaError(.fileReadCorruptFile)
            }

            let cropUIImage = UIImage(cgImage: croppedImage, scale: 1, orientation: .up)
            return (cropUIImage, cropRect, candidate.confidence)
        }
    }

    private static func dilatedMask(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        guard radius > 0 else { return mask }

        var dilated = Array(repeating: false, count: mask.count)
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                let minY = max(0, y - radius)
                let maxY = min(height - 1, y + radius)
                let minX = max(0, x - radius)
                let maxX = min(width - 1, x + radius)

                for targetY in minY...maxY {
                    for targetX in minX...maxX {
                        dilated[targetY * width + targetX] = true
                    }
                }
            }
        }
        return dilated
    }

    private static func connectedComponents(in mask: [Bool], width: Int, height: Int) -> [MaskComponent] {
        var visited = Array(repeating: false, count: mask.count)
        var components: [MaskComponent] = []

        for index in mask.indices where mask[index] && !visited[index] {
            var queue = [index]
            var cursor = 0
            visited[index] = true
            var minX = index % width
            var maxX = minX
            var minY = index / width
            var maxY = minY

            while cursor < queue.count {
                let currentIndex = queue[cursor]
                cursor += 1

                let x = currentIndex % width
                let y = currentIndex / width
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)

                for neighbor in neighboringMaskIndices(x: x, y: y, width: width, height: height) where mask[neighbor] && !visited[neighbor] {
                    visited[neighbor] = true
                    queue.append(neighbor)
                }
            }

            components.append(MaskComponent(
                rect: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1),
                area: queue.count
            ))
        }

        return components
    }

    private static func neighboringMaskIndices(x: Int, y: Int, width: Int, height: Int) -> [Int] {
        var indices: [Int] = []
        if x > 0 { indices.append(y * width + x - 1) }
        if x < width - 1 { indices.append(y * width + x + 1) }
        if y > 0 { indices.append((y - 1) * width + x) }
        if y < height - 1 { indices.append((y + 1) * width + x) }
        return indices
    }

    private static let segmentationMaxDimension: CGFloat = 1800
    private static let maximumStampSegments = 32
    private static let perforationMarginRatio: CGFloat = 0.14
    private static let minimumPerforationMargin: CGFloat = 10
    private static let multiStampAspectRatio: CGFloat = 1.55
    private static let maximumSplitDepth = 2

    private static func candidate(from observation: VNRectangleObservation, imageSize: CGSize) -> SegmentCandidate {
        let boundingBox = observation.boundingBox
        let width = boundingBox.width * imageSize.width
        let height = boundingBox.height * imageSize.height
        let x = boundingBox.minX * imageSize.width
        let y = (1 - boundingBox.maxY) * imageSize.height
        let padding = max(min(width, height) * 0.025, 4)
        let pixelRect = CGRect(x: x, y: y, width: width, height: height).insetBy(dx: -padding, dy: -padding)

        return SegmentCandidate(
            pixelRect: pixelRect,
            normalizedArea: boundingBox.width * boundingBox.height,
            confidence: observation.confidence
        )
    }

    private static func cropRectForFullyVisibleStamp(for candidate: SegmentCandidate, among candidates: [SegmentCandidate], imageSize: CGSize) -> CGRect? {
        let margin = max(min(candidate.pixelRect.width, candidate.pixelRect.height) * perforationMarginRatio, minimumPerforationMargin)
        var cropRect = candidate.pixelRect.insetBy(dx: -margin, dy: -margin)

        for other in candidates where other.pixelRect != candidate.pixelRect {
            if candidate.pixelRect.verticallyOverlaps(other.pixelRect) {
                if other.pixelRect.minX >= candidate.pixelRect.maxX {
                    cropRect.size.width = min(cropRect.width, ((candidate.pixelRect.maxX + other.pixelRect.minX) / 2) - cropRect.minX)
                } else if other.pixelRect.maxX <= candidate.pixelRect.minX {
                    let midpoint = (other.pixelRect.maxX + candidate.pixelRect.minX) / 2
                    let maxX = cropRect.maxX
                    cropRect.origin.x = max(cropRect.minX, midpoint)
                    cropRect.size.width = maxX - cropRect.minX
                }
            }

            if candidate.pixelRect.horizontallyOverlaps(other.pixelRect) {
                if other.pixelRect.minY >= candidate.pixelRect.maxY {
                    cropRect.size.height = min(cropRect.height, ((candidate.pixelRect.maxY + other.pixelRect.minY) / 2) - cropRect.minY)
                } else if other.pixelRect.maxY <= candidate.pixelRect.minY {
                    let midpoint = (other.pixelRect.maxY + candidate.pixelRect.minY) / 2
                    let maxY = cropRect.maxY
                    cropRect.origin.y = max(cropRect.minY, midpoint)
                    cropRect.size.height = maxY - cropRect.minY
                }
            }
        }

        let sourceBounds = CGRect(origin: .zero, size: imageSize)
        guard sourceBounds.contains(cropRect) else { return nil }
        return cropRect.integral.clamped(to: imageSize)
    }

    private static func removeMultiStampContainerCandidates(_ candidates: [SegmentCandidate]) -> [SegmentCandidate] {
        candidates.filter { candidate in
            let containedCandidates = candidates.filter { other in
                guard other.pixelRect != candidate.pixelRect,
                      other.pixelRect.area < candidate.pixelRect.area * 0.7,
                      candidate.pixelRect.contains(other.pixelRect.center) else {
                    return false
                }

                return candidate.pixelRect.intersectionRatio(with: other.pixelRect) > 0.85
            }

            guard containedCandidates.count >= 2 else { return true }
            let containedArea = containedCandidates.reduce(CGFloat(0)) { $0 + $1.pixelRect.area }
            return containedArea < candidate.pixelRect.area * 0.5
        }
    }

    private static func splitLikelyMultiStampCandidates(
        _ candidates: [SegmentCandidate],
        in cgImage: CGImage,
        imageSize: CGSize
    ) -> [SegmentCandidate] {
        candidates.flatMap { candidate in
            splitLikelyMultiStampCandidate(candidate, in: cgImage, imageSize: imageSize, depth: 0)
        }
    }

    private static func splitLikelyMultiStampCandidate(
        _ candidate: SegmentCandidate,
        in cgImage: CGImage,
        imageSize: CGSize,
        depth: Int
    ) -> [SegmentCandidate] {
        guard depth < maximumSplitDepth else { return [candidate] }

        let rect = candidate.pixelRect.integral.clamped(to: imageSize)
        guard rect.width >= 240, rect.height >= 240 else { return [candidate] }

        if rect.width / rect.height >= multiStampAspectRatio,
           let splitX = splitPosition(in: rect, axis: .vertical, cgImage: cgImage),
           splitX - rect.minX >= 120,
           rect.maxX - splitX >= 120 {
            let left = SegmentCandidate(
                pixelRect: CGRect(x: rect.minX, y: rect.minY, width: splitX - rect.minX, height: rect.height),
                normalizedArea: (splitX - rect.minX) * rect.height / (imageSize.width * imageSize.height),
                confidence: candidate.confidence
            )
            let right = SegmentCandidate(
                pixelRect: CGRect(x: splitX, y: rect.minY, width: rect.maxX - splitX, height: rect.height),
                normalizedArea: (rect.maxX - splitX) * rect.height / (imageSize.width * imageSize.height),
                confidence: candidate.confidence
            )

            return splitLikelyMultiStampCandidate(left, in: cgImage, imageSize: imageSize, depth: depth + 1)
                + splitLikelyMultiStampCandidate(right, in: cgImage, imageSize: imageSize, depth: depth + 1)
        }

        if rect.height / rect.width >= multiStampAspectRatio,
           let splitY = splitPosition(in: rect, axis: .horizontal, cgImage: cgImage),
           splitY - rect.minY >= 120,
           rect.maxY - splitY >= 120 {
            let top = SegmentCandidate(
                pixelRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: splitY - rect.minY),
                normalizedArea: rect.width * (splitY - rect.minY) / (imageSize.width * imageSize.height),
                confidence: candidate.confidence
            )
            let bottom = SegmentCandidate(
                pixelRect: CGRect(x: rect.minX, y: splitY, width: rect.width, height: rect.maxY - splitY),
                normalizedArea: rect.width * (rect.maxY - splitY) / (imageSize.width * imageSize.height),
                confidence: candidate.confidence
            )

            return splitLikelyMultiStampCandidate(top, in: cgImage, imageSize: imageSize, depth: depth + 1)
                + splitLikelyMultiStampCandidate(bottom, in: cgImage, imageSize: imageSize, depth: depth + 1)
        }

        return [candidate]
    }

    private static func splitPosition(in rect: CGRect, axis: SplitAxis, cgImage: CGImage) -> CGFloat? {
        let sampleWidth = min(160, max(32, Int(rect.width / 3)))
        let sampleHeight = min(160, max(32, Int(rect.height / 3)))
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: sampleWidth,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ),
              let croppedImage = cgImage.cropping(to: rect.integral),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }

        context.interpolationQuality = .low
        context.draw(croppedImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        let scoreCount = axis == .vertical ? sampleWidth : sampleHeight
        var scores = Array(repeating: CGFloat.zero, count: scoreCount)

        for y in 1..<sampleHeight {
            for x in 1..<sampleWidth {
                let offset = y * sampleWidth + x
                let pixel = Int(data[offset])
                let left = Int(data[offset - 1])
                let up = Int(data[offset - sampleWidth])
                let energy = CGFloat(abs(pixel - left) + abs(pixel - up))

                if axis == .vertical {
                    scores[x] += energy
                } else {
                    scores[y] += energy
                }
            }
        }

        let divisor = CGFloat(axis == .vertical ? sampleHeight : sampleWidth)
        scores = scores.map { $0 / divisor }
        scores = smoothed(scores)

        let totalAverageScore = scores.reduce(CGFloat.zero, +) / CGFloat(scores.count)
        guard totalAverageScore > 6 else { return nil }

        let lowerIndex = max(1, Int(CGFloat(scoreCount) * 0.25))
        let upperIndex = min(scoreCount - 2, Int(CGFloat(scoreCount) * 0.75))
        guard lowerIndex < upperIndex else { return nil }

        let valley = (lowerIndex...upperIndex).min { lhs, rhs in
            scores[lhs] < scores[rhs]
        }
        guard let valley else { return nil }

        let leftAverage = averageScore(in: scores, range: lowerIndex..<max(lowerIndex + 1, valley))
        let rightAverage = averageScore(in: scores, range: min(valley + 1, upperIndex)..<upperIndex)
        let surroundingAverage = max(leftAverage, rightAverage)
        let hasStrongGap = scores[valley] < surroundingAverage * 0.55
        guard hasStrongGap else { return nil }

        if axis == .vertical {
            return rect.minX + (CGFloat(valley) / CGFloat(sampleWidth)) * rect.width
        } else {
            return rect.minY + (CGFloat(valley) / CGFloat(sampleHeight)) * rect.height
        }
    }

    private static func smoothed(_ values: [CGFloat]) -> [CGFloat] {
        values.indices.map { index in
            let start = max(values.startIndex, index - 2)
            let end = min(values.endIndex - 1, index + 2)
            let range = start...end
            return range.reduce(CGFloat.zero) { $0 + values[$1] } / CGFloat(range.count)
        }
    }

    private static func averageScore(in scores: [CGFloat], range: Range<Int>) -> CGFloat {
        guard !range.isEmpty else { return 0 }
        let boundedRange = max(scores.startIndex, range.lowerBound)..<min(scores.endIndex, range.upperBound)
        guard !boundedRange.isEmpty else { return 0 }
        return boundedRange.reduce(CGFloat.zero) { $0 + scores[$1] } / CGFloat(boundedRange.count)
    }

    private static func removeOverlappingCandidates(_ candidates: [SegmentCandidate]) -> [SegmentCandidate] {
        var selected: [SegmentCandidate] = []

        for candidate in candidates {
            let overlapsExisting = selected.contains { existing in
                candidate.pixelRect.intersectionRatio(with: existing.pixelRect) > 0.35
            }
            if !overlapsExisting {
                selected.append(candidate)
            }
        }

        return selected.sorted {
            if abs($0.pixelRect.minY - $1.pixelRect.minY) > 30 {
                return $0.pixelRect.minY < $1.pixelRect.minY
            }
            return $0.pixelRect.minX < $1.pixelRect.minX
        }
    }
}

private extension StampImageSegmenter {
    // Album mounts often span several stamps. Look for the change from dark
    // backing to light paper, weighted by the alternating teeth and holes along
    // the edge. Straight mount edges and interior illustrations get less weight.
    // Prefix sums let us verify a whole side without rescanning its pixels.
    struct AlbumEdges {
        // Measurements are in pixels of the 720-pixel separator preview.
        static let halfWindow = 18
        private static let fullContrast = 80
        private let width: Int
        private var leading: [Int32]
        private var trailing: [Int32]

        init(_ pixels: [UInt8], width w: Int, height h: Int, transposed: Bool) {
            width = transposed ? h : w
            let height = transposed ? w : h
            let dx = transposed ? w : 1
            let dy = transposed ? 1 : w
            leading = .init(repeating: 0, count: width * (height + 1))
            trailing = leading
            for y in 3..<(height - 3) {
                for x in 3..<(width - 3) {
                    let i = y * dy + x * dx
                    let difference = Int(pixels[i + 2 * dx]) - Int(pixels[i - 3 * dx])
                    var lo = pixels[i], hi = lo
                    for j in -3...3 {
                        lo = min(lo, pixels[i + j * dy])
                        hi = max(hi, pixels[i + j * dy])
                    }
                    let texture = min(Self.fullContrast, max(12, Int(hi - lo)))
                    let offset = y * width + x
                    leading[offset + width] = leading[offset] + Int32(min(110, max(-40, difference)) * texture)
                    trailing[offset + width] = trailing[offset] + Int32(min(110, max(-40, -difference)) * texture)
                }
            }
        }

        // Propose opposing sides on a short section first. A postmark or
        // reflection may obscure part of the paper border.
        func peaks(at center: Int, start: Bool) -> [Int] {
            let values = start ? leading : trailing
            let low = (center - Self.halfWindow) * width, high = (center + Self.halfWindow) * width
            let minimum = Int32(43 * Self.fullContrast * 2 * Self.halfWindow)
            var peaks = [Int]()
            for x in 4..<(width - 4) {
                let score = values[high + x] - values[low + x]
                guard score >= minimum else { continue }
                if let last = peaks.last, x - last <= 3 {
                    if score > values[high + last] - values[low + last] { peaks[peaks.count - 1] = x }
                } else {
                    peaks.append(x)
                }
            }
            return peaks
        }

        func side(near x: Int, from a: Int, to b: Int, start: Bool) -> (position: Int, score: Int) {
            let values = start ? leading : trailing
            let trim = (b - a) * 8 / 100
            let low = (a + trim) * width, high = (b - trim) * width
            var best: Int32 = 0, position = x
            for i in max(4, x - 4)...min(width - 5, x + 4) {
                let score = values[high + i] - values[low + i]
                if score > best { best = score; position = i }
            }
            return (position, Int(best) / (Self.fullContrast * (b - a - trim * 2)))
        }
    }

    struct AlbumCandidate {
        let rect: CGRect
        let weakestSide: Int
        var score: Int

        func resembles(_ other: CGRect) -> Bool {
            let x = rect.width / other.width
            let y = rect.height / other.height
            return abs(x - 1) < 0.09 && abs(y - 1) < 0.09 && abs(x / y - 1) < 0.08
        }
    }

    struct SeparatorPage {
        let brightness: [UInt8]
        let width: Int
        let height: Int
        let paper: SampleColor
        let mask: [Bool]
        let sourceScaleX: CGFloat
        let sourceScaleY: CGFloat

        init?(image: CGImage, cameraBackdrop: Bool = false) {
            let scale = min(1, 720 / CGFloat(max(image.width, image.height)))
            let width = Int((CGFloat(image.width) * scale).rounded())
            let height = Int((CGFloat(image.height) * scale).rounded())
            let stride = width * 4
            guard min(width, height) >= 32,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
                  let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

            func sample(_ x: Int, _ y: Int) -> SampleColor {
                let offset = y * stride + x * 4
                return SampleColor(red: Int(pixels[offset]), green: Int(pixels[offset + 1]), blue: Int(pixels[offset + 2]))
            }

            // Ignore the frame edges when estimating the page or tabletop color.
            let sampleStep = max(1, max(width, height) / 60)
            var paperSamples: [SampleColor] = []
            for y in Swift.stride(from: height / 8, to: height * 7 / 8, by: sampleStep) {
                for x in Swift.stride(from: width / 8, to: width * 7 / 8, by: sampleStep) {
                    paperSamples.append(sample(x, y))
                }
            }
            let paper = SampleColor.median(of: paperSamples)
            let noise = paperSamples.map { $0.distance(to: paper) }.sorted()[paperSamples.count / 2]
            let threshold = min(52, max(26, 16 + noise * 2))
            // A camera photo can straddle two album surfaces or a shadow. Sample all four
            // borders: foreground must differ from the common backdrop tones, not just one median.
            var backdrop: [SampleColor] = []
            if cameraBackdrop {
                var border: [SampleColor] = []
                for inset in [0.012, 0.035] {
                    let dx = Int(CGFloat(width) * inset), dy = Int(CGFloat(height) * inset)
                    for x in Swift.stride(from: dx, to: width - dx, by: sampleStep) {
                        border.append(sample(x, dy)); border.append(sample(x, height - 1 - dy))
                    }
                    for y in Swift.stride(from: dy, to: height - dy, by: sampleStep) {
                        border.append(sample(dx, y)); border.append(sample(width - 1 - dx, y))
                    }
                }
                let minimumSupport = max(4, border.count / 25)
                while backdrop.count < 6 {
                    guard let dominant = border.max(by: { a, b in
                        border.count(where: { $0.distance(to: a) <= 20 }) < border.count(where: { $0.distance(to: b) <= 20 })
                    }) else { break }
                    let similar = border.filter { $0.distance(to: dominant) <= 24 }
                    guard similar.count >= minimumSupport else { break }
                    backdrop.append(SampleColor.median(of: similar))
                    border.removeAll { $0.distance(to: dominant) <= 30 }
                }
            }
            var brightness = [UInt8]()
            if cameraBackdrop { brightness.reserveCapacity(width * height) }
            var mask = [Bool](repeating: false, count: width * height)
            for y in 0..<height {
                for x in 0..<width {
                    let color = sample(x, y)
                    if cameraBackdrop { brightness.append(UInt8((color.red + 2 * color.green + color.blue) / 4)) }
                    mask[y * width + x] = backdrop.isEmpty ? color.distance(to: paper) >= threshold
                        : backdrop.allSatisfy { color.distance(to: $0) > 35 }
                }
            }

            self.brightness = brightness
            self.width = width
            self.height = height
            self.paper = paper
            self.mask = mask
            sourceScaleX = CGFloat(image.width) / CGFloat(width)
            sourceScaleY = CGFloat(image.height) / CGFloat(height)
        }

        // Find the angle that puts strong edge pixels on the same rows or
        // columns. Sampling every third pixel keeps this independent of Vision
        // detecting the album mounts, which often run off the edge of a photo.
        func albumTilt() throws -> CGFloat {
            var edges: [(along: Int, across: Int)] = []
            for y in stride(from: 1, to: height - 1, by: 3) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    if abs(Int(brightness[i + 1]) - Int(brightness[i - 1])) > 100 {
                        edges.append((-y, x))
                    }
                }
            }
            let offset = width + height
            for y in 1..<(height - 1) {
                for x in stride(from: 1, to: width - 1, by: 3) {
                    let i = y * width + x
                    if abs(Int(brightness[i + width]) - Int(brightness[i - width])) > 100 {
                        edges.append((x, y + offset))
                    }
                }
            }
            guard edges.count >= 100 else { return 0 }
            var best = 0, straight = 0, angle: CGFloat = 0
            for degree in -12...12 {
                try Task.checkCancellation()
                let radians = CGFloat(degree) * .pi / 180
                let slope = tan(radians)
                var bins = [Int](repeating: 0, count: 3 * offset)
                var score = 0
                for (along, across) in edges {
                    let index = across + offset / 2 - Int((CGFloat(along) * slope).rounded())
                    score += bins[index]
                    bins[index] += 1
                }
                if degree == 0 { straight = score }
                if score > best {
                    best = score
                    angle = radians
                }
            }
            // An isolated tilted stamp or noisy background has no clear page axis.
            return best > straight + straight / 10 && abs(angle) > .pi / 180 ? angle : 0
        }

        func albumCrops(from source: UIImage, original: UIImage) throws -> [UIImage] {
            guard !brightness.isEmpty, min(width, height) >= 100, let pixels = original.cgImage else { return [] }
            let tilt = try albumTilt()
            let page: SeparatorPage
            let bounds = CGRect(x: 0, y: 0, width: CGFloat(width) * sourceScaleX, height: CGFloat(height) * sourceScaleY)
            let rotated = bounds.applying(CGAffineTransform(rotationAngle: -tilt)).integral
            let transform = CGAffineTransform(rotationAngle: -tilt)
                .concatenating(CGAffineTransform(translationX: -rotated.minX, y: -rotated.minY))
            if tilt == 0 {
                page = self
            } else {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let image = UIGraphicsImageRenderer(size: rotated.size, format: format).image { context in
                    context.cgContext.concatenate(transform)
                    source.draw(in: bounds)
                }
                guard let cg = image.cgImage, let aligned = SeparatorPage(image: cg, cameraBackdrop: true) else { return [] }
                page = aligned
            }
            let stamps = try page.albumStamps()
            guard !stamps.isEmpty else { return [] }
            let scale = CGAffineTransform(scaleX: page.sourceScaleX, y: page.sourceScaleY)
            let inverse = transform.inverted()
            let originalScale = CGAffineTransform(scaleX: CGFloat(pixels.width) / bounds.width,
                                                  y: CGFloat(pixels.height) / bounds.height)
            return try StampImageSegmenter.separatorReadingOrder(stamps).compactMap { rect in
                try Task.checkCancellation()
                // The line bisects the perforations. Include the tips but stop
                // halfway to a neighbor, and never count a rotated frame edge.
                guard bounds.contains(rect.applying(scale).applying(inverse)) else { return nil }
                let pad = max(4, min(rect.width, rect.height) * 0.045)
                let crop = rect.insetBy(dx: -pad, dy: -pad)
                    .intersection(page.neighborLimits(of: rect, among: stamps)).applying(scale)
                if tilt == 0 {
                    let area = crop.applying(originalScale).integral
                    return pixels.cropping(to: area).map { UIImage(cgImage: $0) }
                }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let size = crop.size.applying(originalScale)
                return UIGraphicsImageRenderer(size: size, format: format).image { context in
                    context.cgContext.concatenate(originalScale)
                    context.cgContext.translateBy(x: -crop.minX, y: -crop.minY)
                    context.cgContext.concatenate(transform)
                    original.draw(in: bounds)
                }
            }
        }

        // Only accept independent outlines with all four sides inside the
        // photo. Repeated paper sizes distinguish a page from one framed
        // design, a joined pair, or a rectangle around a whole album strip.
        func albumStamps() throws -> [CGRect] {
            guard min(width, height) >= 100 else { return [] }
            let vertical = AlbumEdges(brightness, width: width, height: height, transposed: false)
            try Task.checkCancellation()
            let horizontal = AlbumEdges(brightness, width: width, height: height, transposed: true)
            let inset = AlbumEdges.halfWindow
            let columns = stride(from: inset, to: width - inset, by: 8).map { x in
                (x, horizontal.peaks(at: x, start: true), horizontal.peaks(at: x, start: false))
            }
            var candidates = [AlbumCandidate]()
            for y in stride(from: inset, to: height - inset, by: 8) {
                try Task.checkCancellation()
                let starts = vertical.peaks(at: y, start: true)
                let ends = vertical.peaks(at: y, start: false)
                for (x, tops, bottoms) in columns {
                    guard let x0 = starts.last(where: { $0 < x }), let x1 = ends.first(where: { $0 > x }),
                          let y0 = tops.last(where: { $0 < y }), let y1 = bottoms.first(where: { $0 > y }) else { continue }
                    let w = x1 - x0, h = y1 - y0
                    guard min(w, h) >= 40, max(w, h) <= max(width, height) / 2,
                          max(w, h) * 2 <= min(w, h) * 5 else { continue }
                    let left = vertical.side(near: x0, from: y0, to: y1, start: true)
                    let right = vertical.side(near: x1, from: y0, to: y1, start: false)
                    let top = horizontal.side(near: y0, from: x0, to: x1, start: true)
                    let bottom = horizontal.side(near: y1, from: x0, to: x1, start: false)
                    let scores = [left.score, right.score, top.score, bottom.score].sorted()
                    let total = scores.reduce(0, +)
                    // Allow glare on one side, but never infer a missing edge.
                    guard scores[0] >= 14, scores[1] >= 35, total >= 188 else { continue }
                    let rect = CGRect(x: left.position, y: top.position,
                                      width: right.position - left.position, height: bottom.position - top.position)
                    candidates.append(AlbumCandidate(rect: rect, weakestSide: scores[0], score: total + scores[0]))
                }
            }
            // Count each clear outline once. Many sample points can vote for
            // the same stamp or span the outside edges of a pair.
            var anchors = [AlbumCandidate]()
            for item in candidates.sorted(by: { $0.score > $1.score }) where item.score >= 270 && item.weakestSide >= 30 {
                if !anchors.contains(where: { $0.rect.intersects(item.rect) }) { anchors.append(item) }
            }
            guard anchors.count >= 3 else { return [] }
            let ranked = candidates.compactMap { item -> AlbumCandidate? in
                let peers = anchors.count { !$0.rect.intersects(item.rect) && item.resembles($0.rect) }
                guard peers >= 2 else { return nil }
                var ranked = item
                ranked.score += min(peers, 12) * 25
                return ranked
            }.sorted { $0.score > $1.score }
            var stamps = [CGRect]()
            for item in ranked where !stamps.contains(where: { $0.intersects(item.rect) }) {
                stamps.append(item.rect)
            }
            guard stamps.count >= 3 else { return [] }
            // Once a repeating layout is established, also keep a different
            // size with strong edges in the same row or column.
            let repeated = stamps
            for anchor in anchors where anchor.weakestSide >= 50 {
                let item = anchor.rect
                guard !stamps.contains(where: { $0.intersects(item) }) else { continue }
                let aligned = repeated.contains {
                    (abs($0.midY - item.midY) < $0.height * 0.2 && abs(item.height / $0.height - 1) < 0.25)
                        || (abs($0.midX - item.midX) < $0.width * 0.2 && abs(item.width / $0.width - 1) < 0.25)
                }
                if aligned { stamps.append(item) }
            }
            return stamps
        }

        var closedMask: [Bool] {
            let radius = max(1, max(width, height) / 320)
            let expanded = dilatedMask(mask, width: width, height: height, radius: radius)
            return dilatedMask(expanded.map { !$0 }, width: width, height: height, radius: radius).map { !$0 }
        }

        func hasStampBorder(_ quad: StampQuad) -> Bool {
            let corners = quad.corners
            let center = quad.bounds.center
            var supportedEdges = 0
            for index in corners.indices {
                let a = corners[index], b = corners[(index + 1) % corners.count]
                var inside = 0, outside = 0
                for step in 1...14 {
                    let t = CGFloat(step) / 15
                    let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                    for distance in [0.04, 0.08] {
                        func isForeground(_ offset: CGFloat) -> Bool {
                            let sx = Int(((x + offset * (center.x - x)) / sourceScaleX).rounded())
                            let sy = Int(((y + offset * (center.y - y)) / sourceScaleY).rounded())
                            guard (0..<width).contains(sx), (0..<height).contains(sy) else { return false }
                            return mask[sy * width + sx]
                        }
                        if isForeground(distance) { inside += 1 }
                        if isForeground(-distance) { outside += 1 }
                    }
                }
                if inside >= 17 && outside <= 10 && inside - outside >= 11 { supportedEdges += 1 }
            }
            return supportedEdges >= 3
        }

        func stampRegions(_ components: [MaskComponent]) -> [CGRect] {
            let minimumSide = max(15, CGFloat(min(width, height)) * 0.036)
            let regions = components.compactMap { component -> CGRect? in
                let rect = component.rect
                let aspectRatio = rect.width / rect.height
                let filledRatio = CGFloat(component.area) / rect.area
                guard min(rect.width, rect.height) >= minimumSide,
                      rect.width <= CGFloat(width) * 0.72,
                      rect.height <= CGFloat(height) * 0.72,
                      rect.minX >= 2, rect.minY >= 2,
                      rect.maxX <= CGFloat(width - 2), rect.maxY <= CGFloat(height - 2),
                      (0.29...3.6).contains(aspectRatio), filledRatio >= 0.18 else { return nil }
                return rect
            }
            guard regions.count >= 3 else { return regions }
            let typicalWidth = regions.map(\.width).sorted()[regions.count / 2]
            let typicalHeight = regions.map(\.height).sorted()[regions.count / 2]
            return regions.flatMap { region in
                if region.width >= typicalWidth * 1.55, region.height <= typicalHeight * 1.5 {
                    return splitJoinedRegion(region, across: .vertical, minimumSpan: max(minimumSide, typicalWidth * 0.58))
                }
                if region.height >= typicalHeight * 1.55, region.width <= typicalWidth * 1.5 {
                    return splitJoinedRegion(region, across: .horizontal, minimumSpan: max(minimumSide, typicalHeight * 0.58))
                }
                return [region]
            }
        }

        private func splitJoinedRegion(_ rect: CGRect, across axis: SplitAxis, minimumSpan: CGFloat) -> [CGRect] {
            let columns = Int(rect.minX)..<Int(rect.maxX)
            let rows = Int(rect.minY)..<Int(rect.maxY)
            let runs = axis == .vertical ? columns : rows
            let cross = axis == .vertical ? rows : columns
            let inkMinimum = max(1, Int(CGFloat(cross.count) * 0.22))
            var spans: [Range<Int>] = []
            var start: Int?
            for coordinate in runs.lowerBound...runs.upperBound {
                let inkCount = coordinate < runs.upperBound ? cross.count(where: {
                    axis == .vertical ? mask[$0 * width + coordinate] : mask[coordinate * width + $0]
                }) : 0
                if inkCount >= inkMinimum {
                    start = start ?? coordinate
                } else if let runStart = start {
                    if CGFloat(coordinate - runStart) >= minimumSpan {
                        spans.append(runStart..<coordinate)
                    }
                    start = nil
                }
            }
            guard spans.count >= 2,
                  spans.reduce(0, { $0 + $1.count }) >= Int(Double(runs.count) * 0.62) else { return [rect] }
            return spans.map { span in
                if axis == .vertical {
                    return CGRect(x: CGFloat(span.lowerBound), y: rect.minY, width: CGFloat(span.count), height: rect.height)
                }
                return CGRect(x: rect.minX, y: CGFloat(span.lowerBound), width: rect.width, height: CGFloat(span.count))
            }
        }

        func cutout(_ rect: CGRect, among regions: [CGRect], rectangles: [StampQuad], from image: CGImage) -> UIImage? {
            let sourceBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            let sourceScale = CGAffineTransform(scaleX: sourceScaleX, y: sourceScaleY)
            let sourceRect = rect.applying(sourceScale)
            let padding = max(4, min(sourceRect.width, sourceRect.height) * 0.075)
            let cropRect = sourceRect.insetBy(dx: -padding, dy: -padding).integral
                .intersection(sourceBounds)
                .intersection(neighborLimits(of: rect, among: regions).applying(sourceScale))
            guard !cropRect.isEmpty else { return nil }
            let points = foregroundEdges(in: rect)
            if let corrected = correctedPerspective(around: sourceRect, inside: cropRect, points: points, rectangles: rectangles, in: image) {
                return corrected
            }
            guard let fit = alignment(for: points) else {
                return image.cropping(to: cropRect).map { UIImage(cgImage: $0) }
            }

            // Keep the full silhouette in the rotated crop. The angle score alone ignores outlier ink.
            let bounds = fit.bounds.insetBy(dx: -padding, dy: -padding).integral
            let source = UIImage(cgImage: image, scale: 1, orientation: .up)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            format.opaque = true
            return UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
                let context = renderer.cgContext
                context.setFillColor(paper.cgColor)
                context.fill(CGRect(origin: .zero, size: bounds.size))
                context.translateBy(x: -bounds.minX, y: -bounds.minY)
                context.rotate(by: -fit.angle)
                context.clip(to: cropRect)
                source.draw(at: .zero)
            }
        }

        private func correctedPerspective(
            around sourceRect: CGRect,
            inside safeCrop: CGRect,
            points: [CGPoint],
            rectangles: [StampQuad],
            in image: CGImage
        ) -> UIImage? {
            guard points.count >= 24 else { return nil }
            for quad in rectangles where quad.hasPerspectiveDistortion {
                let overlap = quad.bounds.intersection(sourceRect).area
                guard overlap >= sourceRect.area * 0.8, overlap >= quad.bounds.area * 0.8 else { continue }

                let padded = quad.padded(by: 0.045)
                guard padded.corners.allSatisfy(safeCrop.contains), padded.contains(points) else { continue }
                if let stamp = padded.perspectiveCorrected(in: image) { return stamp }
            }
            return nil
        }

        private func neighborLimits(of rect: CGRect, among regions: [CGRect]) -> CGRect {
            var minX: CGFloat = 0, minY: CGFloat = 0
            var maxX = CGFloat(width), maxY = CGFloat(height)
            for other in regions where other != rect {
                if rect.verticallyOverlaps(other) {
                    if other.maxX <= rect.minX { minX = max(minX, (other.maxX + rect.minX) / 2) }
                    if other.minX >= rect.maxX { maxX = min(maxX, (other.minX + rect.maxX) / 2) }
                }
                if rect.horizontallyOverlaps(other) {
                    if other.maxY <= rect.minY { minY = max(minY, (other.maxY + rect.minY) / 2) }
                    if other.minY >= rect.maxY { maxY = min(maxY, (other.minY + rect.maxY) / 2) }
                }
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }

        private func foregroundEdges(in rect: CGRect) -> [CGPoint] {
            let columns = Int(rect.minX)..<Int(rect.maxX)
            let rows = Int(rect.minY)..<Int(rect.maxY)
            var points: [CGPoint] = []
            for y in rows {
                let start = y * width
                if let left = columns.first(where: { mask[start + $0] }),
                   let right = columns.last(where: { mask[start + $0] }), right - left >= columns.count / 8 {
                    points.append(CGPoint(x: CGFloat(left) * sourceScaleX, y: CGFloat(y) * sourceScaleY))
                    points.append(CGPoint(x: CGFloat(right + 1) * sourceScaleX, y: CGFloat(y + 1) * sourceScaleY))
                }
            }
            return points
        }

        private func alignment(for points: [CGPoint]) -> SeparatorAlignment? {
            guard points.count >= 24 else { return nil }
            let trim = Int(CGFloat(points.count) * 0.025)
            let flat = SeparatorAlignment(points: points, degrees: 0, trim: trim)
            var best = flat
            for degrees in stride(from: -44.0, through: 44, by: 2) {
                let fit = SeparatorAlignment(points: points, degrees: degrees, trim: trim)
                if fit.score < best.score { best = fit }
            }
            let coarse = best.angle * 180 / .pi
            for degrees in stride(from: max(-44, coarse - 2), through: min(44, coarse + 2), by: 0.25) {
                let fit = SeparatorAlignment(points: points, degrees: degrees, trim: trim)
                if fit.score < best.score { best = fit }
            }
            return abs(best.angle) >= 1.5 * .pi / 180 && best.score < flat.score * 0.955 ? best : nil
        }
    }

    struct SeparatorAlignment {
        let angle: CGFloat
        let bounds: CGRect
        let score: CGFloat

        init(points: [CGPoint], degrees: CGFloat, trim: Int) {
            angle = degrees * .pi / 180
            let rotation = CGAffineTransform(rotationAngle: -angle)
            let rotated = points.map { $0.applying(rotation) }
            let x = rotated.map(\.x).sorted()
            let y = rotated.map(\.y).sorted()
            let end = points.count - 1
            bounds = CGRect(x: x[0], y: y[0], width: x[end] - x[0], height: y[end] - y[0])
            score = (x[end - trim] - x[trim]) * (y[end - trim] - y[trim])
        }
    }
}

extension StampImageSegmenter {
    /// Corner coordinates in the upright image, measured from the top left.
    struct StampQuad {
        let topLeft: CGPoint
        let topRight: CGPoint
        let bottomRight: CGPoint
        let bottomLeft: CGPoint

        init(observation: VNRectangleObservation, image: CGImage) {
            func sourcePoint(_ point: CGPoint) -> CGPoint {
                CGPoint(x: point.x * CGFloat(image.width), y: (1 - point.y) * CGFloat(image.height))
            }
            self.init(topLeft: sourcePoint(observation.topLeft), topRight: sourcePoint(observation.topRight),
                      bottomRight: sourcePoint(observation.bottomRight), bottomLeft: sourcePoint(observation.bottomLeft))
        }

        init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
            self.topLeft = topLeft
            self.topRight = topRight
            self.bottomRight = bottomRight
            self.bottomLeft = bottomLeft
        }

        var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

        var bounds: CGRect {
            let x = corners.map(\.x)
            let y = corners.map(\.y)
            let left = x.min() ?? 0
            let top = y.min() ?? 0
            return CGRect(x: left, y: top, width: (x.max() ?? 0) - left, height: (y.max() ?? 0) - top)
        }

        var hasPerspectiveDistortion: Bool {
            let top = hypot(topRight.x - topLeft.x, topRight.y - topLeft.y)
            let bottom = hypot(bottomRight.x - bottomLeft.x, bottomRight.y - bottomLeft.y)
            let left = hypot(bottomLeft.x - topLeft.x, bottomLeft.y - topLeft.y)
            let right = hypot(bottomRight.x - topRight.x, bottomRight.y - topRight.y)
            return abs(top - bottom) > max(top, bottom) * 0.06 || abs(left - right) > max(left, right) * 0.06
        }

        func padded(by factor: CGFloat) -> StampQuad {
            func expand(_ corner: CGPoint, awayFrom first: CGPoint, and second: CGPoint) -> CGPoint {
                CGPoint(x: corner.x + (2 * corner.x - first.x - second.x) * factor,
                        y: corner.y + (2 * corner.y - first.y - second.y) * factor)
            }
            return StampQuad(topLeft: expand(topLeft, awayFrom: topRight, and: bottomLeft),
                            topRight: expand(topRight, awayFrom: topLeft, and: bottomRight),
                            bottomRight: expand(bottomRight, awayFrom: topRight, and: bottomLeft),
                            bottomLeft: expand(bottomLeft, awayFrom: topLeft, and: bottomRight))
        }

        func contains(_ points: [CGPoint]) -> Bool {
            let outline = CGMutablePath()
            outline.addLines(between: corners)
            outline.closeSubpath()
            return points.allSatisfy { outline.contains($0) }
        }

        func perspectiveCorrected(in image: CGImage) -> UIImage? {
            func coreImagePoint(_ point: CGPoint) -> CGPoint {
                CGPoint(x: point.x, y: CGFloat(image.height) - point.y)
            }
            let filter = CIFilter.perspectiveCorrection()
            let source = CIImage(cgImage: image)
            // A complete stamp can have a corner very close to the camera edge.
            // Extend only the backdrop where the requested margin crosses it.
            if source.extent.contains(bounds) {
                filter.inputImage = source
            } else {
                let frame = CGRect(x: bounds.minX, y: CGFloat(image.height) - bounds.maxY,
                                   width: bounds.width, height: bounds.height)
                filter.inputImage = source.clampedToExtent().cropped(to: source.extent.union(frame.integral))
            }
            filter.topLeft = coreImagePoint(topLeft)
            filter.topRight = coreImagePoint(topRight)
            filter.bottomRight = coreImagePoint(bottomRight)
            filter.bottomLeft = coreImagePoint(bottomLeft)
            let outputLimit = max(bounds.width, bounds.height) * 2
            guard let output = filter.outputImage, !output.extent.isEmpty, !output.extent.isInfinite,
                  max(output.extent.width, output.extent.height) <= outputLimit else { return nil }
            // The outermost pixels of the perspective filter can be partially
            // transparent and turn white on JPEG export. Trim that one pixel.
            let frame = output.extent.insetBy(dx: 1, dy: 1)
            guard !frame.isEmpty,
                  let corrected = StampImageSegmenter.perspectiveContext.createCGImage(output, from: frame) else { return nil }
            return UIImage(cgImage: corrected)
        }
    }

    private static let perspectiveContext = CIContext(options: [.cacheIntermediates: false])
}

private extension StampImageSegmenter {
    struct SampleColor {
        let red: Int
        let green: Int
        let blue: Int

        var cgColor: CGColor {
            CGColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
        }

        func distance(to other: SampleColor) -> Int {
            max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue))
        }

        static func median(of colors: [SampleColor]) -> SampleColor {
            let middle = colors.count / 2
            return SampleColor(red: colors.map(\.red).sorted()[middle],
                               green: colors.map(\.green).sorted()[middle],
                               blue: colors.map(\.blue).sorted()[middle])
        }
    }
}

private struct SegmentCandidate {
    let pixelRect: CGRect
    let normalizedArea: CGFloat
    let confidence: VNConfidence
}

private struct MaskComponent {
    let rect: CGRect
    let area: Int
}

private enum SplitAxis {
    case vertical
    case horizontal
}

private extension CGRect {
    var area: CGFloat {
        width * height
    }

    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }

    func intersectionRatio(with other: CGRect) -> CGFloat {
        let intersection = intersection(other)
        guard !intersection.isNull else { return 0 }
        let smallerArea = min(area, other.area)
        guard smallerArea > 0 else { return 0 }
        return intersection.area / smallerArea
    }

    func horizontallyOverlaps(_ other: CGRect) -> Bool {
        min(maxX, other.maxX) > max(minX, other.minX)
    }

    func verticallyOverlaps(_ other: CGRect) -> Bool {
        min(maxY, other.maxY) > max(minY, other.minY)
    }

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

private extension UIImage {
    func normalizedForSegmentation() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    func resizedForSegmentation(maxDimension: CGFloat) -> UIImage {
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
