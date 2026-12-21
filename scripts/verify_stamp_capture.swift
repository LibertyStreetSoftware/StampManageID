// Run with: bash scripts/verify_stamp_capture.sh [two-stamp-screenshot.png [review-screenshot.png [guide-screenshot.png]]]
// Compiles the production segmenter against Apple frameworks, without using an ID service.
import UIKit

private enum Failure: Error { case sample(String) }

@main
enum VerifyStampCapture {
    static func main() async {
        do { try await runChecks() }
        catch { print("FAILED: \(error)"); exit(1) }
    }

    private static func runChecks() async throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let blank = render(size: CGSize(width: 840, height: 590)) { _ in }
        try checkNoSplit(blank, "blank background")
        let single = synthetic(angles: [0])
        try expectDecision(.identify, single)
        try expectDecision(.review(nil), single, automatic: false)
        try expectDecision(.review(.blurry), blank)
        let dark = render(size: single.size) { ctx in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: single.size))
        }
        try expectDecision(.review(.lighting), dark)
        try expectDecision(.review(nil), dark, automatic: false)
        let small = render(size: single.size) { _ in
            single.draw(in: CGRect(x: 294, y: 207, width: 252, height: 177))
        }
        try expectDecision(.review(.tooSmall), small)
        let clipped = UIImage(cgImage: single.cgImage!.cropping(to: CGRect(x: 90, y: 0, width: 385, height: 590))!)
        try expectDecision(.review(.clipped), clipped)
        try expectDecision(.review(.clipped), clipped, allowsMultiple: false)
        try clipped.pngData()?.write(to: output.appendingPathComponent("clipped.png"))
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
        let framed = UIImage(cgImage: single.cgImage!.cropping(to: CGRect(x: 305, y: 137, width: 230, height: 316))!)
        try require(StampImageEditor.automaticallyFramed(framed) == nil, "Already framed stamp was changed")
        for (name, image) in [("blank", blank), ("cut off", clipped), ("multiple stamps", tilted)] {
            try require(StampImageEditor.automaticallyFramed(image) == nil, "Unexpected auto-frame for \(name)")
        }
        // A printed frame may be the only boundary visible on a white scan.
        // Keep the margins unless the surrounding stamp paper is visible too.
        func onWhite(paper: CGFloat) -> UIImage {
            render(size: single.size) { ctx in
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fill(CGRect(origin: .zero, size: single.size))
                ctx.translateBy(x: 420, y: 295)
                ctx.rotate(by: -21 * .pi / 180)
                ctx.setFillColor(UIColor(white: paper, alpha: 1).cgColor)
                ctx.fill(CGRect(x: -107, y: -150, width: 214, height: 300))
                ctx.setStrokeColor(UIColor.black.cgColor)
                ctx.setLineWidth(1.5)
                ctx.stroke(CGRect(x: -86, y: -132, width: 172, height: 264))
            }
        }
        try require(StampImageEditor.automaticallyFramed(onWhite(paper: 1)) == nil,
                    "Cropped to a printed frame on white paper")
        try require(StampImageEditor.automaticallyFramed(onWhite(paper: 0.93)) != nil,
                    "Visible paper on a light background was ignored")
        // The saved photo editor uses identity to avoid recompressing an unchanged JPEG.
        let unchanged = await StampImageEditor.straightenAndCrop(framed)
        try require(unchanged === framed, "Already framed image would be rewritten")
        let offset = synthetic(angles: [30]).cgImage!.cropping(to: CGRect(x: 140, y: 0, width: 625, height: 525))!
        try checkFraming(UIImage(cgImage: offset), paper: CGSize(width: 214, height: 300))
        try await checkSavedPhoto(UIImage(cgImage: offset), paper: CGSize(width: 214, height: 300))
        try await checkStagedCrops(UIImage(cgImage: offset), output: output)
        let sideways = UIImage(cgImage: synthetic(angles: [-31]).cgImage!, scale: 1, orientation: .right)
        try checkFraming(sideways, paper: CGSize(width: 300, height: 214))
        if let path = ProcessInfo.processInfo.environment["STAMP_TILTED_PHOTO"], !path.isEmpty {
            guard let photo = UIImage(contentsOfFile: path) else { throw Failure.sample("Cannot load \(path)") }
            // The outermost perforations on IMG_6807 span about 2,200 × 2,320 pixels after rectification.
            let stamp = try checkFraming(photo, paper: CGSize(width: 2200, height: 2320))
            try await checkSavedPhoto(photo, paper: CGSize(width: 2200, height: 2320))
            try stamp.jpegData(compressionQuality: 0.9)?.write(to: output.appendingPathComponent("straightened.jpg"))
        }

        try checkCameraFrames(tilted)
        try expectDecision(.bulk([]), tilted)
        try expectDecision(.review(nil), tilted, allowsMultiple: false, automatic: false)
        try expectDecision(.bulk([]), tilted, automatic: false)
        let crops = try separate(tilted, name: "tilted", output: output)
        try require(crops.count == 2, "tilted: expected 2, got \(crops.count)")
        for (i, crop) in crops.enumerated() {
            // A whole unrotated sample is 214 × 300. Reject cropped designs and double-stamp crops.
            try require((205...285).contains(crop.size.width) && (290...380).contains(crop.size.height),
                        "tilted stamp \(i + 1): incomplete or excessively loose crop \(crop.size)")
            let angle = try paperGeometry(crop).tilt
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

        if let path = ProcessInfo.processInfo.environment["STAMP_ALBUM_PHOTO"], !path.isEmpty {
            guard let page = UIImage(contentsOfFile: path) else { throw Failure.sample("Cannot load \(path)") }
            // Centers in a 1275 × 1700 preview of IMG_6806. Exclude both cut-off stamps
            // along the top and all four partials on the right, even the nearly whole 800.
            let centers: [(Int, Int)] = [
                (452, 328), (758, 318), (1040, 320),
                (189, 722), (471, 725), (752, 722), (1045, 713),
                (505, 1104), (787, 1118), (1070, 1109),
                (662, 1490), (925, 1492)
            ]
            try checkAlbum(page, centers: centers, name: "album-photo", output: output)
        }
        let album = syntheticAlbum()
        try checkAlbum(album, centers: [(320, 305), (605, 305), (890, 305), (630, 700), (915, 700),
                                        (155, 1095), (440, 1095), (725, 1095), (1010, 1095)],
                       name: "album", output: output)
        // Rotating the page tests left/bottom cut-offs and skew correction,
        // including when automatic identification of single stamps is off.
        let rotated = render(size: album.size) { ctx in
            ctx.translateBy(x: album.size.width / 2, y: album.size.height / 2)
            ctx.rotate(by: .pi - 4 * .pi / 180)
            album.draw(at: CGPoint(x: -album.size.width / 2, y: -album.size.height / 2))
        }
        guard case .bulk(let aligned) = try StampCaptureCheck.evaluate(front: rotated, allowsMultiple: true, automatic: false),
              aligned.count == 9 else {
            throw Failure.sample("Expected nine whole stamps on the rotated page")
        }
        for (index, stamp) in aligned.enumerated() {
            let paperWidth: CGFloat = index == 4 ? 228 : 260
            try require((paperWidth...paperWidth + 40).contains(stamp.size.width) &&
                        (312...352).contains(stamp.size.height), "Unexpected rotated crop at index \(index): \(stamp.size)")
        }
        try expectDecision(.review(nil), album, allowsMultiple: false, automatic: false)
        try checkNoSplit(syntheticAlbum(empty: true), "empty album mounts")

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
        if CommandLine.arguments.count > 3 {
            guard let screen = UIImage(contentsOfFile: CommandLine.arguments[3])?.cgImage,
                  screen.width == 1179, screen.height == 2556,
                  let photo = screen.cropping(to: CGRect(x: 254, y: 447, width: 671, height: 671)) else {
                throw Failure.sample("Expected the original 1179 × 2556 Review Stamp screenshot.")
            }
            let front = UIImage(cgImage: photo)
            try expectDecision(.identify, front)
            try front.pngData()?.write(to: output.appendingPathComponent("front.png"))
            let input = CIImage(cgImage: photo)
            let blur = input.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 12])
            let blurred = UIImage(cgImage: CIContext().createCGImage(blur, from: input.extent)!)
            try expectDecision(.review(.blurry), blurred)
        }
        if CommandLine.arguments.count > 4 {
            guard let screen = UIImage(contentsOfFile: CommandLine.arguments[4])?.cgImage,
                  screen.width == 1179, screen.height == 2556,
                  let preview = screen.cropping(to: CGRect(x: 0, y: 177, width: 1179, height: 2130)) else {
                throw Failure.sample("Expected the original 1179 × 2556 square-guide screenshot.")
            }
            let frame = StampCaptureFrame.guide(CGRect(x: 112, y: 549, width: 955, height: 955),
                                                preview: CGRect(x: 0, y: 0, width: 1179, height: 2130))
            guard let front = frame.image(from: UIImage(cgImage: preview)),
                  let expected = screen.cropping(to: CGRect(x: 112, y: 726, width: 955, height: 955)) else {
                throw Failure.sample("Missing square-guide crop")
            }
            try require(front.pngData() == UIImage(cgImage: expected).pngData(), "Wrong guide pixels")
            try expectDecision(.review(nil), front, allowsMultiple: frame.allowsMultiple, automatic: false)
            try front.pngData()?.write(to: output.appendingPathComponent("guide.png"))
            print("Guide screenshot: exact 955 × 955 crop")
        }
        print("Passed. Inspect the exported crops in \(output.path)")
    }

    // Keep the fixture independent of the photographed layout. Each row has
    // a different left margin, and partial stamps extend beyond the image.
    private static func syntheticAlbum(empty: Bool = false) -> UIImage {
        render(size: CGSize(width: 1275, height: 1700)) { ctx in
            ctx.setFillColor(UIColor(white: 0.94, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 1275, height: 1700))
            let mount = UIColor(white: 0.18, alpha: 1).cgColor
            for (row, x) in [490, 320, 630, 155].enumerated() {
                let y = row * 395 - 90
                ctx.setFillColor(mount)
                ctx.fill(CGRect(x: x - 149, y: y - 178, width: 1500, height: 356))
                if empty { continue }
                for (column, center) in stride(from: x, to: 1405, by: 285).enumerated() {
                    // A different format can share a row with the regular stamps.
                    let paperWidth = row == 2 && column == 1 ? 228 : 260
                    let paper = CGRect(x: center - paperWidth / 2, y: y - 156, width: paperWidth, height: 312)
                    ctx.setFillColor(UIColor.white.cgColor)
                    ctx.fill(paper)
                    ctx.setFillColor(mount)
                    for offset in stride(from: 8, to: 312, by: 17) {
                        for x in [paper.minX, paper.maxX] {
                            ctx.fillEllipse(in: CGRect(x: x - 4, y: paper.minY + CGFloat(offset) - 4, width: 8, height: 8))
                        }
                        if offset < paperWidth {
                            for y in [paper.minY, paper.maxY] {
                                ctx.fillEllipse(in: CGRect(x: paper.minX + CGFloat(offset) - 4, y: y - 4, width: 8, height: 8))
                            }
                        }
                    }
                    let hue = CGFloat((row * 4 + column) % 12) / 12
                    ctx.setFillColor(UIColor(hue: hue, saturation: 0.8, brightness: 0.66, alpha: 1).cgColor)
                    ctx.fill(paper.insetBy(dx: 18, dy: 18))
                    ctx.setFillColor(UIColor.white.cgColor)
                    ctx.fillEllipse(in: paper.insetBy(dx: 88, dy: 105))
                }
            }
        }
    }

    private static func checkAlbum(_ page: UIImage, centers: [(Int, Int)], name: String, output: URL) throws {
        let crops = try separate(page, name: name, output: output)
        try require(crops.count == centers.count, "\(name): expected \(centers.count), got \(crops.count)")
        guard case .bulk(let queue) = try StampCaptureCheck.evaluate(front: page, allowsMultiple: true, automatic: true),
              queue.map(\.size) == crops.map(\.size) else { throw Failure.sample("\(name): wrong Bulk ID queue") }

        // Compare small color samples of each design to the known positions. A duplicate,
        // replaced stamp or wrong reading order can otherwise pass a simple count check.
        func sample(_ image: CGImage, _ box: CGRect) throws -> [UInt8] {
            guard let crop = image.cropping(to: box),
                  let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.sample("Missing pixels") }
            ctx.interpolationQuality = .high
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 4, height: 4))
            return Array(UnsafeBufferPointer(start: pixels, count: 64))
        }
        let full = page.normalizedForStampCapture().cgImage!
        let scale = CGFloat(full.height) / 1700
        let references = try centers.map { x, y in
            try sample(full, CGRect(x: x - 90, y: y - 110, width: 180, height: 220)
                .applying(CGAffineTransform(scaleX: scale, y: scale)))
        }
        for (i, stamp) in queue.enumerated() {
            let size = stamp.size
            let ratio = size.width / size.height
            let minimumWidth: CGFloat = name == "album" && i == 4 ? 228 : 260
            try require((0.70...0.95).contains(ratio) && size.width >= minimumWidth && size.height >= 300 &&
                        size.width <= 330 * scale && size.height <= 390 * scale,
                        "\(name) stamp \(i + 1): clipped or loose crop \(size)")
            let box = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.17, dy: size.height * 0.17)
            let actual = try sample(stamp.cgImage!, box)
            let errors = references.map { zip($0, actual).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } }
            try require(errors.firstIndex(of: errors.min()!) == i, "\(name): wrong stamp at position \(i + 1)")
        }
    }

    private static func checkCameraFrames(_ pair: UIImage) throws {
        // 840 × 590 sensor fills 390 × 295 points, hiding 30 pixels on either side.
        let preview = CGRect(x: 0, y: 0, width: 390, height: 295)
        let grid = StampCaptureFrame.fullCanvas(preview: preview)
        guard let canvas = grid.image(from: pair) else { throw Failure.sample("No grid image") }
        try require(grid.allowsMultiple && canvas.size == CGSize(width: 780, height: 590), "Grid extent")
        try expectDecision(.bulk([]), canvas, allowsMultiple: grid.allowsMultiple)
        let bounds = CGRect(origin: .zero, size: pair.size)
        for guide in [CGRect(x: 20, y: 100, width: 384, height: 384),
                      CGRect(x: 495, y: 115, width: 270, height: 360),
                      CGRect(x: 85, y: 232, width: 256, height: 144)] {
            let frame = StampCaptureFrame.guide(guide, preview: bounds)
            guard let image = frame.image(from: pair), let expected = pair.cgImage?.cropping(to: guide) else {
                throw Failure.sample("Missing guided crop")
            }
            try require(!frame.allowsMultiple && image.pngData() == UIImage(cgImage: expected).pngData(),
                        "Wrong guide or neighboring pixels")
            try expectDecision(.review(nil), image, allowsMultiple: frame.allowsMultiple, automatic: false)
        }
        for invalid in [CGRect.zero, bounds, CGRect(x: -5, y: 0, width: 20, height: 20)] {
            try require(StampCaptureFrame.guide(invalid, preview: bounds).image(from: pair) == nil,
                        "Invalid guide returned image")
        }
        let rotated = UIImage(cgImage: pair.cgImage!, scale: 2, orientation: .right)
        let tall = CGRect(x: 0, y: 0, width: 250, height: 420)
        let square = StampCaptureFrame.guide(CGRect(x: 30, y: 10, width: 190, height: 190), preview: tall)
        guard let crop = square.image(from: rotated),
              let expected = rotated.normalizedForStampCapture().cgImage?.cropping(
                to: CGRect(x: 105, y: 20, width: 380, height: 380)) else {
            throw Failure.sample("Missing rotated crop")
        }
        try require(crop.imageOrientation == .up && crop.scale == 2 &&
                    crop.pngData() == UIImage(cgImage: expected, scale: 2, orientation: .up).pngData(),
                    "Portrait guide included wrong pixels")
        try checkNoSplit(crop, "neighbor below the guide")
        try expectDecision(.identify, crop, allowsMultiple: square.allowsMultiple)
        try require(StampCaptureFrame.unframedTool.image(from: pair) === pair, "Tool photo cropped")
        print("Camera frames: square, portrait, landscape, full canvas and rotated photo passed")
    }

    private static func expectDecision(_ expected: StampCaptureCheck, _ front: UIImage,
                                       allowsMultiple: Bool = true, automatic: Bool = true, line: Int = #line) throws {
        let actual = try StampCaptureCheck.evaluate(front: front, allowsMultiple: allowsMultiple, automatic: automatic)
        switch (expected, actual) {
        case (.identify, .identify): return
        case (.bulk, .bulk(let crops)) where crops.count == 2: return
        case (.review(let expectedIssue), .review(let issue)) where expectedIssue == issue: return
        default: throw Failure.sample("Line \(line): expected \(expected), got \(actual)")
        }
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

    @discardableResult
    private static func checkFraming(_ photo: UIImage, paper: CGSize) throws -> UIImage {
        guard let stamp = StampImageEditor.automaticallyFramed(photo), stamp.imageOrientation == .up else {
            throw Failure.sample("No upright crop for \(paper) stamp")
        }
        try checkPaper(stamp, paper: paper)
        return stamp
    }

    // Simulate editing an existing collection JPEG without touching any collection files.
    private static func checkSavedPhoto(_ photo: UIImage, paper: CGSize) async throws {
        func savedJPEG(_ image: UIImage) throws -> UIImage {
            let data = try ImageStorage.jpegData(for: image, maxDimension: 1800, compressionQuality: 0.82)
            guard let decoded = UIImage(data: data) else { throw Failure.sample("Invalid collection JPEG") }
            return decoded
        }
        let original = try savedJPEG(photo)
        let preview = await StampImageEditor.straightenAndCrop(original)
        try require(preview !== original, "No correction for a tilted saved photo")
        let saved = try savedJPEG(preview)
        let scale = original.size.height / photo.size.height
        try checkPaper(saved, paper: CGSize(width: paper.width * scale, height: paper.height * scale))
        let repeated = await StampImageEditor.straightenAndCrop(saved)
        try require(repeated === saved, "Reopening a corrected JPEG would crop it again")
    }

    private static func checkStagedCrops(_ photo: UIImage, output: URL) async throws {
        func expectCancellation(_ operation: @escaping @Sendable () async throws -> Void) async throws {
            do {
                try await Task {
                    withUnsafeCurrentTask { $0?.cancel() }
                    try await operation()
                }.value
                throw Failure.sample("Cancelled crop work continued")
            } catch is CancellationError {}
        }
        let first = output.appendingPathComponent("chosen.jpg")
        let second = output.appendingPathComponent("excluded.jpg")
        let third = output.appendingPathComponent("changed.jpg")
        let original = try ImageStorage.storedJPEGData(for: photo)
        let alternate = try ImageStorage.storedJPEGData(for: synthetic(angles: [-27]))
        do {
            _ = try await SavedStampCrop.prepare(at: first)
            throw Failure.sample("Missing photo accepted")
        } catch is CocoaError {}
        try Data("invalid".utf8).write(to: first)
        do {
            _ = try await SavedStampCrop.prepare(at: first)
            throw Failure.sample("Unreadable photo accepted")
        } catch is CocoaError {}

        try original.write(to: first)
        try alternate.write(to: second)
        try original.write(to: third)
        try await expectCancellation { _ = try await SavedStampCrop.prepare(at: first) }
        let previews: [URL]
        do {
            guard let chosen = try await SavedStampCrop.prepare(at: first),
                  let excluded = try await SavedStampCrop.prepare(at: second),
                  let stale = try await SavedStampCrop.prepare(at: third) else {
                throw Failure.sample("No preview for tilted photo")
            }
            previews = [chosen.previewURL, excluded.previewURL, stale.previewURL]
            try require(Set(previews).count == 3, "Shared temporary files")
            let reviewed = try Data(contentsOf: chosen.previewURL)
            guard let jpeg = UIImage(data: reviewed) else { throw Failure.sample("Unreadable staged JPEG") }
            try checkPaper(jpeg, paper: CGSize(width: 214, height: 300))
            try await expectCancellation { try await chosen.save() }
            try require(try Data(contentsOf: first) == original && Data(contentsOf: second) == alternate &&
                        Data(contentsOf: third) == original, "Preview or cancellation changed a photo")
            try await chosen.save()
            try require(try Data(contentsOf: first) == reviewed, "Saved JPEG differs from preview")
            try require(try await SavedStampCrop.prepare(at: first) == nil, "Staged an already corrected photo")

            try alternate.write(to: third, options: .atomic)
            do {
                try await stale.save()
                throw Failure.sample("Overwrote a newer edit")
            } catch is CocoaError {}
            try require(try Data(contentsOf: third) == alternate, "Stale preview changed newer edit")
            try FileManager.default.removeItem(at: third)
            do {
                try await stale.save()
                throw Failure.sample("Restored a deleted photo")
            } catch is CocoaError {}
        }
        try require(try Data(contentsOf: second) == alternate, "Excluded photo changed")
        try require(previews.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "Leaked preview files")
        print("Staged crop checks passed")
    }

    private static func checkPaper(_ stamp: UIImage, paper: CGSize) throws {
        let (tilt, bounds) = try paperGeometry(stamp, threshold: 145)
        let margin = min(paper.width, paper.height) * 0.01
        let frame = CGRect(origin: .zero, size: stamp.size)
        try require(abs(tilt) < 3, "Auto-frame left \(tilt)° of tilt")
        try require(frame.insetBy(dx: margin, dy: margin).contains(bounds) &&
                    abs(bounds.width - paper.width) <= 0.05 * paper.width &&
                    abs(bounds.height - paper.height) <= 0.05 * paper.height,
                    "Incomplete or misoriented paper \(bounds) in \(frame.size)")
        try require(frame.width <= paper.width * 1.25 && frame.height <= paper.height * 1.25 &&
                    abs(frame.midX - bounds.midX) < 4 * margin && abs(frame.midY - bounds.midY) < 4 * margin,
                    "Loose or off-center paper \(bounds) in \(frame.size)")
        print("Auto-frame", paper, "→", stamp.size, "residual tilt", tilt)
    }

    // Fit the left paper edge over the middle half of the image. A diagonal crop
    // with ample padding can pass the dimensions check above, but cannot pass this one.
    private static func paperGeometry(_ image: UIImage, threshold: UInt8 = 190) throws -> (tilt: Double, bounds: CGRect) {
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
        var bounds = CGRect.null
        for y in 0..<h {
            func isPaper(_ x: Int) -> Bool {
                let p = bytes.advanced(by: (y*w+x)*4)
                return min(p[0], p[1], p[2]) > threshold
            }
            guard let left = (0..<w).first(where: isPaper),
                  let right = (0..<w).last(where: isPaper), right - left > 3 else { continue }
            bounds = bounds.union(CGRect(x: left, y: y, width: right - left + 1, height: 1))
            if y >= h/4 && y < 3*h/4 && left < w/2 { edges.append((Double(y), Double(left))) }
        }
        try require(edges.count >= h/3, "Missing paper edge")
        let n = Double(edges.count)
        let my = edges.reduce(0) { $0 + $1.0 } / n
        let mx = edges.reduce(0) { $0 + $1.1 } / n
        let covariance = edges.reduce(0) { $0 + ($1.0-my)*($1.1-mx) }
        let variance = edges.reduce(0) { $0 + pow($1.0-my, 2) }
        return (atan(covariance / variance) * 180 / .pi, bounds)
    }
}
