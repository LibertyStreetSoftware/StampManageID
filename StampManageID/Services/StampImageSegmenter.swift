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
        var candidates = rectangleObservations.map { observation in
            candidate(from: observation, imageSize: imageSize)
        }
        candidates = candidates.filter { candidate in
            candidate.pixelRect.width >= 120
                && candidate.pixelRect.height >= 120
                && candidate.normalizedArea >= 0.015
                && candidate.normalizedArea <= 0.8
        }
        candidates = splitLikelyMultiStampCandidates(candidates, in: cgImage, imageSize: imageSize)
        candidates = removeMultiStampContainerCandidates(candidates)
        candidates.sort { $0.confidence > $1.confidence }

        let selectedCandidates = Array(removeOverlappingCandidates(candidates).prefix(maximumStampSegments))
        guard selectedCandidates.count >= 2 else { return [] }

        let visibleCrops = selectedCandidates.compactMap { candidate -> (candidate: SegmentCandidate, cropRect: CGRect)? in
            guard let cropRect = cropRectForFullyVisibleStamp(for: candidate, among: selectedCandidates, imageSize: imageSize) else {
                return nil
            }
            return (candidate, cropRect)
        }
        guard visibleCrops.count >= 2 else { return [] }

        return try visibleCrops.map { candidate, cropRect in
            guard let croppedImage = cgImage.cropping(to: cropRect) else {
                throw CocoaError(.fileReadCorruptFile)
            }

            let cropUIImage = UIImage(cgImage: croppedImage, scale: 1, orientation: .up)
            return (cropUIImage, cropRect, candidate.confidence)
        }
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
