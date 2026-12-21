import UIKit

/// Snapshot at shutter time, in preview-layer coordinates. Only tools without
/// a frame selector (e.g. the perforation gauge) use the original photo.
enum StampCaptureFrame {
    case guide(CGRect, preview: CGRect)
    case fullCanvas(preview: CGRect)
    case unframedTool

    var allowsMultiple: Bool {
        if case .fullCanvas = self { return true }
        return false
    }

    func image(from photo: UIImage) -> UIImage? {
        let image = photo.normalizedForStampCapture()
        let selection: CGRect
        let bounds: CGRect
        switch self {
        case .guide(let rect, let preview):
            guard preview.contains(rect), rect != preview else { return nil }
            (selection, bounds) = (rect, preview)
        case .fullCanvas(let preview):
            (selection, bounds) = (preview, preview)
        case .unframedTool:
            return image
        }
        guard !selection.isEmpty, !bounds.isEmpty, !bounds.isInfinite,
              let pixels = image.cgImage else { return nil }

        // Invert the preview's resizeAspectFill after applying the photo orientation.
        // The sensor can see beyond both edges of the visible camera canvas.
        let width = CGFloat(pixels.width), height = CGFloat(pixels.height)
        let scale = max(bounds.width / width, bounds.height / height)
        let x = bounds.midX - width * scale / 2
        let y = bounds.midY - height * scale / 2
        // Round inward so even fractional guide edges exclude surrounding pixels.
        let left = ceil((selection.minX - x) / scale)
        let top = ceil((selection.minY - y) / scale)
        let right = floor((selection.maxX - x) / scale)
        let bottom = floor((selection.maxY - y) / scale)
        guard right - left >= 2, bottom - top >= 2,
              let crop = pixels.cropping(to: CGRect(x: left, y: top, width: right - left, height: bottom - top))
        else { return nil }
        return UIImage(cgImage: crop, scale: image.scale, orientation: .up)
    }
}

extension UIImage {
    func normalizedForStampCapture() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Run once per new front, before making any identification request.
enum StampCaptureCheck {
    enum Issue {
        case lighting, blurry, clipped, tooSmall
    }

    case bulk([UIImage])
    case review(Issue?)
    case identify

    static func evaluate(front: UIImage, allowsMultiple: Bool, automatic: Bool) throws -> Self {
        // A guide is an explicit single-stamp selection, even for a block or pair.
        if allowsMultiple {
            let crops = try StampImageSegmenter.automaticallySeparatedImages(from: front)
            if crops.count >= 2 { return .bulk(crops) }
        }
        try Task.checkCancellation()
        guard automatic else { return .review(nil) }
        guard let image = front.cgImage, let sample = Sample(image) else { return .review(.blurry) }
        if let issue = sample.issue { return .review(issue) }
        return .identify
    }
}

private extension StampCaptureCheck {
    /// A bounded luminance sample keeps the same thresholds for full camera
    /// frames and smaller library photos. Never alter the user's original.
    struct Sample {
        let w: Int
        let h: Int
        let pixels: [UInt8]

        init?(_ image: CGImage) {
            let scale = min(1, 384 / Double(max(image.width, image.height)))
            let width = Int(Double(image.width) * scale)
            let height = Int(Double(image.height) * scale)
            guard min(width, height) >= 48,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue),
                  let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            w = width
            h = height
            pixels = Array(UnsafeBufferPointer(start: bytes, count: width * height))
        }

        var issue: Issue? {
            var details = 0, visible = 0
            // Ignore the outer rim: a sharp album edge or the border of
            // a screenshot is not evidence that the design is in focus.
            for y in (h / 8)..<(7 * h / 8) {
                for x in (w / 8)..<(7 * w / 8) {
                    let i = y * w + x
                    let center = Int(pixels[i])
                    if (28...242).contains(center) { visible += 1 }
                    let laplacian = 4 * center - Int(pixels[i - 1]) - Int(pixels[i + 1])
                        - Int(pixels[i - w]) - Int(pixels[i + w])
                    if abs(laplacian) > 18 { details += 1 }
                }
            }
            if visible < pixels.count / 100 && details < pixels.count / 500 { return .lighting }
            if details < pixels.count / 1000 { return .blurry }
            if crossesEdge(length: w, depth: h, pixel: { x, y in pixels[y * w + x] }) ||
                crossesEdge(length: h, depth: w, pixel: { y, x in pixels[y * w + x] }) {
                return .clipped
            }
            // Only infer a tiny subject on an otherwise uniform backdrop.
            let background = Int(pixels[0])
            var bounds = CGRect.null
            for y in stride(from: 0, to: h, by: 3) {
                for x in stride(from: 0, to: w, by: 3) where abs(Int(pixels[y * w + x]) - background) > 40 {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 3, height: 3))
                    if bounds.width * bounds.height >= CGFloat(w * h) * 0.045 { return nil }
                }
            }
            return bounds.isNull ? nil : .tooSmall
        }

        // A clipped stamp crosses the border along a sustained span, with
        // similar backing on both ends. Ignore isolated perforations, narrow
        // margins and close-ups that fill the whole frame.
        private func crossesEdge(length: Int, depth: Int, pixel: (Int, Int) -> UInt8) -> Bool {
            for edge in [0, depth - 1] {
                let inset = edge == 0 ? depth / 16 : edge - depth / 16
                // Stay clear of rounded photo corners and ignore flecks in the backing.
                func background(near offset: Int) -> Int {
                    let samples = (-3...3).map { pixel(offset + $0, edge) }.sorted()
                    return Int(samples[3])
                }
                let start = background(near: length / 10)
                let end = background(near: length - 1 - length / 10)
                guard abs(start - end) < 30 else { continue }
                let backdrop = (start + end) / 2
                var run = 0
                for i in (length / 16)..<(length - length / 16) {
                    let delta = Int(pixel(i, edge)) - backdrop
                    let inner = Int(pixel(i, inset)) - backdrop
                    if abs(delta) > 55, abs(inner) > 38, delta * inner > 0 {
                        run += 1
                        if run > length / 5 { return true }
                    } else {
                        run = max(0, run - 4)
                    }
                }
            }
            return false
        }
    }
}
