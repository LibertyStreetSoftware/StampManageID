import CoreGraphics
import UIKit
import Vision

struct StampImageSegment {
    let temporaryImageURL: URL
    let bounds: CGRect
    let confidence: VNConfidence
}

enum StampImageSegmenter {
    static func segments(from image: UIImage) throws -> [StampImageSegment] {
        let croppedImages = try autoreleasepool {
            try croppedStampImages(from: image)
        }
        guard croppedImages.count >= 2 else { return [] }

        return try croppedImages.map { croppedImage, bounds, confidence in
            let url = try ImageStorage.saveTemporaryJPEG(croppedImage)
            return StampImageSegment(temporaryImageURL: url, bounds: bounds, confidence: confidence)
        }
    }

    static func images(from image: UIImage) throws -> [UIImage] {
        try autoreleasepool {
            try croppedStampImages(from: image).map(\.image)
        }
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
