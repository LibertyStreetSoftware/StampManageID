import CoreGraphics
import Foundation
import UIKit

enum PerforationReferenceObject: String, CaseIterable, Identifiable, Sendable {
    case usQuarter
    case usPenny
    case usNickel
    case euroOne
    case ukPound
    case canadianLoonie
    case australianDollar
    case creditCardShortEdge

    var id: String { rawValue }

    /// Exact physical dimension in millimeters (diameter for coins, short edge for ISO 7810 ID-1 card).
    var physicalSizeMM: Double {
        switch self {
        case .usQuarter: return 24.26
        case .usPenny: return 19.05
        case .usNickel: return 21.21
        case .euroOne: return 23.25
        case .ukPound: return 23.43
        case .canadianLoonie: return 26.50
        case .australianDollar: return 25.00
        case .creditCardShortEdge: return 53.98
        }
    }

    var isCircular: Bool {
        self != .creditCardShortEdge
    }

    var displayName: String {
        switch self {
        case .usQuarter: return String(localized: "US Quarter (24.26 mm)")
        case .usPenny: return String(localized: "US Penny (19.05 mm)")
        case .usNickel: return String(localized: "US Nickel (21.21 mm)")
        case .euroOne: return String(localized: "€1 Coin (23.25 mm)")
        case .ukPound: return String(localized: "£1 Coin (23.43 mm)")
        case .canadianLoonie: return String(localized: "CA $1 Loonie (26.50 mm)")
        case .australianDollar: return String(localized: "AU $1 Coin (25.00 mm)")
        case .creditCardShortEdge: return String(localized: "Credit Card Width (53.98 mm)")
        }
    }

    var shortName: String {
        switch self {
        case .usQuarter: return String(localized: "US Quarter")
        case .usPenny: return String(localized: "US Penny")
        case .usNickel: return String(localized: "US Nickel")
        case .euroOne: return String(localized: "€1 Coin")
        case .ukPound: return String(localized: "£1 Coin")
        case .canadianLoonie: return String(localized: "CA $1")
        case .australianDollar: return String(localized: "AU $1")
        case .creditCardShortEdge: return String(localized: "Credit Card")
        }
    }

    static var defaultForCurrentLocale: PerforationReferenceObject {
        let region = Locale.autoupdatingCurrent.region?.identifier.uppercased() ?? "US"
        switch region {
        case "GB", "UK":
            return .ukPound
        case "CA":
            return .canadianLoonie
        case "AU":
            return .australianDollar
        case "FR", "DE", "IT", "ES", "NL", "BE", "AT", "IE", "PT", "FI", "GR", "LU", "SK", "SI", "EE", "LV", "LT", "CY", "MT", "HR":
            return .euroOne
        default:
            return .usQuarter
        }
    }
}

enum DisplayScaleCalibration {
    /// Returns the factory physical pixels-per-inch (PPI) for the current iPhone or iPad hardware.
    @MainActor
    static var physicalPPI: CGFloat {
        let identifier = hardwareIdentifier()
        if let exact = exactPPI(for: identifier) {
            return exact
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            return 264
        }
        return UIScreen.main.scale >= 3 ? 460 : 326
    }

    /// SwiftUI points per physical millimeter on this device's screen.
    @MainActor
    static var pointsPerMillimeter: CGFloat {
        let screenScale = max(UIScreen.main.scale, 1)
        let pointsPerInch = physicalPPI / screenScale
        return pointsPerInch / 25.4
    }

    private static func hardwareIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let raw = mirror.children.reduce(into: "") { result, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            result.append(Character(UnicodeScalar(UInt8(value))))
        }
        if raw == "x86_64" || raw == "arm64",
           let simModel = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simModel
        }
        return raw
    }

    private static func exactPPI(for model: String) -> CGFloat? {
        // iPhones with 476 PPI (12 mini, 13 mini)
        if model == "iPhone13,1" || model == "iPhone14,4" {
            return 476
        }
        // iPhones with 458 PPI (X, XS, XS Max, 11 Pro, 11 Pro Max)
        if ["iPhone10,3", "iPhone10,6", "iPhone11,2", "iPhone11,4", "iPhone11,6", "iPhone12,3", "iPhone12,5"].contains(model) {
            return 458
        }
        // LCD 326 PPI iPhones (XR, 11, SE 1/2/3, 6/7/8)
        if ["iPhone11,8", "iPhone12,1", "iPhone12,8", "iPhone14,6",
            "iPhone8,4", "iPhone9,1", "iPhone9,3", "iPhone10,1", "iPhone10,4"].contains(model) {
            return 326
        }
        // Plus LCD 401 PPI iPhones (6+, 6s+, 7+, 8+)
        if ["iPhone7,1", "iPhone8,2", "iPhone9,2", "iPhone9,4", "iPhone10,2", "iPhone10,5"].contains(model) {
            return 401
        }
        // Modern OLED iPhones (12 / 13 / 14 / 15 / 16 / 17 families) are 460 PPI
        if model.hasPrefix("iPhone13,") || model.hasPrefix("iPhone14,") || model.hasPrefix("iPhone15,")
            || model.hasPrefix("iPhone16,") || model.hasPrefix("iPhone17,") || model.hasPrefix("iPhone18,") {
            return 460
        }
        // iPad mini models are 326 PPI
        if ["iPad4,4", "iPad4,5", "iPad4,6", "iPad4,7", "iPad4,8", "iPad4,9",
            "iPad5,1", "iPad5,2", "iPad11,1", "iPad11,2", "iPad14,1", "iPad14,2",
            "iPad16,1", "iPad16,2"].contains(model) {
            return 326
        }
        // All other Retina iPads (Standard, Air, Pro) are 264 PPI
        if model.hasPrefix("iPad") {
            return 264
        }
        return nil
    }
}

enum StampPerforationAnalyzer {
    struct EdgeReading: Sendable, Equatable {
        let gauge: Double
        let confidence: Double
        let toothPositions: [CGFloat]
    }

    struct Measurement: Sendable, Equatable {
        let horizontal: EdgeReading?
        let vertical: EdgeReading?
        let pixelsPerMM: Double
        let isImperforate: Bool

        var formattedGauge: String {
            if isImperforate {
                return String(localized: "Imperforate")
            }
            switch (horizontal, vertical) {
            case let (h?, v?):
                let hRounded = Self.roundToQuarter(h.gauge)
                let vRounded = Self.roundToQuarter(v.gauge)
                if abs(hRounded - vRounded) < 0.01 {
                    return Self.formatQuarterValue(hRounded)
                }
                return "\(Self.formatQuarterValue(hRounded)) × \(Self.formatQuarterValue(vRounded))"
            case let (h?, nil):
                return Self.formatQuarterValue(Self.roundToQuarter(h.gauge))
            case let (nil, v?):
                return Self.formatQuarterValue(Self.roundToQuarter(v.gauge))
            case (nil, nil):
                return String(localized: "Unable to read")
            }
        }

        /// Canonical ASCII value suitable for saving into `StampIdentification.perforation` (e.g. "11.5 x 11").
        var canonicalPerforationString: String? {
            if isImperforate {
                return "Imperforate"
            }
            switch (horizontal, vertical) {
            case let (h?, v?):
                let hRounded = Self.roundToQuarter(h.gauge)
                let vRounded = Self.roundToQuarter(v.gauge)
                if abs(hRounded - vRounded) < 0.01 {
                    return Self.formatQuarterValue(hRounded)
                }
                return "\(Self.formatQuarterValue(hRounded)) x \(Self.formatQuarterValue(vRounded))"
            case let (h?, nil):
                return Self.formatQuarterValue(Self.roundToQuarter(h.gauge))
            case let (nil, v?):
                return Self.formatQuarterValue(Self.roundToQuarter(v.gauge))
            case (nil, nil):
                return nil
            }
        }

        var averageConfidence: Double {
            let values = [horizontal?.confidence, vertical?.confidence].compactMap { $0 }
            guard !values.isEmpty else { return 0 }
            return values.reduce(0, +) / Double(values.count)
        }

        static func roundToQuarter(_ value: Double) -> Double {
            (value * 4.0).rounded() / 4.0
        }

        static func formatQuarterValue(_ value: Double) -> String {
            let rounded = roundToQuarter(value)
            let remainder = abs(rounded - rounded.rounded())
            if remainder < 0.01 {
                return String(format: "%.0f", rounded)
            }
            if abs(remainder - 0.5) < 0.01 {
                return String(format: "%.1f", rounded)
            }
            return String(format: "%.2f", rounded)
        }
    }

    struct Analysis: Sendable {
        let image: UIImage
        let imageSize: CGSize
        let reference: PerforationReferenceObject
        let referenceBounds: CGRect?
        let stampBounds: CGRect?
        fileprivate let pixels: PixelBuffer

        func measure(
            referenceBounds: CGRect,
            stampBounds: CGRect,
            reference: PerforationReferenceObject
        ) -> Measurement? {
            let imageRect = CGRect(origin: .zero, size: imageSize)
            let clampedRef = referenceBounds.intersection(imageRect)
            let clampedStamp = stampBounds.intersection(imageRect)
            guard clampedRef.width >= 16, clampedRef.height >= 16,
                  clampedStamp.width >= 30, clampedStamp.height >= 30 else {
                return nil
            }

            let referencePixels: Double
            if reference.isCircular {
                referencePixels = Double(clampedRef.width + clampedRef.height) / 2.0
            } else {
                referencePixels = Double(min(clampedRef.width, clampedRef.height))
            }
            let pixelsPerMM = referencePixels / reference.physicalSizeMM
            guard pixelsPerMM.isFinite, pixelsPerMM >= 1.5, pixelsPerMM <= 120.0 else {
                return nil
            }

            return StampPerforationAnalyzer.measureEdges(
                in: pixels,
                stampBounds: clampedStamp,
                pixelsPerMM: pixelsPerMM
            )
        }
    }

    private enum AnalyzerError: Error {
        case unreadableImage
    }

    static func analyze(_ image: UIImage, reference: PerforationReferenceObject) throws -> Analysis {
        try Task.checkCancellation()
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide.isFinite, longestSide > 0, image.size.width > 0, image.size.height > 0 else {
            throw AnalyzerError.unreadableImage
        }

        let targetMaxDimension: CGFloat = 1500
        let scale = min(1, targetMaxDimension / (longestSide * image.scale)) * image.scale
        let size = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let workingImage = render(size: size) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }

        let pixels = PixelBuffer(workingImage)
        let detected = detectObjects(in: pixels, reference: reference)

        return Analysis(
            image: workingImage,
            imageSize: size,
            reference: reference,
            referenceBounds: detected.referenceBounds,
            stampBounds: detected.stampBounds,
            pixels: pixels
        )
    }

    /// Generates a synthetic reference photo (Perf 11.5 × 11 stamp beside a coin or card) for testing and "Try Sample".
    static func sampleImage(reference: PerforationReferenceObject = .usQuarter) -> UIImage {
        let pxPerMM: CGFloat = 20.0 // 20 px/mm => crisp ~500 px stamp & ~485 px coin
        let canvasSize = CGSize(width: 1280, height: 840)
        let bg = UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1)

        return render(size: canvasSize) { ctx in
            ctx.setFillColor(bg.cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvasSize))

            // Draw reference object on the left
            if reference.isCircular {
                let diameter = CGFloat(reference.physicalSizeMM) * pxPerMM
                let coinRect = CGRect(
                    x: 90,
                    y: (canvasSize.height - diameter) / 2,
                    width: diameter,
                    height: diameter
                )
                ctx.setFillColor(UIColor(red: 0.78, green: 0.79, blue: 0.81, alpha: 1).cgColor)
                ctx.fillEllipse(in: coinRect)
                ctx.setStrokeColor(UIColor(red: 0.56, green: 0.58, blue: 0.61, alpha: 1).cgColor)
                ctx.setLineWidth(10)
                ctx.strokeEllipse(in: coinRect.insetBy(dx: 12, dy: 12))
                ctx.setFillColor(UIColor(red: 0.66, green: 0.67, blue: 0.70, alpha: 1).cgColor)
                ctx.fillEllipse(in: coinRect.insetBy(dx: diameter * 0.28, dy: diameter * 0.28))
            } else {
                // ISO credit card on left (53.98 x 85.60 mm scaled down to fit cleanly)
                let cardScale: CGFloat = 10.0 // 10 px/mm when credit card is chosen
                let cardW = CGFloat(reference.physicalSizeMM) * cardScale
                let cardH: CGFloat = 85.60 * cardScale
                let cardRect = CGRect(x: 60, y: (canvasSize.height - min(cardH, 740)) / 2, width: cardW, height: min(cardH, 740))
                let path = UIBezierPath(roundedRect: cardRect, cornerRadius: 24).cgPath
                ctx.setFillColor(UIColor(red: 0.22, green: 0.36, blue: 0.54, alpha: 1).cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            }

            // Draw Perf 11.5 (horizontal) x 11.0 (vertical) stamp on the right
            let effectivePxPerMM: CGFloat = reference.isCircular ? pxPerMM : 10.0
            let stampW: CGFloat = 25.0 * effectivePxPerMM
            let stampH: CGFloat = 30.0 * effectivePxPerMM
            let stampRect = CGRect(
                x: canvasSize.width - stampW - 100,
                y: (canvasSize.height - stampH) / 2,
                width: stampW,
                height: stampH
            )
            let paper = UIColor(red: 0.96, green: 0.93, blue: 0.85, alpha: 1).cgColor
            ctx.setFillColor(paper)
            ctx.fill(stampRect)

            // Cut semicircular perforation holes along top/bottom (Perf 11.5) and left/right (Perf 11.0)
            let hPitch = (20.0 / 11.5) * effectivePxPerMM
            let vPitch = (20.0 / 11.0) * effectivePxPerMM
            let holeRadius = hPitch * 0.30
            ctx.setFillColor(bg.cgColor)

            var x = stampRect.minX + hPitch * 0.6
            while x < stampRect.maxX - hPitch * 0.4 {
                ctx.fillEllipse(in: CGRect(x: x - holeRadius, y: stampRect.minY - holeRadius * 0.7, width: holeRadius * 2, height: holeRadius * 2))
                ctx.fillEllipse(in: CGRect(x: x - holeRadius, y: stampRect.maxY - holeRadius * 1.3, width: holeRadius * 2, height: holeRadius * 2))
                x += hPitch
            }

            var y = stampRect.minY + vPitch * 0.6
            while y < stampRect.maxY - vPitch * 0.4 {
                ctx.fillEllipse(in: CGRect(x: stampRect.minX - holeRadius * 0.7, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
                ctx.fillEllipse(in: CGRect(x: stampRect.maxX - holeRadius * 1.3, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
                y += vPitch
            }

            // Inner stamp artwork
            let designRect = stampRect.insetBy(dx: stampW * 0.14, dy: stampH * 0.13)
            ctx.setFillColor(UIColor(red: 0.14, green: 0.42, blue: 0.44, alpha: 1).cgColor)
            ctx.fill(designRect)
            ctx.setStrokeColor(paper)
            ctx.setLineWidth(4)
            ctx.stroke(designRect.insetBy(dx: 12, dy: 12))
            ctx.setFillColor(UIColor(red: 0.88, green: 0.75, blue: 0.42, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: designRect.midX - designRect.width * 0.22,
                                       y: designRect.midY - designRect.width * 0.22,
                                       width: designRect.width * 0.44,
                                       height: designRect.width * 0.44))
        }
    }

    // MARK: - Object Detection (Coin/Card + Stamp)

    private struct DetectedObjects {
        let referenceBounds: CGRect?
        let stampBounds: CGRect?
    }

    private struct Component {
        let bounds: CGRect
        let area: Int
        let circularity: Double
        let aspectRatio: Double
    }

    private static func detectObjects(
        in pixels: PixelBuffer,
        reference: PerforationReferenceObject
    ) -> DetectedObjects {
        // Work on a downsampled mask (~300px wide) for instant connected-component segmentation
        let scale = max(1, Int((CGFloat(max(pixels.width, pixels.height)) / 320.0).rounded(.up)))
        let mw = max(1, pixels.width / scale)
        let mh = max(1, pixels.height / scale)

        let bg = pixels.estimateBorderColor()
        var mask = [Bool](repeating: false, count: mw * mh)
        let threshold: Double = 28.0

        for my in 0..<mh {
            let py = min(pixels.height - 1, my * scale + scale / 2)
            for mx in 0..<mw {
                let px = min(pixels.width - 1, mx * scale + scale / 2)
                if pixels.colorDistance(x: px, y: py, to: bg) > threshold {
                    mask[my * mw + mx] = true
                }
            }
        }

        // Connected component labeling (4-connected BFS)
        var visited = [Bool](repeating: false, count: mw * mh)
        var components: [Component] = []
        let minArea = max(40, (mw * mh) / 250)
        var queue = [Int]()
        queue.reserveCapacity(1024)

        for start in 0..<(mw * mh) {
            guard mask[start], !visited[start] else { continue }
            visited[start] = true
            queue.removeAll(keepingCapacity: true)
            queue.append(start)

            var head = 0
            var minX = mw, maxX = 0, minY = mh, maxY = 0
            var area = 0
            var perimeter = 0

            while head < queue.count {
                let idx = queue[head]
                head += 1
                let cx = idx % mw
                let cy = idx / mw
                area += 1
                if cx < minX { minX = cx }
                if cx > maxX { maxX = cx }
                if cy < minY { minY = cy }
                if cy > maxY { maxY = cy }

                var isEdge = false
                let neighbors = [
                    (cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)
                ]
                for (nx, ny) in neighbors {
                    if nx < 0 || nx >= mw || ny < 0 || ny >= mh {
                        isEdge = true
                    } else {
                        let nIdx = ny * mw + nx
                        if mask[nIdx] {
                            if !visited[nIdx] {
                                visited[nIdx] = true
                                queue.append(nIdx)
                            }
                        } else {
                            isEdge = true
                        }
                    }
                }
                if isEdge { perimeter += 1 }
            }

            guard area >= minArea else { continue }
            let bw = max(1, maxX - minX + 1)
            let bh = max(1, maxY - minY + 1)
            // Ignore full-frame background spill
            if bw > Int(Double(mw) * 0.94) && bh > Int(Double(mh) * 0.94) { continue }

            let fillRatio = Double(area) / Double(bw * bh)
            // A circle fills ~0.785 of its bounding box; a rectangle fills ~0.88-1.0
            let aspect = Double(max(bw, bh)) / Double(min(bw, bh))
            let rect = CGRect(
                x: CGFloat(minX * scale),
                y: CGFloat(minY * scale),
                width: CGFloat(bw * scale),
                height: CGFloat(bh * scale)
            ).intersection(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))

            // Circularity score combining bounding-box fill ratio (~pi/4) and perimeter compactness
            let isoperimetric = perimeter > 0 ? (4.0 * .pi * Double(area)) / Double(perimeter * perimeter) : 0
            let circleScore = max(0, 1.0 - abs(fillRatio - (.pi / 4.0)) * 3.5) * 0.55
                + min(1.0, isoperimetric) * 0.45

            components.append(Component(
                bounds: rect,
                area: area,
                circularity: circleScore,
                aspectRatio: aspect
            ))
        }

        let topCandidates = Array(components.sorted { $0.area > $1.area }.prefix(6))
        guard topCandidates.count >= 2 else {
            return DetectedObjects(referenceBounds: nil, stampBounds: topCandidates.first?.bounds)
        }

        let refComponent: Component
        if reference.isCircular {
            // Best circular candidate (aspect near 1.0, high circleScore)
            refComponent = topCandidates.max { lhs, rhs in
                let lScore = lhs.circularity - max(0, lhs.aspectRatio - 1.12) * 1.5
                let rScore = rhs.circularity - max(0, rhs.aspectRatio - 1.12) * 1.5
                return lScore < rScore
            } ?? topCandidates[0]
        } else {
            // Credit card: closest to 1.586 aspect ratio and larger area
            refComponent = topCandidates.max { lhs, rhs in
                let lScore = Double(lhs.area) / (1.0 + abs(lhs.aspectRatio - 1.586) * 2.0)
                let rScore = Double(rhs.area) / (1.0 + abs(rhs.aspectRatio - 1.586) * 2.0)
                return lScore < rScore
            } ?? topCandidates[0]
        }

        let stampComponent = topCandidates
            .filter { $0.bounds != refComponent.bounds }
            .max { $0.area < $1.area }

        let refinedRef = refineBounds(refComponent.bounds, in: pixels, background: bg)
        let refinedStamp = stampComponent.map { refineBounds($0.bounds, in: pixels, background: bg) }

        return DetectedObjects(referenceBounds: refinedRef, stampBounds: refinedStamp)
    }

    private static func refineBounds(_ rough: CGRect, in pixels: PixelBuffer, background bg: (Double, Double, Double)) -> CGRect {
        let pad: CGFloat = 10
        let search = rough.insetBy(dx: -pad, dy: -pad)
            .intersection(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        let x0 = Int(search.minX)
        let x1 = Int(search.maxX) - 1
        let y0 = Int(search.minY)
        let y1 = Int(search.maxY) - 1
        guard x1 > x0, y1 > y0 else { return rough }

        let threshold: Double = 28.0
        var minX = x1, maxX = x0, minY = y1, maxY = y0
        var found = false

        for y in y0...y1 {
            for x in x0...x1 {
                if pixels.colorDistance(x: x, y: y, to: bg) > threshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                    found = true
                }
            }
        }

        guard found, maxX > minX + 8, maxY > minY + 8 else { return rough }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    // MARK: - Perforation Edge Pitch Extraction

    private static func measureEdges(
        in pixels: PixelBuffer,
        stampBounds: CGRect,
        pixelsPerMM: Double
    ) -> Measurement {
        let bg = localBackgroundColor(around: stampBounds, in: pixels)

        let top = measureEdge(in: pixels, bounds: stampBounds, side: .top, pixelsPerMM: pixelsPerMM, background: bg)
        let bottom = measureEdge(in: pixels, bounds: stampBounds, side: .bottom, pixelsPerMM: pixelsPerMM, background: bg)
        let left = measureEdge(in: pixels, bounds: stampBounds, side: .left, pixelsPerMM: pixelsPerMM, background: bg)
        let right = measureEdge(in: pixels, bounds: stampBounds, side: .right, pixelsPerMM: pixelsPerMM, background: bg)

        let horizontal = combineEdgePair(top, bottom)
        let vertical = combineEdgePair(left, right)

        // Check if all four edges are smoothly straight (imperforate)
        let allReadings = [top, bottom, left, right]
        let hasPerforationSignal = allReadings.contains { ($0?.confidence ?? 0) >= 0.22 }
        let isImperforate = !hasPerforationSignal && allReadings.allSatisfy { $0 == nil }

        return Measurement(
            horizontal: horizontal,
            vertical: vertical,
            pixelsPerMM: pixelsPerMM,
            isImperforate: isImperforate
        )
    }

    private enum EdgeSide {
        case top, bottom, left, right
    }

    private static func localBackgroundColor(around rect: CGRect, in pixels: PixelBuffer) -> (Double, Double, Double) {
        let margin = max(4, Int(min(rect.width, rect.height) * 0.04))
        var samples: [(Double, Double, Double)] = []
        let minX = max(0, Int(rect.minX) - margin)
        let maxX = min(pixels.width - 1, Int(rect.maxX) + margin)
        let minY = max(0, Int(rect.minY) - margin)
        let maxY = min(pixels.height - 1, Int(rect.maxY) + margin)

        for x in stride(from: minX, through: maxX, by: max(1, (maxX - minX) / 24)) {
            samples.append(pixels.rgb(x: x, y: minY))
            samples.append(pixels.rgb(x: x, y: maxY))
        }
        for y in stride(from: minY, through: maxY, by: max(1, (maxY - minY) / 24)) {
            samples.append(pixels.rgb(x: minX, y: y))
            samples.append(pixels.rgb(x: maxX, y: y))
        }
        guard !samples.isEmpty else { return pixels.estimateBorderColor() }

        let rs = samples.map(\.0).sorted()
        let gs = samples.map(\.1).sorted()
        let bs = samples.map(\.2).sorted()
        let mid = samples.count / 2
        return (rs[mid], gs[mid], bs[mid])
    }

    private static func measureEdge(
        in pixels: PixelBuffer,
        bounds: CGRect,
        side: EdgeSide,
        pixelsPerMM: Double,
        background bg: (Double, Double, Double)
    ) -> EdgeReading? {
        let isHorizontal = (side == .top || side == .bottom)
        let edgeLength = Int(isHorizontal ? bounds.width : bounds.height)
        let perpLength = Int(isHorizontal ? bounds.height : bounds.width)
        guard edgeLength >= 40, perpLength >= 24 else { return nil }

        // Trim 10% at each corner so irregular corner teeth don't skew pitch detection
        let trim = max(6, Int(Double(edgeLength) * 0.10))
        let startOffset = trim
        let endOffset = edgeLength - trim
        let sampleCount = endOffset - startOffset
        guard sampleCount >= 24 else { return nil }

        // Search depth inward from slightly outside the bounding edge
        let outPad = max(4, Int(pixelsPerMM * 0.8))
        let inDepth = min(perpLength / 3, max(12, Int(pixelsPerMM * 3.2)))

        // Determine contrast threshold between background and stamp border
        var edgeDistances = [Double](repeating: 0, count: sampleCount)
        var maxDistObserved: Double = 0
        var minDistObserved: Double = Double.greatestFiniteMagnitude

        // Estimate paper brightness near the inner edge
        var innerDists: [Double] = []
        for s in stride(from: 0, to: sampleCount, by: max(1, sampleCount / 20)) {
            let t = startOffset + s
            let (px, py) = edgePixel(bounds: bounds, side: side, along: t, inward: inDepth)
            innerDists.append(pixels.colorDistance(x: px, y: py, to: bg))
        }
        let sortedInner = innerDists.sorted()
        let paperContrast = sortedInner.isEmpty ? 60.0 : sortedInner[sortedInner.count / 2]
        let contourThreshold = max(18.0, paperContrast * 0.42)

        for i in 0..<sampleCount {
            let t = startOffset + i
            var depthValue = Double(inDepth)
            for d in (-outPad)...inDepth {
                let (px, py) = edgePixel(bounds: bounds, side: side, along: t, inward: d)
                let dist = pixels.colorDistance(x: px, y: py, to: bg)
                if dist >= contourThreshold {
                    // Sub-pixel linear interpolation across the threshold crossing
                    if d > -outPad {
                        let (prevX, prevY) = edgePixel(bounds: bounds, side: side, along: t, inward: d - 1)
                        let prevDist = pixels.colorDistance(x: prevX, y: prevY, to: bg)
                        let denom = max(0.001, dist - prevDist)
                        let frac = min(max((contourThreshold - prevDist) / denom, 0), 1)
                        depthValue = Double(d - 1) + frac
                    } else {
                        depthValue = Double(d)
                    }
                    break
                }
            }
            edgeDistances[i] = depthValue
            if depthValue > maxDistObserved { maxDistObserved = depthValue }
            if depthValue < minDistObserved { minDistObserved = depthValue }
        }

        // Remove linear tilt (detrend) so slightly rotated stamps analyze cleanly
        let detrended = linearDetrend(edgeDistances)

        // Check signal amplitude: perforated edges oscillate by at least ~0.18 mm peak-to-peak
        let rms = sqrt(detrended.reduce(0) { $0 + $1 * $1 } / Double(detrended.count))
        let minRMS = max(0.35, pixelsPerMM * 0.08)
        guard rms >= minRMS else {
            return nil
        }

        // Autocorrelation over philatelic range: Perf 7.0 to Perf 17.5
        let minGauge = 7.0
        let maxGauge = 17.5
        let minLag = max(4, Int((20.0 * pixelsPerMM / maxGauge).rounded(.down)))
        let maxLag = min(sampleCount / 2, Int((20.0 * pixelsPerMM / minGauge).rounded(.up)))
        guard maxLag > minLag + 2 else { return nil }

        var corr = [Double](repeating: 0, count: maxLag + 1)
        for lag in minLag...maxLag {
            var num = 0.0
            var denomA = 0.0
            var denomB = 0.0
            let limit = sampleCount - lag
            for i in 0..<limit {
                let a = detrended[i]
                let b = detrended[i + lag]
                num += a * b
                denomA += a * a
                denomB += b * b
            }
            let denom = sqrt(denomA * denomB)
            corr[lag] = denom > 0 ? num / denom : 0
        }

        // Find local maxima in autocorrelation; prefer the fundamental period (avoid 2x harmonic)
        var peaks: [(lag: Double, score: Double)] = []
        for lag in (minLag + 1)..<maxLag {
            if corr[lag] > corr[lag - 1], corr[lag] >= corr[lag + 1], corr[lag] > 0.20 {
                // Parabolic interpolation for sub-pixel period accuracy
                let y0 = corr[lag - 1]
                let y1 = corr[lag]
                let y2 = corr[lag + 1]
                let denom = (y0 - 2.0 * y1 + y2)
                let delta = abs(denom) > 1e-6 ? 0.5 * (y0 - y2) / denom : 0
                let refinedLag = Double(lag) + min(max(delta, -0.5), 0.5)
                peaks.append((lag: refinedLag, score: y1))
            }
        }

        guard let strongest = peaks.max(by: { $0.score < $1.score }) else {
            return nil
        }

        // If a half-lag peak (fundamental frequency) exists with strong correlation (>= 72% of strongest),
        // prefer the fundamental period rather than its 2x multiple.
        var chosen = strongest
        for candidate in peaks where candidate.lag < strongest.lag * 0.62 {
            let ratio = strongest.lag / candidate.lag
            if abs(ratio - ratio.rounded()) < 0.12 && candidate.score >= strongest.score * 0.72 {
                chosen = candidate
                break
            }
        }

        let gauge = (20.0 * pixelsPerMM) / chosen.lag
        guard gauge >= minGauge && gauge <= maxGauge else { return nil }

        // Extract tooth peak positions along the edge for visual overlay verification
        let toothPositions = extractToothPositions(
            detrended: detrended,
            startOffset: startOffset,
            period: chosen.lag
        )

        return EdgeReading(
            gauge: gauge,
            confidence: min(1.0, max(0.0, chosen.score)),
            toothPositions: toothPositions
        )
    }

    private static func combineEdgePair(_ a: EdgeReading?, _ b: EdgeReading?) -> EdgeReading? {
        switch (a, b) {
        case let (lhs?, rhs?):
            if abs(lhs.gauge - rhs.gauge) <= 0.6 {
                let weightSum = max(0.001, lhs.confidence + rhs.confidence)
                let weightedGauge = (lhs.gauge * lhs.confidence + rhs.gauge * rhs.confidence) / weightSum
                let bestPositions = lhs.confidence >= rhs.confidence ? lhs.toothPositions : rhs.toothPositions
                return EdgeReading(
                    gauge: weightedGauge,
                    confidence: max(lhs.confidence, rhs.confidence),
                    toothPositions: bestPositions
                )
            }
            return lhs.confidence >= rhs.confidence ? lhs : rhs
        case let (lhs?, nil):
            return lhs
        case let (nil, rhs?):
            return rhs
        case (nil, nil):
            return nil
        }
    }

    private static func edgePixel(bounds: CGRect, side: EdgeSide, along: Int, inward: Int) -> (Int, Int) {
        switch side {
        case .top:
            return (Int(bounds.minX) + along, Int(bounds.minY) + inward)
        case .bottom:
            return (Int(bounds.minX) + along, Int(bounds.maxY) - 1 - inward)
        case .left:
            return (Int(bounds.minX) + inward, Int(bounds.minY) + along)
        case .right:
            return (Int(bounds.maxX) - 1 - inward, Int(bounds.minY) + along)
        }
    }

    private static func linearDetrend(_ values: [Double]) -> [Double] {
        let n = Double(values.count)
        guard n >= 2 else { return values }
        let meanX = (n - 1.0) / 2.0
        let meanY = values.reduce(0, +) / n
        var num = 0.0
        var den = 0.0
        for (i, y) in values.enumerated() {
            let dx = Double(i) - meanX
            num += dx * (y - meanY)
            den += dx * dx
        }
        let slope = den > 0 ? num / den : 0
        return values.enumerated().map { i, y in
            y - (meanY + slope * (Double(i) - meanX))
        }
    }

    private static func extractToothPositions(
        detrended: [Double],
        startOffset: Int,
        period: Double
    ) -> [CGFloat] {
        // Find phase offset that best aligns with tooth tips (minimum inward depth)
        let steps = 24
        var bestPhase = 0.0
        var bestScore = Double.greatestFiniteMagnitude
        for s in 0..<steps {
            let phase = (Double(s) / Double(steps)) * period
            var sum = 0.0
            var count = 0
            var pos = phase
            while pos < Double(detrended.count) {
                let idx = Int(pos.rounded())
                if idx >= 0 && idx < detrended.count {
                    sum += detrended[idx]
                    count += 1
                }
                pos += period
            }
            if count > 0, (sum / Double(count)) < bestScore {
                bestScore = sum / Double(count)
                bestPhase = phase
            }
        }

        var positions: [CGFloat] = []
        var pos = bestPhase
        while pos < Double(detrended.count) {
            positions.append(CGFloat(Double(startOffset) + pos))
            pos += period
        }
        return positions
    }

    private static func render(size: CGSize, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            draw(renderer.cgContext)
        }
    }

    fileprivate struct PixelBuffer: Sendable {
        let width: Int
        let height: Int
        private let bytes: [UInt8]

        init(_ image: UIImage) {
            guard let cgImage = image.cgImage else {
                width = 0
                height = 0
                bytes = []
                return
            }
            let w = cgImage.width
            let h = cgImage.height
            var buffer = [UInt8](repeating: 0, count: w * h * 4)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            buffer.withUnsafeMutableBytes { ptr in
                if let context = CGContext(
                    data: ptr.baseAddress,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
            }
            width = w
            height = h
            bytes = buffer
        }

        func rgb(x: Int, y: Int) -> (Double, Double, Double) {
            guard width > 0, height > 0 else { return (0, 0, 0) }
            let cx = min(max(x, 0), width - 1)
            let cy = min(max(y, 0), height - 1)
            let offset = (cy * width + cx) * 4
            return (Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2]))
        }

        func colorDistance(x: Int, y: Int, to ref: (Double, Double, Double)) -> Double {
            let c = rgb(x: x, y: y)
            let dr = c.0 - ref.0
            let dg = c.1 - ref.1
            let db = c.2 - ref.2
            return sqrt(dr * dr + dg * dg + db * db)
        }

        func estimateBorderColor() -> (Double, Double, Double) {
            guard width > 0, height > 0 else { return (0, 0, 0) }
            var samples: [(Double, Double, Double)] = []
            let stepX = max(1, width / 24)
            let stepY = max(1, height / 24)
            for x in stride(from: 0, to: width, by: stepX) {
                samples.append(rgb(x: x, y: 2))
                samples.append(rgb(x: x, y: max(0, height - 3)))
            }
            for y in stride(from: 0, to: height, by: stepY) {
                samples.append(rgb(x: 2, y: y))
                samples.append(rgb(x: max(0, width - 3), y: y))
            }
            let rs = samples.map(\.0).sorted()
            let gs = samples.map(\.1).sorted()
            let bs = samples.map(\.2).sorted()
            let mid = samples.count / 2
            return (rs[mid], gs[mid], bs[mid])
        }
    }
}
