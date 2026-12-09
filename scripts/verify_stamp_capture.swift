// Run with: bash scripts/verify_stamp_capture.sh [path/to/01.28.30-screenshot.png]
// Compiles the production segmenter against Apple frameworks, without using an ID service.
import UIKit

private enum Failure: Error { case sample(String) }

@main
enum VerifyStampCapture {
    static func main() {
        do { try runChecks() }
        catch { print("FAILED: \(error)"); exit(1) }
    }

    private static func runChecks() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let blank = render(size: CGSize(width: 840, height: 590)) { _ in }
        try checkNoSplit(blank, "blank background")
        try checkNoSplit(synthetic(angles: [9]), "single stamp with internal frame")
        // Two printed designs separated by a perforated seam, but on one connected piece of paper.
        let joined = render(size: CGSize(width: 840, height: 590)) { ctx in
            ctx.translateBy(x: 420, y: 295)
            ctx.rotate(by: 6 * .pi / 180)
            ctx.setFillColor(UIColor(white: 0.92, alpha: 1).cgColor)
            ctx.fill(CGRect(x: -215, y: -150, width: 430, height: 300))
            for x in [-197, 17] {
                ctx.setFillColor((x < 0 ? UIColor.systemOrange : UIColor.systemTeal).cgColor)
                ctx.fill(CGRect(x: x, y: -134, width: 180, height: 268))
                ctx.setFillColor(UIColor(white: 0.75, alpha: 1).cgColor)
                ctx.fillEllipse(in: CGRect(x: x+20, y: -70, width: 140, height: 140))
            }
            ctx.setFillColor(UIColor(white: 0.14, alpha: 1).cgColor)
            for y in stride(from: -150, to: 150, by: 12) {
                ctx.fillEllipse(in: CGRect(x: -3, y: y, width: 6, height: 6))
            }
        }
        try checkNoSplit(joined, "connected pair on one sheet")

        let tilted = synthetic(angles: [9, -12])
        let crops = try separate(tilted, name: "tilted", output: output)
        try require(crops.count == 2, "tilted: expected 2, got \(crops.count)")
        for (i, crop) in crops.enumerated() {
            // A whole unrotated sample is 214 × 300. Reject cropped designs and double-stamp crops.
            try require((205...285).contains(crop.size.width) && (290...380).contains(crop.size.height),
                        "tilted stamp \(i + 1): incomplete or excessively loose crop \(crop.size)")
            let angle = try leftEdgeTilt(crop)
            try require(abs(angle) < 4, "tilted stamp \(i + 1): remaining tilt \(angle)°")
        }
        if let pixels = tilted.cgImage {
            let rotatedPhoto = UIImage(cgImage: pixels, scale: 1, orientation: .right)
            let verticalPair = try StampImageSegmenter.automaticallySeparatedImages(from: rotatedPhoto)
            try require(verticalPair.count == 2 && verticalPair.allSatisfy { $0.size.width > $0.size.height },
                        "camera orientation metadata not respected")
        }
        let three = try StampImageSegmenter.automaticallySeparatedImages(from: synthetic(angles: [5, -7, 4]))
        try require(three.count == 3, "three-stamp sample yielded \(three.count) crops")

        if CommandLine.arguments.count > 2 {
            guard let screen = UIImage(contentsOfFile: CommandLine.arguments[2])?.cgImage,
                  screen.width == 1179, screen.height == 2556,
                  let photo = screen.cropping(to: CGRect(x: 188, y: 736, width: 804, height: 804)) else {
                throw Failure.sample("Expected the original 1179 × 2556 two-stamp screenshot.")
            }
            let images = try separate(UIImage(cgImage: photo), name: "photo", output: output)
            try require(images.count == 2, "camera sample: expected 2, got \(images.count)")
            // These bounds are based on the visible perforations of the Ajman and Australian
            // stamps, and verify useful crops in reading order, not just a correct item count.
            try require((370...485).contains(images[0].size.width) && (475...615).contains(images[0].size.height),
                        "unexpected Ajman crop \(images[0].size)")
            try require((240...345).contains(images[1].size.width) && (345...470).contains(images[1].size.height),
                        "unexpected Australian crop \(images[1].size)")
            for (label, rect) in [("Ajman", CGRect(x: 0, y: 0, width: 455, height: 804)),
                                  ("Australia", CGRect(x: 470, y: 0, width: 334, height: 804))] {
                guard let single = photo.cropping(to: rect) else { throw Failure.sample(label) }
                try checkNoSplit(UIImage(cgImage: single), label)
            }
        }
        print("Passed. Inspect the exported crops in \(output.path)")
    }

    private static func separate(_ image: UIImage, name: String, output: URL) throws -> [UIImage] {
        let images = try StampImageSegmenter.automaticallySeparatedImages(from: image)
        for (index, crop) in images.enumerated() {
            guard let data = crop.pngData() else { throw Failure.sample("Cannot encode crop") }
            try data.write(to: output.appendingPathComponent("\(name)-\(index + 1).png"))
        }
        print("\(name):", images.map(\.size))
        return images
    }

    private static func checkNoSplit(_ image: UIImage, _ label: String) throws {
        let count = try StampImageSegmenter.automaticallySeparatedImages(from: image).count
        try require(count == 0, "\(label): unexpected split (\(count) crops)")
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure.sample(message) }
    }

    private static func render(size: CGSize, body: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setFillColor(UIColor(white: 0.14, alpha: 1).cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            body(ctx)
        }
    }

    private static func synthetic(angles: [CGFloat]) -> UIImage {
        let width = max(840, 420 * angles.count)
        return render(size: CGSize(width: width, height: 590)) { ctx in
            for (index, angle) in angles.enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: angles.count == 1 ? 420 : CGFloat(210 + 420 * index), y: 295)
                ctx.rotate(by: angle * .pi / 180)
                ctx.setFillColor(UIColor(white: 0.93, alpha: 1).cgColor)
                ctx.fill(CGRect(x: -107, y: -150, width: 214, height: 300))
                ctx.setFillColor((index == 0 ? UIColor.systemOrange : UIColor.systemTeal).cgColor)
                ctx.fill(CGRect(x: -91, y: -128, width: 182, height: 256))
                ctx.setFillColor(UIColor(white: 0.85, alpha: 1).cgColor)
                for y in [-85, 8] {
                    ctx.fillEllipse(in: CGRect(x: -61, y: y, width: 122, height: 76))
                }
                ctx.restoreGState()
            }
        }
    }

    // Fit the left paper edge over the middle half of the image. A diagonal crop
    // with ample padding can pass the dimensions check above, but cannot pass this one.
    private static func leftEdgeTilt(_ image: UIImage) throws -> Double {
        guard let cg = image.cgImage else { throw Failure.sample("No crop pixels") }
        let (w, h) = (cg.width, cg.height)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else {
            throw Failure.sample("Cannot check alignment")
        }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var edges: [(Double, Double)] = []
        for y in (h/4)..<(3*h/4) {
            if let x = (0..<w/2).first(where: { x in
                let p = bytes.advanced(by: (y*w+x)*4)
                return min(p[0], p[1], p[2]) > 190
            }) {
                edges.append((Double(y), Double(x)))
            }
        }
        try require(edges.count >= h/3, "Missing paper edge")
        let n = Double(edges.count)
        let my = edges.reduce(0) { $0 + $1.0 } / n
        let mx = edges.reduce(0) { $0 + $1.1 } / n
        let covariance = edges.reduce(0) { $0 + ($1.0-my)*($1.1-mx) }
        let variance = edges.reduce(0) { $0 + pow($1.0-my, 2) }
        return atan(covariance / variance) * 180 / .pi
    }
}
