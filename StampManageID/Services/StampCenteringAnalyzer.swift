import UIKit

enum StampCenteringAnalyzer {
    enum Issue: Error, Sendable {
        case unclearStampOutline
        case unclearDesign
        case clippedStamp
        case perspective
        case multipleStamps
    }

    enum Grade: Int, CaseIterable, Sendable, Comparable {
        case average = 50
        case veryGoodFine = 60
        case fine = 70
        case fineToVeryFine = 75
        case veryFine = 80
        case veryFineToExtremelyFine = 85
        case extremelyFine = 90
        case extremelyFineToSuperb = 95
        case superb = 98
        case gem = 100

        static func < (lhs: Grade, rhs: Grade) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        var numericScore: Int { rawValue }

        var abbreviation: String {
            switch self {
            case .average: return "Avg"
            case .veryGoodFine: return "VG-F"
            case .fine: return "F"
            case .fineToVeryFine: return "F-VF"
            case .veryFine: return "VF"
            case .veryFineToExtremelyFine: return "VF-XF"
            case .extremelyFine: return "XF"
            case .extremelyFineToSuperb: return "XF-Sup"
            case .superb: return "Sup"
            case .gem: return "Gem"
            }
        }

        var shortCode: String {
            "\(abbreviation) \(numericScore)"
        }

        var fullName: String {
            switch self {
            case .average: return String(localized: "Average (Avg 50)")
            case .veryGoodFine: return String(localized: "Very Good to Fine (VG-F 60)")
            case .fine: return String(localized: "Fine (F 70)")
            case .fineToVeryFine: return String(localized: "Fine to Very Fine (F-VF 75)")
            case .veryFine: return String(localized: "Very Fine (VF 80)")
            case .veryFineToExtremelyFine: return String(localized: "Very Fine to Extremely Fine (VF-XF 85)")
            case .extremelyFine: return String(localized: "Extremely Fine (XF 90)")
            case .extremelyFineToSuperb: return String(localized: "Extremely Fine to Superb (XF-Sup 95)")
            case .superb: return String(localized: "Superb (Sup 98)")
            case .gem: return String(localized: "Gem (100)")
            }
        }

        var philatelicDescription: String {
            switch self {
            case .average:
                return String(localized: "Perforations or edges cut into the printed design on at least one side.")
            case .veryGoodFine:
                return String(localized: "Design is heavily shifted with perforations touching or crowding the frame line.")
            case .fine:
                return String(localized: "Clearly off-center with one or more narrow margins, though clear of the design.")
            case .fineToVeryFine:
                return String(localized: "Noticeably shifted along one axis, with margins reasonably clear on all sides.")
            case .veryFine:
                return String(localized: "Standard collector benchmark—attractive, reasonably balanced margins clear of the design.")
            case .veryFineToExtremelyFine:
                return String(localized: "Strong visual balance with full, clear margins and only minor asymmetry.")
            case .extremelyFine:
                return String(localized: "Well-centered with wide, clean margins and very slight deviation from center.")
            case .extremelyFineToSuperb:
                return String(localized: "Exceptional centering with near-equal opposing margins on both axes.")
            case .superb:
                return String(localized: "Virtually centered to the eye with beautifully balanced margins all around.")
            case .gem:
                return String(localized: "Mathematically balanced, generous margins on all four sides.")
            }
        }
        static func nearest(forScore score: Int) -> Grade {
            switch score {
            case 99...: return .gem
            case 97...98: return .superb
            case 93...96: return .extremelyFineToSuperb
            case 88...92: return .extremelyFine
            case 83...87: return .veryFineToExtremelyFine
            case 78...82: return .veryFine
            case 73...77: return .fineToVeryFine
            case 65...72: return .fine
            case 55...64: return .veryGoodFine
            default: return .average
            }
        }
    }

    enum StampFormat: String, CaseIterable, Identifiable, Sendable {
        case perforated
        case imperforate
        case onCover

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .perforated: return String(localized: "Perforated")
            case .imperforate: return String(localized: "Imperforate")
            case .onCover: return String(localized: "On Cover / Piece")
            }
        }
    }

    enum GumStatus: String, CaseIterable, Identifiable, Sendable {
        case unspecified
        case mintNeverHinged
        case mintLightlyHinged
        case mintHinged
        case mintRegummed
        case mintNoGum
        case used

        var id: String { rawValue }

        var abbreviation: String {
            switch self {
            case .unspecified: return ""
            case .mintNeverHinged: return "OG NH"
            case .mintLightlyHinged: return "OG LH"
            case .mintHinged: return "OG H"
            case .mintRegummed: return "RG"
            case .mintNoGum: return "NG"
            case .used: return "Used"
            }
        }

        var localizedTitle: String {
            switch self {
            case .unspecified: return String(localized: "Not Specified")
            case .mintNeverHinged: return String(localized: "Mint Never Hinged (OG NH)")
            case .mintLightlyHinged: return String(localized: "Mint Lightly Hinged (OG LH)")
            case .mintHinged: return String(localized: "Mint Hinged (OG H)")
            case .mintRegummed: return String(localized: "Mint Regummed (RG)")
            case .mintNoGum: return String(localized: "Mint No Gum (NG)")
            case .used: return String(localized: "Used")
            }
        }
    }

    enum StampFault: String, CaseIterable, Identifiable, Sendable, Hashable {
        case straightEdge
        case shortPerf
        case lightCrease
        case heavyCancel
        case thinSpot
        case smallTear
        case repaired

        var id: String { rawValue }

        var pointDeduction: Int {
            switch self {
            case .straightEdge: return 5
            case .shortPerf: return 5
            case .lightCrease: return 10
            case .heavyCancel: return 10
            case .thinSpot: return 15
            case .smallTear: return 25
            case .repaired: return 25
            }
        }

        var shortTag: String? {
            switch self {
            case .straightEdge: return "SE"
            default: return nil
            }
        }

        var localizedTitle: String {
            switch self {
            case .straightEdge: return String(localized: "Straight Edge (SE)")
            case .shortPerf: return String(localized: "Short / Pulled Perf")
            case .lightCrease: return String(localized: "Light Crease")
            case .heavyCancel: return String(localized: "Heavy Cancel / Stain")
            case .thinSpot: return String(localized: "Thin Spot")
            case .smallTear: return String(localized: "Small Tear")
            case .repaired: return String(localized: "Repaired / Reperforated")
            }
        }
    }

    struct GradingProfile: Sendable, Equatable {
        var format: StampFormat = .perforated
        var gumStatus: GumStatus = .unspecified
        var faults: Set<StampFault> = []
        var knownWidthMM: Double? = nil

        var totalFaultDeduction: Int {
            min(60, faults.reduce(0) { $0 + $1.pointDeduction })
        }

        var sortedFaults: [StampFault] {
            StampFault.allCases.filter { faults.contains($0) }
        }
    }

    enum ClearanceStatus: Sendable, Equatable {
        case generous
        case clear
        case tight
        case touchingOrCutIn

        var localizedTitle: String {
            switch self {
            case .generous: return String(localized: "Generous & Clear")
            case .clear: return String(localized: "Clear of Design")
            case .tight: return String(localized: "Tight on Narrowest Side")
            case .touchingOrCutIn: return String(localized: "Touching / Cut-In")
            }
        }
    }

    struct AnnotationOptions: Sendable, Equatable {
        var showBoundaries: Bool = true
        var showMarginCallouts: Bool = true
        var showCenterCrosshairs: Bool = true
        var showAlignmentGrid: Bool = false
    }

    struct Measurement: Sendable, Equatable {
        let left: CGFloat
        let right: CGFloat
        let top: CGFloat
        let bottom: CGFloat
        let stampWidth: CGFloat
        let stampHeight: CGFloat
        let grade: Grade?
        let exactCenteringScore: Int
        let profile: GradingProfile
        let clearanceStatus: ClearanceStatus
        let isJumboCandidate: Bool
        let isManualEstimate: Bool

        /// Final PSE-style numeric score after applying any noted physical fault deductions.
        var finalNumericScore: Int {
            let base = grade?.numericScore ?? exactCenteringScore
            return max(10, base - profile.totalFaultDeduction)
        }

        /// Final overall letter/tier grade after fault deductions.
        var finalGrade: Grade? {
            guard grade != nil else { return nil }
            return profile.totalFaultDeduction > 0 ? Grade.nearest(forScore: finalNumericScore) : grade
        }

        var pixelsPerMM: Double? {
            guard let widthMM = profile.knownWidthMM, widthMM >= 5, widthMM <= 200, stampWidth > 0 else {
                return nil
            }
            return Double(stampWidth) / widthMM
        }

        var leftMM: Double? { pixelsPerMM.map { Double(left) / $0 } }
        var rightMM: Double? { pixelsPerMM.map { Double(right) / $0 } }
        var topMM: Double? { pixelsPerMM.map { Double(top) / $0 } }
        var bottomMM: Double? { pixelsPerMM.map { Double(bottom) / $0 } }

        var qualifierBadges: [String] {
            var list: [String] = []
            if isJumboCandidate && profile.totalFaultDeduction == 0 {
                list.append("J")
            }
            if !profile.gumStatus.abbreviation.isEmpty {
                list.append(profile.gumStatus.abbreviation)
            }
            if profile.faults.contains(.straightEdge) {
                list.append("SE")
            }
            return list
        }

        var overallGradeCode: String {
            guard let activeGrade = finalGrade else {
                return "\(leftPercent)/\(rightPercent) • \(topPercent)/\(bottomPercent)"
            }
            let jumbo = (isJumboCandidate && profile.totalFaultDeduction == 0) ? "J" : ""
            let gum = profile.gumStatus.abbreviation.isEmpty ? "" : " \(profile.gumStatus.abbreviation)"
            let se = profile.faults.contains(.straightEdge) ? " SE" : ""
            return "\(activeGrade.abbreviation) \(finalNumericScore)\(jumbo)\(gum)\(se)"
        }

        var leftPercent: Int { Int((100 * left / max(1, left + right)).rounded()) }
        var rightPercent: Int { 100 - leftPercent }
        var topPercent: Int { Int((100 * top / max(1, top + bottom)).rounded()) }
        var bottomPercent: Int { 100 - topPercent }

        /// Symmetry ratio on horizontal axis (0–100%, where 100% is exact 50/50 balance).
        var horizontalBalancePercent: Double {
            let hi = max(left, right)
            guard hi > 0 else { return 0 }
            return Double(min(left, right) / hi) * 100.0
        }

        /// Symmetry ratio on vertical axis (0–100%, where 100% is exact 50/50 balance).
        var verticalBalancePercent: Double {
            let hi = max(top, bottom)
            guard hi > 0 else { return 0 }
            return Double(min(top, bottom) / hi) * 100.0
        }

        /// Overall balance governed primarily by the weaker axis (matching philatelic grading conventions).
        var overallBalancePercent: Double {
            let weakest = min(horizontalBalancePercent, verticalBalancePercent)
            let strongest = max(horizontalBalancePercent, verticalBalancePercent)
            return weakest * 0.75 + strongest * 0.25
        }

        var leftMarginSharePercent: Double { Double(left / max(1, stampWidth)) * 100.0 }
        var rightMarginSharePercent: Double { Double(right / max(1, stampWidth)) * 100.0 }
        var topMarginSharePercent: Double { Double(top / max(1, stampHeight)) * 100.0 }
        var bottomMarginSharePercent: Double { Double(bottom / max(1, stampHeight)) * 100.0 }

        var horizontalShiftDescription: String {
            let delta = Double(left - right) / Double(max(1, left + right))
            if abs(delta) < 0.04 { return String(localized: "Centered") }
            if abs(delta) < 0.14 {
                return delta < 0 ? String(localized: "Slightly Left") : String(localized: "Slightly Right")
            }
            if abs(delta) < 0.30 {
                return delta < 0 ? String(localized: "Moderately Left") : String(localized: "Moderately Right")
            }
            return delta < 0 ? String(localized: "Heavily Left") : String(localized: "Heavily Right")
        }

        var verticalShiftDescription: String {
            let delta = Double(top - bottom) / Double(max(1, top + bottom))
            if abs(delta) < 0.04 { return String(localized: "Centered") }
            if abs(delta) < 0.14 {
                return delta < 0 ? String(localized: "Slightly High") : String(localized: "Slightly Low")
            }
            if abs(delta) < 0.30 {
                return delta < 0 ? String(localized: "Moderately High") : String(localized: "Moderately Low")
            }
            return delta < 0 ? String(localized: "Heavily High") : String(localized: "Heavily Low")
        }

        var canonicalCenteringString: String {
            if finalGrade != nil {
                return "\(overallGradeCode) (\(leftPercent)/\(rightPercent) L/R, \(topPercent)/\(bottomPercent) T/B)"
            }
            return "\(leftPercent)/\(rightPercent) L/R, \(topPercent)/\(bottomPercent) T/B"
        }

        var summaryNarrative: String {
            var parts: [String] = []
            if let finalGrade {
                let jumboNote = (isJumboCandidate && profile.totalFaultDeduction == 0)
                    ? " \(String(localized: "(Wide/Jumbo margins)"))"
                    : ""
                parts.append("\(finalGrade.fullName)\(jumboNote). \(finalGrade.philatelicDescription)")
            } else {
                parts.append(String(localized: "Centering margins measured from selected boundaries."))
            }

            if profile.totalFaultDeduction > 0, let rawGrade = grade {
                let faultList = profile.sortedFaults.map(\.localizedTitle).joined(separator: ", ")
                parts.append(String(localized: "Optical centering alone grades \(rawGrade.shortCode) (score \(exactCenteringScore)), adjusted by -\(profile.totalFaultDeduction) pts for: \(faultList)."))
            }

            let hStr = String(format: "%.1f%%", horizontalBalancePercent)
            let vStr = String(format: "%.1f%%", verticalBalancePercent)
            parts.append(String(
                localized: "Horizontal balance is \(leftPercent)/\(rightPercent) (\(hStr) symmetry, \(horizontalShiftDescription.lowercased())) and vertical balance is \(topPercent)/\(bottomPercent) (\(vStr) symmetry, \(verticalShiftDescription.lowercased())). Clearance: \(clearanceStatus.localizedTitle.lowercased())."
            ))
            return parts.joined(separator: " ")
        }
    }

    struct Analysis: Sendable {
        let image: UIImage
        let imageSize: CGSize
        let stampBounds: CGRect?
        let designBounds: CGRect?
        let detectedFormat: StampFormat
        let usedLightBackground: Bool
        let lightBackgroundNeedsVerification: Bool
        let wasPerspectiveCorrected: Bool
        let wasExtractedFromScene: Bool
        let issue: Issue?
        fileprivate let geometry: Geometry?
        fileprivate let sourceScale: CGFloat

        /// Bounds use working-image pixels with the origin in the upper-left corner.
        func measure(
            stampBounds: CGRect,
            designBounds: CGRect,
            profile: GradingProfile = GradingProfile()
        ) -> Measurement? {
            if profile.format != .onCover {
                switch issue {
                case .clippedStamp, .perspective, .multipleStamps:
                    break
                case .unclearStampOutline, .unclearDesign, nil:
                    break
                }
            }

            guard CGRect(origin: .zero, size: imageSize).contains(stampBounds),
                  let margins = Margins(stamp: stampBounds, design: designBounds) else { return nil }

            let isManual = geometry.map { $0.frame != stampBounds } ?? true
            let evaluation: (grade: Grade, exactScore: Int, clearanceStatus: ClearanceStatus, isJumbo: Bool)
            if profile.format == .perforated,
               let geometry, geometry.frame == stampBounds,
               let verified = geometry.evaluate(for: designBounds, margins: margins, format: profile.format) {
                evaluation = verified
            } else {
                evaluation = StampCenteringAnalyzer.evaluateFromBounds(
                    stamp: stampBounds,
                    margins: margins,
                    format: profile.format
                )
            }

            return Measurement(
                left: margins.left / sourceScale,
                right: margins.right / sourceScale,
                top: margins.top / sourceScale,
                bottom: margins.bottom / sourceScale,
                stampWidth: stampBounds.width / sourceScale,
                stampHeight: stampBounds.height / sourceScale,
                grade: evaluation.grade,
                exactCenteringScore: evaluation.exactScore,
                profile: profile,
                clearanceStatus: evaluation.clearanceStatus,
                isJumboCandidate: evaluation.isJumbo,
                isManualEstimate: isManual
            )
        }

        /// Renders a high-resolution annotated image of the stamp with boundaries, margin callouts, and center crosshairs.
        func annotatedImage(
            stampBounds: CGRect,
            designBounds: CGRect,
            measurement: Measurement,
            options: AnnotationOptions = AnnotationOptions()
        ) -> UIImage {
            let padding: CGFloat = 54
            let outputSize = CGSize(
                width: imageSize.width + padding * 2,
                height: imageSize.height + padding * 2
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: outputSize, format: format)

            return renderer.image { rendererContext in
                let ctx = rendererContext.cgContext
                UIColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: outputSize))

                let originOffset = CGPoint(x: padding, y: padding)
                image.draw(in: CGRect(origin: originOffset, size: imageSize))

                let sRect = stampBounds.offsetBy(dx: padding, dy: padding)
                let dRect = designBounds.offsetBy(dx: padding, dy: padding)
                let strokeScale = max(1.0, min(imageSize.width, imageSize.height) / 480.0)

                if options.showAlignmentGrid {
                    ctx.saveGState()
                    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.24).cgColor)
                    ctx.setLineWidth(0.9 * strokeScale)
                    let cols = 8
                    let rows = 8
                    for i in 1..<cols {
                        let x = sRect.minX + sRect.width * CGFloat(i) / CGFloat(cols)
                        ctx.move(to: CGPoint(x: x, y: sRect.minY))
                        ctx.addLine(to: CGPoint(x: x, y: sRect.maxY))
                    }
                    for j in 1..<rows {
                        let y = sRect.minY + sRect.height * CGFloat(j) / CGFloat(rows)
                        ctx.move(to: CGPoint(x: sRect.minX, y: y))
                        ctx.addLine(to: CGPoint(x: sRect.maxX, y: y))
                    }
                    ctx.strokePath()
                    ctx.restoreGState()
                }

                if options.showBoundaries {
                    // Outer stamp outline (cyan)
                    ctx.saveGState()
                    ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.75).cgColor)
                    ctx.setLineWidth(4.0 * strokeScale)
                    ctx.stroke(sRect)
                    ctx.setStrokeColor(UIColor.systemCyan.cgColor)
                    ctx.setLineWidth(2.0 * strokeScale)
                    ctx.stroke(sRect)
                    ctx.restoreGState()

                    // Design boundary (yellow dashed)
                    ctx.saveGState()
                    ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.75).cgColor)
                    ctx.setLineWidth(4.0 * strokeScale)
                    ctx.stroke(dRect)
                    ctx.setStrokeColor(UIColor.systemYellow.cgColor)
                    ctx.setLineWidth(2.0 * strokeScale)
                    ctx.setLineDash(phase: 0, lengths: [6 * strokeScale, 4 * strokeScale])
                    ctx.stroke(dRect)
                    ctx.restoreGState()
                }

                if options.showCenterCrosshairs {
                    let stampCenter = CGPoint(x: sRect.midX, y: sRect.midY)
                    let designCenter = CGPoint(x: dRect.midX, y: dRect.midY)
                    let crossSize = 11.0 * strokeScale

                    func drawCross(at pt: CGPoint, color: UIColor) {
                        ctx.saveGState()
                        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.8).cgColor)
                        ctx.setLineWidth(3.0 * strokeScale)
                        ctx.move(to: CGPoint(x: pt.x - crossSize, y: pt.y))
                        ctx.addLine(to: CGPoint(x: pt.x + crossSize, y: pt.y))
                        ctx.move(to: CGPoint(x: pt.x, y: pt.y - crossSize))
                        ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + crossSize))
                        ctx.strokePath()

                        ctx.setStrokeColor(color.cgColor)
                        ctx.setLineWidth(1.6 * strokeScale)
                        ctx.move(to: CGPoint(x: pt.x - crossSize, y: pt.y))
                        ctx.addLine(to: CGPoint(x: pt.x + crossSize, y: pt.y))
                        ctx.move(to: CGPoint(x: pt.x, y: pt.y - crossSize))
                        ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + crossSize))
                        ctx.strokePath()
                        ctx.restoreGState()
                    }

                    drawCross(at: stampCenter, color: .systemCyan)
                    drawCross(at: designCenter, color: .systemYellow)
                }

                if options.showMarginCallouts {
                    let lineColor = UIColor(red: 0.28, green: 0.90, blue: 0.78, alpha: 1)
                    let baseDim = min(imageSize.width, imageSize.height)
                    let fontSize = max(14, baseDim * 0.036)
                    let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)

                    func drawMarginArrow(from p1: CGPoint, to p2: CGPoint) {
                        ctx.saveGState()
                        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.75).cgColor)
                        ctx.setLineWidth(3.6 * strokeScale)
                        ctx.move(to: p1)
                        ctx.addLine(to: p2)
                        ctx.strokePath()

                        ctx.setStrokeColor(lineColor.cgColor)
                        ctx.setLineWidth(2.0 * strokeScale)
                        ctx.move(to: p1)
                        ctx.addLine(to: p2)
                        ctx.strokePath()
                        ctx.restoreGState()
                    }

                    func drawCalloutPill(_ text: String, centeredAt center: CGPoint) {
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: font,
                            .foregroundColor: UIColor.white
                        ]
                        let textSize = (text as NSString).size(withAttributes: attrs)
                        let padX = max(8, fontSize * 0.45)
                        let padY = max(4, fontSize * 0.22)
                        let pillRect = CGRect(
                            x: center.x - textSize.width / 2 - padX,
                            y: center.y - textSize.height / 2 - padY,
                            width: textSize.width + padX * 2,
                            height: textSize.height + padY * 2
                        )
                        let clampedRect = CGRect(
                            x: min(max(pillRect.minX, 4), outputSize.width - pillRect.width - 4),
                            y: min(max(pillRect.minY, 4), outputSize.height - pillRect.height - 4),
                            width: pillRect.width,
                            height: pillRect.height
                        )
                        let pillPath = UIBezierPath(roundedRect: clampedRect, cornerRadius: clampedRect.height / 2)
                        UIColor.black.withAlphaComponent(0.84).setFill()
                        pillPath.fill()
                        lineColor.withAlphaComponent(0.92).setStroke()
                        pillPath.lineWidth = max(1.4, strokeScale * 1.1)
                        pillPath.stroke()

                        (text as NSString).draw(
                            at: CGPoint(x: clampedRect.minX + padX, y: clampedRect.minY + padY),
                            withAttributes: attrs
                        )
                    }

                    // Left & Right margin measurement bars
                    let midY = dRect.midY
                    drawMarginArrow(from: CGPoint(x: sRect.minX, y: midY), to: CGPoint(x: dRect.minX, y: midY))
                    drawMarginArrow(from: CGPoint(x: dRect.maxX, y: midY), to: CGPoint(x: sRect.maxX, y: midY))

                    // Top & Bottom margin measurement bars
                    let midX = dRect.midX
                    drawMarginArrow(from: CGPoint(x: midX, y: sRect.minY), to: CGPoint(x: midX, y: dRect.minY))
                    drawMarginArrow(from: CGPoint(x: midX, y: dRect.maxY), to: CGPoint(x: midX, y: sRect.maxY))

                    // Callout badges placed cleanly outside each edge so they never obscure the stamp artwork
                    let topText = measurement.topMM.map { String(format: "T %d%% · %.1fmm", measurement.topPercent, $0) } ?? "T \(measurement.topPercent)%"
                    let bottomText = measurement.bottomMM.map { String(format: "B %d%% · %.1fmm", measurement.bottomPercent, $0) } ?? "B \(measurement.bottomPercent)%"
                    let leftText = measurement.leftMM.map { String(format: "L %d%% · %.1fmm", measurement.leftPercent, $0) } ?? "L \(measurement.leftPercent)%"
                    let rightText = measurement.rightMM.map { String(format: "R %d%% · %.1fmm", measurement.rightPercent, $0) } ?? "R \(measurement.rightPercent)%"

                    let vOffset = max(24, fontSize * 1.1)
                    let hOffset = max(32, fontSize * 1.7)
                    drawCalloutPill(topText, centeredAt: CGPoint(x: midX, y: sRect.minY - vOffset))
                    drawCalloutPill(bottomText, centeredAt: CGPoint(x: midX, y: sRect.maxY + vOffset))
                    drawCalloutPill(leftText, centeredAt: CGPoint(x: sRect.minX - hOffset, y: midY))
                    drawCalloutPill(rightText, centeredAt: CGPoint(x: sRect.maxX + hOffset, y: midY))
                }
            }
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
        let rawPixels = try Pixels(source)
        let borderBg = estimateBorderBackground(in: rawPixels)

        // 1. Check for a stamp sitting inside a dark album mount on a light/colored album page
        // (even if neighboring stamps or mounts touch one edge of the handheld phone photo).
        // 1. Check for a stamp sitting inside a dark album mount on a light/colored album page
        // (even if neighboring stamps or mounts touch one edge of the handheld phone photo).
        if let pageLum = albumPagePerimeterBrightness(in: rawPixels),
           let mountCrop = extractStampFromDarkMount(source: source, pixels: rawPixels, pageBrightness: pageLum) {
            if let mountResult = try? analyzePrepared(
                source: mountCrop.image,
                sourceSize: mountCrop.image.size,
                sourceScale: sourceScale,
                forcedDarkBackground: true,
                wasExtractedFromScene: true
            ), mountResult.stampBounds != nil {
                if mountResult.designBounds != nil {
                    return mountResult
                }
                let s = mountResult.stampBounds!
                let fallbackDesign = s.insetBy(dx: s.width * 0.08, dy: s.height * 0.08)
                return Analysis(
                    image: mountResult.image,
                    imageSize: mountResult.imageSize,
                    stampBounds: s,
                    designBounds: fallbackDesign,
                    detectedFormat: mountResult.detectedFormat,
                    usedLightBackground: false,
                    lightBackgroundNeedsVerification: true,
                    wasPerspectiveCorrected: mountResult.wasPerspectiveCorrected,
                    wasExtractedFromScene: true,
                    issue: nil,
                    geometry: mountResult.geometry,
                    sourceScale: sourceScale
                )
            }
        }

        // 2. Standard dark- or light-background analysis with automatic 4-corner perspective rectification.
        if let primary = try? analyzePrepared(
            source: source,
            sourceSize: sourceSize,
            sourceScale: sourceScale,
            forcedDarkBackground: false,
            wasExtractedFromScene: false
        ), primary.stampBounds != nil, primary.designBounds != nil {
            return primary
        }

        // 3. Fallback: try dark-mount extraction even if the outer photo edge wasn't uniformly bright.
        if let mountCrop = extractStampFromDarkMount(source: source, pixels: rawPixels, pageBrightness: max(150, borderBg.color.brightness)) {
            if let mountResult = try? analyzePrepared(
                source: mountCrop.image,
                sourceSize: mountCrop.image.size,
                sourceScale: sourceScale,
                forcedDarkBackground: true,
                wasExtractedFromScene: true
            ), mountResult.stampBounds != nil, mountResult.designBounds != nil {
                return mountResult
            }
        }

        // 4. Non-blocking handheld fallback: estimate the central stamp region from edge energy so
        // the user immediately receives a live measurement and can refine corners with the magnifier.
        return handheldEstimatedFallback(source: source, pixels: rawPixels, sourceSize: sourceSize, sourceScale: sourceScale, isLightBackground: borderBg.isLight)
    }

    private static func analyzePrepared(
        source: UIImage,
        sourceSize: CGSize,
        sourceScale: CGFloat,
        forcedDarkBackground: Bool,
        wasExtractedFromScene: Bool
    ) throws -> Analysis {
        let rawPixels = try Pixels(source)
        let detectedBorder = estimateBorderBackground(in: rawPixels)
        let isLight = forcedDarkBackground ? false : detectedBorder.isLight
        let borderColor = forcedDarkBackground ? estimateDarkestBorderColor(in: rawPixels) : detectedBorder.color
        let padUIColor = UIColor(
            red: CGFloat(borderColor.red) / 255,
            green: CGFloat(borderColor.green) / 255,
            blue: CGFloat(borderColor.blue) / 255,
            alpha: 1
        )
        let edgePad: CGFloat = 14
        let paddedSize = CGSize(width: sourceSize.width + edgePad * 2, height: sourceSize.height + edgePad * 2)
        let paddedSource = render(size: paddedSize, fillColor: padUIColor) { _ in
            source.draw(in: CGRect(origin: CGPoint(x: edgePad, y: edgePad), size: sourceSize))
        }
        let paddedPixels = try Pixels(paddedSource)

        var workingSource = paddedSource
        var wasPerspectiveCorrected = false
        var regResult: RegistrationResult
        do {
            regResult = try register(paddedPixels, isLightBackground: isLight, allowLooseSkew: false)
        } catch let issue as Issue {
            return Analysis(image: source, imageSize: sourceSize, stampBounds: nil, designBounds: nil,
                            detectedFormat: .perforated, usedLightBackground: isLight,
                            lightBackgroundNeedsVerification: false,
                            wasPerspectiveCorrected: false,
                            wasExtractedFromScene: wasExtractedFromScene,
                            issue: issue, geometry: nil,
                            sourceScale: sourceScale)
        }

        // If the phone was tilted and caused trapezoid/perspective skew (> 2.6%), automatically
        // rectify the 4-corner quadrilateral via projective homography instead of failing.
        if regResult.maxSkew > 0.026,
           let quad = regResult.sourceQuad,
           let dewarped = dewarp(pixels: paddedPixels, quad: quad, fillColor: borderColor) {
            if let dewarpedPixels = try? Pixels(dewarped),
               let rectifiedReg = try? register(dewarpedPixels, isLightBackground: isLight, allowLooseSkew: true) {
                workingSource = dewarped
                regResult = rectifiedReg
                wasPerspectiveCorrected = true
            }
        }

        let geometry = regResult.geometry
        let straightened = render(size: geometry.imageSize, fillColor: padUIColor) { context in
            context.translateBy(x: -geometry.origin.x, y: -geometry.origin.y)
            context.rotate(by: -geometry.rotation.angle)
            workingSource.draw(at: .zero)
        }
        let detectedFormat = inferStampFormat(from: geometry)
        let straightenedPixels = try Pixels(straightened)

        if isLight {
            let minDim = max(1.0, min(geometry.frame.width, geometry.frame.height))
            let lockedOntoInk = perimeterLooksLikeInk(in: straightenedPixels, geometry: geometry, background: borderColor)
            if lockedOntoInk {
                let confirmedDesign = geometry.frame
                let expand = (minDim * 0.055).rounded()
                let imageRect = CGRect(origin: .zero, size: geometry.imageSize)
                let suggestedStamp = confirmedDesign.insetBy(dx: -expand, dy: -expand).intersection(imageRect)
                return Analysis(
                    image: straightened,
                    imageSize: geometry.imageSize,
                    stampBounds: suggestedStamp,
                    designBounds: confirmedDesign,
                    detectedFormat: .perforated,
                    usedLightBackground: true,
                    lightBackgroundNeedsVerification: true,
                    wasPerspectiveCorrected: wasPerspectiveCorrected,
                    wasExtractedFromScene: wasExtractedFromScene,
                    issue: nil,
                    geometry: nil,
                    sourceScale: sourceScale
                )
            }

            let design = try detectDesign(in: straightenedPixels, geometry: geometry)
            let margins = design.flatMap { Margins(stamp: geometry.frame, design: $0) }
            let allMarginsTiny = margins.map {
                max($0.left, $0.right, $0.top, $0.bottom) < minDim * 0.014
            } ?? true

            if design == nil || allMarginsTiny {
                let confirmedDesign = design ?? geometry.frame
                let expand = (minDim * 0.055).rounded()
                let imageRect = CGRect(origin: .zero, size: geometry.imageSize)
                let suggestedStamp = confirmedDesign.insetBy(dx: -expand, dy: -expand).intersection(imageRect)
                return Analysis(
                    image: straightened,
                    imageSize: geometry.imageSize,
                    stampBounds: suggestedStamp,
                    designBounds: confirmedDesign,
                    detectedFormat: .perforated,
                    usedLightBackground: true,
                    lightBackgroundNeedsVerification: true,
                    wasPerspectiveCorrected: wasPerspectiveCorrected,
                    wasExtractedFromScene: wasExtractedFromScene,
                    issue: nil,
                    geometry: nil,
                    sourceScale: sourceScale
                )
            }

            return Analysis(image: straightened, imageSize: geometry.imageSize, stampBounds: geometry.frame,
                            designBounds: design, detectedFormat: detectedFormat,
                            usedLightBackground: true,
                            lightBackgroundNeedsVerification: false,
                            wasPerspectiveCorrected: wasPerspectiveCorrected,
                            wasExtractedFromScene: wasExtractedFromScene,
                            issue: nil,
                            geometry: geometry, sourceScale: sourceScale)
        }

        let design = try detectDesign(in: straightenedPixels, geometry: geometry)
        return Analysis(image: straightened, imageSize: geometry.imageSize, stampBounds: geometry.frame,
                        designBounds: design, detectedFormat: detectedFormat,
                        usedLightBackground: false,
                        lightBackgroundNeedsVerification: false,
                        wasPerspectiveCorrected: wasPerspectiveCorrected,
                        wasExtractedFromScene: wasExtractedFromScene,
                        issue: design == nil ? .unclearDesign : nil,
                        geometry: geometry, sourceScale: sourceScale)
    }

    /// Rotates a stamp image by an arbitrary angle in degrees for manual straightening/deskewing.
    static func rotateImage(_ image: UIImage, byDegrees degrees: Double) -> UIImage {
        guard abs(degrees) > 0.01 else { return image }
        let radians = CGFloat(degrees * .pi / 180.0)
        let originalSize = image.size
        let rotatedRect = CGRect(origin: .zero, size: originalSize)
            .applying(CGAffineTransform(rotationAngle: radians))
        let newSize = CGSize(width: abs(rotatedRect.width).rounded(.up), height: abs(rotatedRect.height).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let fillBg: UIColor
        if let px = try? Pixels(image) {
            let est = estimateBorderBackground(in: px).color
            fillBg = UIColor(red: CGFloat(est.red) / 255, green: CGFloat(est.green) / 255, blue: CGFloat(est.blue) / 255, alpha: 1)
        } else {
            fillBg = background
        }
        return UIGraphicsImageRenderer(size: newSize, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setFillColor(fillBg.cgColor)
            ctx.fill(CGRect(origin: .zero, size: newSize))
            ctx.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.rotate(by: radians)
            image.draw(in: CGRect(x: -originalSize.width / 2, y: -originalSize.height / 2, width: originalSize.width, height: originalSize.height))
        }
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

    private static func render(size: CGSize, fillColor: UIColor = background, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(fillColor.cgColor)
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
        let width: Int
        let height: Int
        let mask: [Bool]
        let outline: [CGPoint]
        let area: Int

        func contains(_ point: CGPoint) -> Bool {
            point.x >= 0 && point.y >= 0 && point.x < CGFloat(width) && point.y < CGFloat(height)
                && mask[Int(point.y) * width + Int(point.x)]
        }
    }

    private static func estimateBorderBackground(in pixels: Pixels) -> (color: RGB, isLight: Bool) {
        let (width, height) = (pixels.width, pixels.height)
        let interval = max(1, max(width, height) / 120)
        var perimeter: [RGB] = []
        for x in stride(from: 0, to: width, by: interval) {
            perimeter.append(pixels.color(at: x))
            perimeter.append(pixels.color(at: (height - 1) * width + x))
        }
        for y in stride(from: 0, to: height, by: interval) {
            perimeter.append(pixels.color(at: y * width))
            perimeter.append(pixels.color(at: y * width + width - 1))
        }
        let sortedByBrightness = perimeter.sorted { $0.brightness < $1.brightness }
        let medianBrightness = sortedByBrightness[sortedByBrightness.count / 2].brightness
        if medianBrightness <= 145 {
            // Take the darker 35% of perimeter samples so perf tips touching a tight crop don't skew background color.
            let darkSlice = sortedByBrightness.prefix(max(4, sortedByBrightness.count * 35 / 100))
            return (RGB.median(of: Array(darkSlice)), false)
        } else {
            // Light/white background (eBay scans, album pages): use the brighter 50% of perimeter samples.
            let lightSlice = sortedByBrightness.suffix(max(4, sortedByBrightness.count / 2))
            return (RGB.median(of: Array(lightSlice)), true)
        }
    }

    private static func inferStampFormat(from geometry: Geometry) -> StampFormat {
        // Imperforate stamps have smooth, flat edge profiles; perforated stamps have deep periodic valleys.
        let minDim = max(1.0, min(geometry.frame.width, geometry.frame.height))
        var edgeSpreadRatios: [Double] = []
        for profile in geometry.profiles {
            let n = profile.count
            guard n >= 20 else { continue }
            let slice = profile[Int(Double(n) * 0.15)..<Int(Double(n) * 0.85)]
            let low = Double(percentile(slice, at: 0.15))
            let high = Double(percentile(slice, at: 0.88))
            edgeSpreadRatios.append((high - low) / Double(minDim))
        }
        let medianSpread = edgeSpreadRatios.isEmpty ? 0.02 : percentile(edgeSpreadRatios, at: 0.5)
        return medianSpread < 0.011 ? .imperforate : .perforated
    }

    private static func silhouette(for pixels: Pixels, isLightBackground: Bool, maximumSecondAreaRatio: Double = 0.48) throws -> Silhouette {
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

        let sortedPerim = perimeter.sorted { $0.brightness < $1.brightness }
        var foreground = [Bool](repeating: false, count: pixelCount)

        if !isLightBackground {
            let darkHalf = Array(sortedPerim.prefix(max(4, sortedPerim.count / 2)))
            let background = RGB.median(of: darkHalf)
            let noise = percentile(darkHalf.map { $0.distance(to: background) }, at: 0.85)
            guard background.brightness <= 145, noise <= 42 else { throw Issue.unclearStampOutline }
            let threshold = max(24, Int(2.4 * Double(noise) + 12))
            for y in 0..<height {
                try Task.checkCancellation()
                for pixel in (y * width)..<((y + 1) * width) {
                    foreground[pixel] = pixels.color(at: pixel).distance(to: background) > threshold
                }
            }
        } else {
            // Exterior flood-fill from image edges separates light/white scan & album backgrounds
            // while preserving interior white stamp artwork and unprinted margins.
            let lightHalf = Array(sortedPerim.suffix(max(4, sortedPerim.count / 2)))
            let background = RGB.median(of: lightHalf)
            let noise = percentile(lightHalf.map { $0.distance(to: background) }, at: 0.85)
            guard background.brightness > 145, noise <= 42 else { throw Issue.unclearStampOutline }
            let bgTolerance = min(28, max(8, Int(2.0 * Double(noise) + 5)))
            let edgeBarrier = max(12, Int(Double(noise) * 1.8 + 8))

            var isExterior = [Bool](repeating: false, count: pixelCount)
            var extQueue = [Int](repeating: 0, count: pixelCount)
            var extHead = 0
            var extTail = 0

            func seedExterior(_ index: Int) {
                guard !isExterior[index], pixels.color(at: index).distance(to: background) <= bgTolerance else { return }
                isExterior[index] = true
                extQueue[extTail] = index
                extTail += 1
            }

            for x in 0..<width {
                seedExterior(x)
                seedExterior((height - 1) * width + x)
            }
            for y in 0..<height {
                seedExterior(y * width)
                seedExterior(y * width + width - 1)
            }

            while extHead < extTail {
                if extHead & 0x3FFF == 0 { try Task.checkCancellation() }
                let pixel = extQueue[extHead]
                extHead += 1
                let currentColor = pixels.color(at: pixel)
                let x = pixel % width

                func stepTo(_ neighbor: Int) {
                    guard !isExterior[neighbor] else { return }
                    let nColor = pixels.color(at: neighbor)
                    guard nColor.distance(to: background) <= bgTolerance,
                          nColor.distance(to: currentColor) <= edgeBarrier else { return }
                    isExterior[neighbor] = true
                    extQueue[extTail] = neighbor
                    extTail += 1
                }

                if x > 0 { stepTo(pixel - 1) }
                if x < width - 1 { stepTo(pixel + 1) }
                if pixel >= width { stepTo(pixel - width) }
                if pixel < pixelCount - width { stepTo(pixel + width) }
            }

            for i in 0..<pixelCount {
                foreground[i] = !isExterior[i]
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
        guard Double(secondArea) <= Double(largestArea) * maximumSecondAreaRatio else { throw Issue.multipleStamps }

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
        return Silhouette(width: width, height: height, mask: foreground, outline: outline, area: largestArea)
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

    fileprivate static func evaluateFromBounds(
        stamp: CGRect,
        margins: Margins,
        format: StampFormat = .perforated,
        verifiedClearanceRatio: CGFloat? = nil
    ) -> (grade: Grade, exactScore: Int, clearanceStatus: ClearanceStatus, isJumbo: Bool) {
        let minDim = max(1, min(stamp.width, stamp.height))
        let hBalance = Double(min(margins.left, margins.right) / max(1, max(margins.left, margins.right)))
        let vBalance = Double(min(margins.top, margins.bottom) / max(1, max(margins.top, margins.bottom)))
        let worstBalance = min(hBalance, vBalance)
        let bestBalance = max(hBalance, vBalance)
        let avgBorderRatio = ((margins.left + margins.right) / max(1, stamp.width)
                              + (margins.top + margins.bottom) / max(1, stamp.height)) / 2.0

        // Imperforates have no perforation teeth eating into the outer paper margin.
        let perfAllowance: CGFloat = format == .imperforate ? 0.0 : 0.015
        let effectiveClearance = verifiedClearanceRatio ?? (margins.minimum / minDim - perfAllowance)

        let clearanceStatus: ClearanceStatus
        if effectiveClearance < -0.002 {
            clearanceStatus = .touchingOrCutIn
        } else if effectiveClearance < 0.016 {
            clearanceStatus = .tight
        } else if effectiveClearance >= 0.045 {
            clearanceStatus = .generous
        } else {
            clearanceStatus = .clear
        }

        // PSE-aligned numeric grading tiers (50 Avg through 100 Gem)
        let grade: Grade
        if effectiveClearance < -0.004 || worstBalance < 0.25 {
            grade = .average
        } else if effectiveClearance < 0.008 || worstBalance < 0.40 {
            grade = .veryGoodFine
        } else if effectiveClearance < 0.015 || worstBalance < 0.54 {
            grade = .fine
        } else if effectiveClearance < 0.024 || worstBalance < 0.65 {
            grade = .fineToVeryFine
        } else if effectiveClearance < 0.030 || worstBalance < 0.75 {
            grade = .veryFine
        } else if worstBalance < 0.84 {
            grade = .veryFineToExtremelyFine
        } else if worstBalance < 0.90 {
            grade = .extremelyFine
        } else if worstBalance < 0.94 {
            grade = .extremelyFineToSuperb
        } else if worstBalance < 0.97 || avgBorderRatio < 0.135 {
            grade = .superb
        } else {
            grade = .gem
        }

        // Continuous EzGrader-style numeric score anchored cleanly to the PSE tier
        let blended = worstBalance * 0.78 + bestBalance * 0.22
        let rawContinuous = Int((45.0 + blended * 55.0).rounded())
        let clampedExact = min(100, max(50, min(grade.numericScore + 2, max(grade.numericScore - 2, rawContinuous))))
        let exactScore = grade == .gem ? 100 : (grade == .average ? min(54, rawContinuous) : clampedExact)

        let isJumbo = grade >= .extremelyFine && avgBorderRatio >= 0.155 && clearanceStatus == .generous
        return (grade: grade, exactScore: exactScore, clearanceStatus: clearanceStatus, isJumbo: isJumbo)
    }

    fileprivate struct Geometry: Sendable {
        let bounds: CGRect
        let frame: CGRect
        let origin: CGPoint
        let rotation: Rotation
        let profiles: [[Int]]
        let imageSize: CGSize

        func evaluate(
            for design: CGRect,
            margins: Margins,
            format: StampFormat = .perforated
        ) -> (grade: Grade, exactScore: Int, clearanceStatus: ClearanceStatus, isJumbo: Bool)? {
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
            let clearanceRatio = (clearances.min() ?? 0) / max(1, min(frame.width, frame.height))
            return StampCenteringAnalyzer.evaluateFromBounds(
                stamp: frame,
                margins: margins,
                format: format,
                verifiedClearanceRatio: clearanceRatio
            )
        }
    }

    private typealias Quad = StampImageSegmenter.StampQuad

    private struct RegistrationResult {
        let geometry: Geometry
        let maxSkew: CGFloat
        let sourceQuad: Quad?
    }

    private static func albumPagePerimeterBrightness(in pixels: Pixels) -> Double? {
        let (width, height) = (pixels.width, pixels.height)
        guard width >= 40, height >= 40 else { return nil }
        // Step a few pixels inward to skip any 1–4px vignette or screenshot border anti-aliasing.
        let inset = min(6, min(width, height) / 25)
        let interval = max(1, max(width, height) / 120)
        var perimeterLums: [Double] = []
        for x in stride(from: inset, to: width - inset, by: interval) {
            perimeterLums.append(pixels.color(at: inset * width + x).brightness)
            perimeterLums.append(pixels.color(at: (height - 1 - inset) * width + x).brightness)
        }
        for y in stride(from: inset, to: height - inset, by: interval) {
            perimeterLums.append(pixels.color(at: y * width + inset).brightness)
            perimeterLums.append(pixels.color(at: y * width + (width - 1 - inset)).brightness)
        }
        guard !perimeterLums.isEmpty else { return nil }
        let brightSamples = perimeterLums.filter { $0 >= 110 }
        // Require at least 35% of the photo perimeter to be light/album-page brightness.
        guard Double(brightSamples.count) / Double(perimeterLums.count) >= 0.35 else { return nil }
        return percentile(brightSamples, at: 0.65)
    }

    private static func estimateDarkestBorderColor(in pixels: Pixels) -> RGB {
        let (width, height) = (pixels.width, pixels.height)
        let interval = max(1, max(width, height) / 120)
        var perimeter: [RGB] = []
        for x in stride(from: 0, to: width, by: interval) {
            perimeter.append(pixels.color(at: x))
            perimeter.append(pixels.color(at: (height - 1) * width + x))
        }
        for y in stride(from: 0, to: height, by: interval) {
            perimeter.append(pixels.color(at: y * width))
            perimeter.append(pixels.color(at: y * width + width - 1))
        }
        let sorted = perimeter.sorted { $0.brightness < $1.brightness }
        let darkSlice = sorted.prefix(max(4, sorted.count * 35 / 100))
        return RGB.median(of: Array(darkSlice))
    }

    /// Use the same tooth-tip measurements as the centering tool, without its
    /// estimated fallback. An automatic crop must account for the entire outline.
    static func singleStampOutline(in image: CGImage) -> StampImageSegmenter.StampQuad? {
        let scale = min(1, 960 / CGFloat(max(image.width, image.height)))
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(),
                          height: (CGFloat(image.height) * scale).rounded())
        guard min(size.width, size.height) >= 64, !Task.isCancelled else { return nil }
        let sample = render(size: size) { _ in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
        guard let pixels = try? Pixels(sample) else { return nil }
        let background = estimateBorderBackground(in: pixels)
        guard let subject = try? silhouette(for: pixels, isLightBackground: background.isLight, maximumSecondAreaRatio: 0.10),
              let fit = try? register(subject, allowLooseSkew: false),
              let quad = fit.sourceQuad else { return nil }
        let geometry = fit.geometry
        let bounds = geometry.bounds
        let area = bounds.width * bounds.height
        let coverage = area / (size.width * size.height)
        guard min(bounds.width, bounds.height) >= 60,
              (0.32...3.1).contains(bounds.width / bounds.height),
              coverage >= 0.06, CGFloat(subject.area) >= area * 0.70,
              fit.maxSkew < 0.07,
              quad.padded(by: 0.025).contains(subject.outline) else { return nil }
        // Avoid resampling a stamp that is already straight and tightly framed.
        if coverage > 0.75, abs(geometry.rotation.angle) < 0.01, fit.maxSkew < 0.01 { return nil }

        if background.isLight {
            let upright = render(size: geometry.imageSize) { context in
                context.translateBy(x: -geometry.origin.x, y: -geometry.origin.y)
                context.rotate(by: -geometry.rotation.angle)
                sample.draw(at: .zero)
            }
            guard let aligned = try? Pixels(upright),
                  !perimeterLooksLikeInk(in: aligned, geometry: geometry, background: background.color,
                                         requirePaperContrast: true) else { return nil }
        }
        let full = CGAffineTransform(scaleX: CGFloat(image.width) / size.width, y: CGFloat(image.height) / size.height)
        return Quad(topLeft: quad.topLeft.applying(full), topRight: quad.topRight.applying(full),
                    bottomRight: quad.bottomRight.applying(full), bottomLeft: quad.bottomLeft.applying(full))
    }

    private static func register(_ pixels: Pixels, isLightBackground: Bool, allowLooseSkew: Bool) throws -> RegistrationResult {
        let subject = try silhouette(for: pixels, isLightBackground: isLightBackground)
        return try register(subject, allowLooseSkew: allowLooseSkew)
    }

    private static func register(_ subject: Silhouette, allowLooseSkew: Bool) throws -> RegistrationResult {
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
        guard min(width, height) >= 32, CGFloat(subject.area) / (width * height) >= 0.45 else {
            throw Issue.unclearStampOutline
        }
        let trim = min(36, max(6, (min(width, height) * 0.07).rounded()))
        let bounds = CGRect(x: trim, y: trim, width: width, height: height)
        let origin = CGPoint(x: best.bounds.minX - trim - 0.5, y: best.bounds.minY - trim - 0.5)
        let profiles = Side.allCases.map { side in
            let length = Int(side.isHorizontal ? width : height)
            let depthLimit = Int((side.isHorizontal ? height : width) * 0.30)
            return (0..<length).map { position in
                for depth in -2..<depthLimit {
                    let point = side.point(on: bounds, position: CGFloat(position) + 0.5, depth: CGFloat(depth) + 0.5)
                    let source = best.sourcePoint(point, origin: origin)
                    if subject.contains(source) {
                        return depth
                    }
                }
                return depthLimit
            }
        }

        // Fit a robust line (Theil-Sen median slope over 4 tooth-tip quarters) to each edge
        // so handheld camera tilt is measured cleanly and rectified via homography instead of failing.
        struct EdgeLine {
            let intercept: CGFloat // depth at position 0
            let slope: CGFloat     // d(depth)/d(position)
            let skewRatio: CGFloat
        }

        let quarterStarts: [CGFloat] = [0.12, 0.31, 0.50, 0.69]
        let edgeLines: [EdgeLine] = profiles.map { profile in
            let length = max(1, CGFloat(profile.count))
            let pts: [(CGFloat, CGFloat)] = quarterStarts.map { start in
                let lo = Int(length * start)
                let hi = min(profile.count, max(lo + 1, Int((length * (start + 0.18)).rounded(.up))))
                let depth = CGFloat(percentile(profile[lo..<hi], at: 0.22))
                return (length * (start + 0.09), depth)
            }
            var slopes: [CGFloat] = []
            for i in 0..<pts.count {
                for j in (i + 1)..<pts.count {
                    let dx = pts[j].0 - pts[i].0
                    if abs(dx) > 1 {
                        slopes.append((pts[j].1 - pts[i].1) / dx)
                    }
                }
            }
            let medianSlope = slopes.isEmpty ? 0 : percentile(slopes, at: 0.5)
            let intercepts = pts.map { $0.1 - medianSlope * $0.0 }
            let medianIntercept = intercepts.isEmpty ? 0 : percentile(intercepts, at: 0.5)
            let depths = pts.map(\.1)
            let spread = (depths.max() ?? 0) - (depths.min() ?? 0)
            return EdgeLine(intercept: medianIntercept, slope: medianSlope, skewRatio: spread / length)
        }

        let maxSkew = edgeLines.map(\.skewRatio).max() ?? 0
        // Reject only genuinely unrecoverable extreme skew (> 40%)
        if !allowLooseSkew && maxSkew > 0.40 {
            throw Issue.perspective
        }

        // Compute the 4 corner intersections in rotated-canvas coordinates, then map back to source pixels.
        let topL = edgeLines[Side.top.rawValue]
        let botL = edgeLines[Side.bottom.rawValue]
        let leftL = edgeLines[Side.left.rawValue]
        let rightL = edgeLines[Side.right.rawValue]

        func intersect(horizontal: EdgeLine, isTop: Bool, vertical: EdgeLine, isLeft: Bool) -> CGPoint? {
            // Horizontal edge in bounds-local coords:
            //   top:    y = h_a + h_b * x
            //   bottom: y = height - (h_a + h_b * x)
            // Vertical edge in bounds-local coords:
            //   left:   x = v_a + v_b * y
            //   right:  x = width - (v_a + v_b * y)
            let hy0: CGFloat = isTop ? horizontal.intercept : (height - horizontal.intercept)
            let hySlope: CGFloat = isTop ? horizontal.slope : -horizontal.slope
            let vx0: CGFloat = isLeft ? vertical.intercept : (width - vertical.intercept)
            let vxSlope: CGFloat = isLeft ? vertical.slope : -vertical.slope
            let denom = 1.0 - vxSlope * hySlope
            guard abs(denom) > 0.15 else { return nil }
            let x = (vx0 + vxSlope * hy0) / denom
            let y = hy0 + hySlope * x
            return CGPoint(x: bounds.minX + x, y: bounds.minY + y)
        }

        var sourceQuad: Quad? = nil
        if let tl = intersect(horizontal: topL, isTop: true, vertical: leftL, isLeft: true),
           let tr = intersect(horizontal: topL, isTop: true, vertical: rightL, isLeft: false),
           let bl = intersect(horizontal: botL, isTop: false, vertical: leftL, isLeft: true),
           let br = intersect(horizontal: botL, isTop: false, vertical: rightL, isLeft: false) {
            sourceQuad = Quad(
                topLeft: best.sourcePoint(tl, origin: origin),
                topRight: best.sourcePoint(tr, origin: origin),
                bottomRight: best.sourcePoint(br, origin: origin),
                bottomLeft: best.sourcePoint(bl, origin: origin)
            )
        }

        // Reference the typical tooth tip or cut edge so individual stray fibers do not move the frame.
        let insets = profiles.map { profile in
            let length = CGFloat(profile.count)
            return CGFloat(percentile(profile[Int(length * 0.12)..<Int((length * 0.88).rounded(.up))], at: 0.18))
        }
        let frame = CGRect(x: trim + insets[Side.left.rawValue], y: trim + insets[Side.top.rawValue],
                           width: max(8, width - insets[Side.left.rawValue] - insets[Side.right.rawValue]),
                           height: max(8, height - insets[Side.top.rawValue] - insets[Side.bottom.rawValue]))
        let geometry = Geometry(bounds: bounds, frame: frame, origin: origin, rotation: best, profiles: profiles,
                                imageSize: CGSize(width: width + 2 * trim, height: height + 2 * trim))
        return RegistrationResult(geometry: geometry, maxSkew: maxSkew, sourceQuad: sourceQuad)
    }

    /// Rectifies a perspective-tilted quadrilateral into a straight, square-cornered image using
    /// an exact 3×3 projective homography and bilinear interpolation.
    private static func dewarp(pixels: Pixels, quad: Quad, fillColor: RGB) -> UIImage? {
        func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot(a.x - b.x, a.y - b.y)
        }
        let stampW = ((dist(quad.topLeft, quad.topRight) + dist(quad.bottomLeft, quad.bottomRight)) * 0.5).rounded()
        let stampH = ((dist(quad.topLeft, quad.bottomLeft) + dist(quad.topRight, quad.bottomRight)) * 0.5).rounded()
        guard stampW >= 36, stampH >= 36, max(stampW, stampH) <= 1500 else { return nil }

        let pad: CGFloat = min(36, max(16, (min(stampW, stampH) * 0.08).rounded()))
        let outW = Int(stampW + pad * 2)
        let outH = Int(stampH + pad * 2)

        // Solve H mapping destination rect corners (pad, pad)...(pad+stampW, pad+stampH) -> source quad corners
        let dstPts: [CGPoint] = [
            CGPoint(x: pad, y: pad),
            CGPoint(x: pad + stampW, y: pad),
            CGPoint(x: pad, y: pad + stampH),
            CGPoint(x: pad + stampW, y: pad + stampH)
        ]
        let srcPts: [CGPoint] = [quad.topLeft, quad.topRight, quad.bottomLeft, quad.bottomRight]

        guard let h = solveHomography(from: dstPts, to: srcPts) else { return nil }

        var outRGBA = [UInt8](repeating: 255, count: outW * outH * 4)
        let fillR = UInt8(clamping: fillColor.red)
        let fillG = UInt8(clamping: fillColor.green)
        let fillB = UInt8(clamping: fillColor.blue)
        let srcW = pixels.width
        let srcH = pixels.height
        let srcData = pixels.rgba

        for v in 0..<outH {
            let vf = Double(v) + 0.5
            let rowBase = v * outW * 4
            for u in 0..<outW {
                let uf = Double(u) + 0.5
                let denom = h[6] * uf + h[7] * vf + 1.0
                let dstIdx = rowBase + u * 4
                guard abs(denom) > 1e-6 else {
                    outRGBA[dstIdx] = fillR; outRGBA[dstIdx + 1] = fillG; outRGBA[dstIdx + 2] = fillB; outRGBA[dstIdx + 3] = 255
                    continue
                }
                let sx = (h[0] * uf + h[1] * vf + h[2]) / denom - 0.5
                let sy = (h[3] * uf + h[4] * vf + h[5]) / denom - 0.5
                let x0 = Int(floor(sx))
                let y0 = Int(floor(sy))
                guard x0 >= 0, y0 >= 0, x0 + 1 < srcW, y0 + 1 < srcH else {
                    outRGBA[dstIdx] = fillR; outRGBA[dstIdx + 1] = fillG; outRGBA[dstIdx + 2] = fillB; outRGBA[dstIdx + 3] = 255
                    continue
                }
                let fx = sx - Double(x0)
                let fy = sy - Double(y0)
                let w00 = (1 - fx) * (1 - fy)
                let w10 = fx * (1 - fy)
                let w01 = (1 - fx) * fy
                let w11 = fx * fy

                let i00 = (y0 * srcW + x0) * 4
                let i10 = i00 + 4
                let i01 = i00 + srcW * 4
                let i11 = i01 + 4

                let r = w00 * Double(srcData[i00]) + w10 * Double(srcData[i10]) + w01 * Double(srcData[i01]) + w11 * Double(srcData[i11])
                let g = w00 * Double(srcData[i00 + 1]) + w10 * Double(srcData[i10 + 1]) + w01 * Double(srcData[i01 + 1]) + w11 * Double(srcData[i11 + 1])
                let b = w00 * Double(srcData[i00 + 2]) + w10 * Double(srcData[i10 + 2]) + w01 * Double(srcData[i01 + 2]) + w11 * Double(srcData[i11 + 2])

                outRGBA[dstIdx] = UInt8(clamping: Int(r.rounded()))
                outRGBA[dstIdx + 1] = UInt8(clamping: Int(g.rounded()))
                outRGBA[dstIdx + 2] = UInt8(clamping: Int(b.rounded()))
                outRGBA[dstIdx + 3] = 255
            }
        }

        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(outRGBA) as CFData),
              let cgImage = CGImage(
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
            return nil
        }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    private static func solveHomography(from src: [CGPoint], to dst: [CGPoint]) -> [Double]? {
        guard src.count == 4, dst.count == 4 else { return nil }
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let x = Double(src[i].x), y = Double(src[i].y)
            let u = Double(dst[i].x), v = Double(dst[i].y)
            a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        // Gaussian elimination with partial pivoting
        for col in 0..<8 {
            var pivot = col
            for row in (col + 1)..<8 where abs(a[row][col]) > abs(a[pivot][col]) {
                pivot = row
            }
            guard abs(a[pivot][col]) > 1e-10 else { return nil }
            if pivot != col { a.swapAt(col, pivot) }
            let div = a[col][col]
            for k in col..<9 { a[col][k] /= div }
            for row in 0..<8 where row != col {
                let factor = a[row][col]
                guard abs(factor) > 1e-12 else { continue }
                for k in col..<9 { a[row][k] -= factor * a[col][k] }
            }
        }
        return (0..<8).map { a[$0][8] }
    }

    /// Isolates a stamp sitting inside a dark album mount (e.g. Hawid/Showgard mount on a light album page),
    /// trimming away album text, neighboring stamps, and glossy empty mount glare.
    private static func extractStampFromDarkMount(source: UIImage, pixels: Pixels, pageBrightness: Double) -> (image: UIImage, rect: CGRect)? {
        let (width, height) = (pixels.width, pixels.height)
        guard width >= 80, height >= 80 else { return nil }
        let pixelCount = width * height
        let darkThreshold = min(68.0, max(48.0, pageBrightness - 88.0))

        // 1. Find dark mount pixels (skipping outermost 3px border so a dark screenshot/vignette rim
        // never bridges the album mount across the entire photo perimeter).
        var isDark = [Bool](repeating: false, count: pixelCount)
        var lumGrid = [Double](repeating: 0, count: pixelCount)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let lum = pixels.color(at: i).brightness
                lumGrid[i] = lum
                if x >= 3 && x < width - 3 && y >= 3 && y < height - 3 {
                    isDark[i] = lum < darkThreshold
                }
            }
        }

        // 2. Find connected dark regions overlapping the central 70% of the frame (where the user aimed)
        let centerRect = CGRect(
            x: CGFloat(width) * 0.15,
            y: CGFloat(height) * 0.15,
            width: CGFloat(width) * 0.70,
            height: CGFloat(height) * 0.70
        )
        var labels = [Int32](repeating: 0, count: pixelCount)
        var queue = [Int](repeating: 0, count: pixelCount)
        var label: Int32 = 0
        struct DarkComp {
            let bounds: CGRect
            let area: Int
            let avgLum: Double
            let sampleColors: [RGB]
        }
        var allDarkComps: [DarkComp] = []
        var bestMountBounds: CGRect?
        var bestMountColor = RGB(red: 24, green: 24, blue: 28)
        var bestMountScore = 0.0

        for start in 0..<pixelCount where isDark[start] && labels[start] == 0 {
            label += 1
            labels[start] = label
            queue[0] = start
            var head = 0
            var tail = 1
            var minX = width, maxX = 0, minY = height, maxY = 0
            var centerHits = 0

            while head < tail {
                let p = queue[head]
                head += 1
                let x = p % width
                let y = p / width
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if centerRect.contains(CGPoint(x: x, y: y)) { centerHits += 1 }

                func visit(_ n: Int) {
                    guard isDark[n], labels[n] == 0 else { return }
                    labels[n] = label
                    queue[tail] = n
                    tail += 1
                }
                if x > 0 { visit(p - 1) }
                if x < width - 1 { visit(p + 1) }
                if y > 0 { visit(p - width) }
                if y < height - 1 { visit(p + width) }
            }

            let boxW = maxX - minX + 1
            let boxH = maxY - minY + 1
            let boxArea = boxW * boxH
            var darkSum = 0.0
            for idx in 0..<tail { darkSum += lumGrid[queue[idx]] }
            let avgDarkLum = darkSum / Double(tail)
            if tail >= 120 && avgDarkLum <= 62.0 && Double(boxArea) <= Double(pixelCount) * 0.70 {
                var sampleColors: [RGB] = []
                let step = max(1, tail / 120)
                for idx in stride(from: 0, to: tail, by: step) {
                    sampleColors.append(pixels.color(at: queue[idx]))
                }
                allDarkComps.append(DarkComp(
                    bounds: CGRect(x: minX, y: minY, width: boxW, height: boxH),
                    area: tail,
                    avgLum: avgDarkLum,
                    sampleColors: sampleColors
                ))
            }

            // A dark album mount is a frame/U-shaped border around a bright stamp (low dark fill ratio inside its bbox).
            let darkFillRatio = Double(tail) / Double(max(1, boxArea))
            guard centerHits > 40,
                  boxW >= width / 4,
                  boxH >= height / 4,
                  darkFillRatio <= 0.48,
                  avgDarkLum <= 56.0,
                  Double(boxArea) >= Double(pixelCount) * 0.08,
                  Double(boxArea) <= Double(pixelCount) * 0.85 else { continue }

            // Confirm bright album page exists outside the mount on at least 2 sides (prevents matching
            // dark ink ovals inside a tightly cropped single stamp on a dark background).
            var brightOuterSides = 0
            if minY >= 12 {
                var sum = 0.0, cnt = 0
                for y in stride(from: max(4, minY - 28), to: minY - 2, by: 3) {
                    for x in stride(from: minX, to: maxX, by: 6) { sum += lumGrid[y * width + x]; cnt += 1 }
                }
                if cnt > 0 && sum / Double(cnt) >= 115 { brightOuterSides += 1 }
            }
            if height - 1 - maxY >= 12 {
                var sum = 0.0, cnt = 0
                for y in stride(from: maxY + 3, to: min(height - 4, maxY + 28), by: 3) {
                    for x in stride(from: minX, to: maxX, by: 6) { sum += lumGrid[y * width + x]; cnt += 1 }
                }
                if cnt > 0 && sum / Double(cnt) >= 115 { brightOuterSides += 1 }
            }
            if minX >= 12 {
                var sum = 0.0, cnt = 0
                for x in stride(from: max(4, minX - 28), to: minX - 2, by: 3) {
                    for y in stride(from: minY, to: maxY, by: 6) { sum += lumGrid[y * width + x]; cnt += 1 }
                }
                if cnt > 0 && sum / Double(cnt) >= 115 { brightOuterSides += 1 }
            }
            if width - 1 - maxX >= 12 {
                var sum = 0.0, cnt = 0
                for x in stride(from: maxX + 3, to: min(width - 4, maxX + 28), by: 3) {
                    for y in stride(from: minY, to: maxY, by: 6) { sum += lumGrid[y * width + x]; cnt += 1 }
                }
                if cnt > 0 && sum / Double(cnt) >= 115 { brightOuterSides += 1 }
            }
            guard brightOuterSides >= 2 else { continue }

            // Check that the mount box actually encloses bright stamp paper inside it (not just solid dark ink!)
            var brightInside = 0
            let insetX = max(4, boxW / 12)
            let insetY = max(4, boxH / 12)
            if maxX - insetX > minX + insetX, maxY - insetY > minY + insetY {
                for y in stride(from: minY + insetY, to: maxY - insetY, by: 2) {
                    for x in stride(from: minX + insetX, to: maxX - insetX, by: 2) {
                        if lumGrid[y * width + x] > darkThreshold + 45 {
                            brightInside += 1
                        }
                    }
                }
            }
            let sampleTotal = max(1, ((boxW - 2 * insetX) / 2) * ((boxH - 2 * insetY) / 2))
            let brightRatio = Double(brightInside) / Double(sampleTotal)
            guard brightRatio >= 0.14 else { continue }

            let score = Double(boxArea) * min(1.0, brightRatio * 2.0)
            if score > bestMountScore {
                bestMountScore = score
                bestMountBounds = CGRect(x: minX, y: minY, width: boxW, height: boxH)
                var sampleColors: [RGB] = []
                let step = max(1, tail / 200)
                for idx in stride(from: 0, to: tail, by: step) {
                    sampleColors.append(pixels.color(at: queue[idx]))
                }
                if !sampleColors.isEmpty {
                    bestMountColor = RGB.median(of: sampleColors)
                }
            }
        }

        guard var mountBox = bestMountBounds else { return nil }

        // Merge any dark mount border fragment (e.g., top-left or top-right mount corner separated by a glare streak)
        // that sits immediately adjacent to the primary mount frame without crossing into neighboring album rows.
        let mergeGap = max(16.0, min(CGFloat(width), CGFloat(height)) * 0.08)
        for comp in allDarkComps {
            guard comp.bounds != mountBox else { continue }
            let expanded = mountBox.insetBy(dx: -mergeGap, dy: -mergeGap)
            guard expanded.intersects(comp.bounds) else { continue }
            let unionBox = mountBox.union(comp.bounds)
            // Only merge fragments that extend cleanly along the mount's horizontal/vertical span (not a full-width neighbor row)
            guard unionBox.width <= mountBox.width * 1.35,
                  unionBox.height <= mountBox.height * 1.45,
                  unionBox.width * unionBox.height <= CGFloat(pixelCount) * 0.72 else { continue }
            mountBox = unionBox
        }

        // 3. Inside the mount box, trim smooth/featureless glossy empty mount strips using edge energy
        // (step 8px inside mountBox to skip the mount's own outer edge against the bright album page).
        let borderSkip = min(10, max(5, min(Int(mountBox.width), Int(mountBox.height)) / 24))
        let mMinX = max(2, Int(mountBox.minX) + borderSkip)
        let mMaxX = min(width - 3, Int(mountBox.maxX) - borderSkip)
        let mMinY = max(2, Int(mountBox.minY) + borderSkip)
        let mMaxY = min(height - 3, Int(mountBox.maxY) - borderSkip)
        guard mMaxX - mMinX >= 32, mMaxY - mMinY >= 32 else { return nil }

        let innerW = mMaxX - mMinX + 1
        let innerH = mMaxY - mMinY + 1
        var colEnergy = [Int](repeating: 0, count: innerW)
        var rowEnergy = [Int](repeating: 0, count: innerH)

        for y in mMinY...mMaxY {
            for x in mMinX...mMaxX {
                let gx = abs(lumGrid[y * width + (x + 1)] - lumGrid[y * width + (x - 1)])
                let gy = abs(lumGrid[(y + 1) * width + x] - lumGrid[(y - 1) * width + x])
                if gx + gy > 26 {
                    colEnergy[x - mMinX] += 1
                    rowEnergy[y - mMinY] += 1
                }
            }
        }

        let colMin = max(4, innerH / 16)
        let rowMin = max(4, innerW / 16)

        func sustainedRange(_ counts: [Int], minCount: Int) -> Range<Int>? {
            let win = max(2, counts.count / 40)
            func active(at idx: Int) -> Bool {
                guard counts[idx] >= minCount else { return false }
                let lo = max(0, idx - win), hi = min(counts.count - 1, idx + win)
                var hits = 0
                for i in lo...hi where counts[i] >= minCount { hits += 1 }
                return hits >= 2
            }
            guard let first = counts.indices.first(where: active),
                  let last = counts.indices.last(where: active),
                  last - first >= 24 else { return nil }
            return first..<(last + 1)
        }

        guard let xRange = sustainedRange(colEnergy, minCount: colMin),
              let yRange = sustainedRange(rowEnergy, minCount: rowMin) else { return nil }

        // Keep a clean dark mount collar around the stamp so dark-background registration sees all 4 perf edges.
        let collar = 12
        let stampWorldMinX = mMinX + xRange.lowerBound
        let stampWorldMaxX = mMinX + xRange.upperBound
        let stampWorldMinY = mMinY + yRange.lowerBound
        let stampWorldMaxY = mMinY + yRange.upperBound

        let cropMinX = max(0, stampWorldMinX - collar)
        let cropMaxX = min(width, stampWorldMaxX + collar)
        let cropMinY = max(0, stampWorldMinY - collar)
        let cropMaxY = min(height, stampWorldMaxY + collar)
        let cropW = cropMaxX - cropMinX
        let cropH = cropMaxY - cropMinY
        guard cropW >= 40, cropH >= 40 else { return nil }

        // Build the cropped image: replace any album-page bleed or smooth glossy mount outside the stamp's
        // edge-energy envelope with the mount's actual dark RGB color, and normalize dark mount pixels inside
        // the narrow collar so uneven mount illumination never splits or blurs the perforation silhouette.
        let mountDark = bestMountColor
        let stampStartX = stampWorldMinX - cropMinX
        let stampEndX = stampWorldMaxX - cropMinX
        let stampStartY = stampWorldMinY - cropMinY
        let stampEndY = stampWorldMaxY - cropMinY

        var cropRGBA = [UInt8](repeating: 255, count: cropW * cropH * 4)
        for y in 0..<cropH {
            let sy = cropMinY + y
            for x in 0..<cropW {
                let sx = cropMinX + x
                let dstIdx = (y * cropW + x) * 4
                let outsideStampStrip = x < stampStartX - 1 || x > stampEndX + 1 || y < stampStartY - 1 || y > stampEndY + 1
                let nearBorderDark = (x < stampStartX + 4 || x > stampEndX - 4 || y < stampStartY + 4 || y > stampEndY - 4)
                    && lumGrid[sy * width + sx] < darkThreshold + 24
                if outsideStampStrip || nearBorderDark {
                    cropRGBA[dstIdx] = UInt8(mountDark.red)
                    cropRGBA[dstIdx + 1] = UInt8(mountDark.green)
                    cropRGBA[dstIdx + 2] = UInt8(mountDark.blue)
                    cropRGBA[dstIdx + 3] = 255
                } else {
                    let srcIdx = (sy * width + sx) * 4
                    cropRGBA[dstIdx] = pixels.rgba[srcIdx]
                    cropRGBA[dstIdx + 1] = pixels.rgba[srcIdx + 1]
                    cropRGBA[dstIdx + 2] = pixels.rgba[srcIdx + 2]
                    cropRGBA[dstIdx + 3] = 255
                }
            }
        }

        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(cropRGBA) as CFData),
              let cgImage = CGImage(
                width: cropW,
                height: cropH,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: cropW * 4,
                space: space,
                bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }

        let croppedUIImage = UIImage(cgImage: cgImage, scale: 1, orientation: .up)
        return (croppedUIImage, CGRect(x: cropMinX, y: cropMinY, width: cropW, height: cropH))
    }

    /// Non-blocking fallback for heavily cluttered or angled handheld photos: estimates the central stamp
    /// bounds from high-contrast edge energy so the user gets an immediate measurement and can fine-tune corners.
    private static func handheldEstimatedFallback(
        source: UIImage,
        pixels: Pixels,
        sourceSize: CGSize,
        sourceScale: CGFloat,
        isLightBackground: Bool
    ) -> Analysis {
        let (width, height) = (pixels.width, pixels.height)
        var colEnergy = [Int](repeating: 0, count: width)
        var rowEnergy = [Int](repeating: 0, count: height)
        let xLo = width / 10, xHi = width - width / 10
        let yLo = height / 10, yHi = height - height / 10

        if xHi > xLo + 4, yHi > yLo + 4 {
            for y in yLo..<yHi {
                for x in xLo..<xHi {
                    let cL = pixels.color(at: y * width + (x - 1)).brightness
                    let cR = pixels.color(at: y * width + (x + 1)).brightness
                    let cT = pixels.color(at: (y - 1) * width + x).brightness
                    let cB = pixels.color(at: (y + 1) * width + x).brightness
                    if abs(cR - cL) + abs(cB - cT) > 28 {
                        colEnergy[x] += 1
                        rowEnergy[y] += 1
                    }
                }
            }
        }

        let colThresh = max(4, (yHi - yLo) / 14)
        let rowThresh = max(4, (xHi - xLo) / 14)
        let estMinX = CGFloat(colEnergy.indices.first(where: { $0 >= xLo && colEnergy[$0] >= colThresh }) ?? Int(sourceSize.width * 0.14))
        let estMaxX = CGFloat(colEnergy.indices.last(where: { $0 < xHi && colEnergy[$0] >= colThresh }) ?? Int(sourceSize.width * 0.86))
        let estMinY = CGFloat(rowEnergy.indices.first(where: { $0 >= yLo && rowEnergy[$0] >= rowThresh }) ?? Int(sourceSize.height * 0.14))
        let estMaxY = CGFloat(rowEnergy.indices.last(where: { $0 < yHi && rowEnergy[$0] >= rowThresh }) ?? Int(sourceSize.height * 0.86))

        let stampRect: CGRect
        if estMaxX - estMinX >= sourceSize.width * 0.25, estMaxY - estMinY >= sourceSize.height * 0.25 {
            stampRect = CGRect(x: estMinX, y: estMinY, width: estMaxX - estMinX, height: estMaxY - estMinY)
        } else {
            stampRect = CGRect(origin: .zero, size: sourceSize).insetBy(dx: sourceSize.width * 0.14, dy: sourceSize.height * 0.14)
        }
        let designRect = stampRect.insetBy(dx: stampRect.width * 0.08, dy: stampRect.height * 0.08)

        return Analysis(
            image: source,
            imageSize: sourceSize,
            stampBounds: stampRect,
            designBounds: designRect,
            detectedFormat: .perforated,
            usedLightBackground: isLightBackground,
            lightBackgroundNeedsVerification: true,
            wasPerspectiveCorrected: false,
            wasExtractedFromScene: false,
            issue: nil,
            geometry: nil,
            sourceScale: sourceScale
        )
    }

    private static func perimeterLooksLikeInk(in image: Pixels, geometry: Geometry, background: RGB,
                                              requirePaperContrast: Bool = false) -> Bool {
        let bounds = geometry.bounds
        let profiles = geometry.profiles
        let minDim = min(geometry.frame.width, geometry.frame.height)
        let sampleInset = max(2, Int((minDim * 0.012).rounded()))
        var rimSamples: [RGB] = []
        for side in Side.allCases {
            let profile = profiles[side.rawValue]
            let length = CGFloat(profile.count)
            for position in stride(from: Int(length * 0.15), to: Int((length * 0.85).rounded(.up)), by: 4) {
                let point = side.point(on: bounds, position: CGFloat(position) + 0.5,
                                       depth: CGFloat(profile[position] + sampleInset) + 0.5)
                if point.x >= 0, point.y >= 0, Int(point.x) < image.width, Int(point.y) < image.height {
                    rimSamples.append(image.color(at: point))
                }
            }
        }
        guard !rimSamples.isEmpty else { return requirePaperContrast }
        let sortedByBrightness = rimSamples.sorted { $0.brightness < $1.brightness }
        let brightBand = Array(sortedByBrightness.suffix(max(4, sortedByBrightness.count * 35 / 100)))
        let rimPaper = RGB.median(of: brightBand)
        // A thin printed rectangle on a white page can enclose the same white
        // as the background. Don't use that line as an automatic paper cut.
        if requirePaperContrast, rimPaper.distance(to: background) <= 8,
           inferStampFormat(from: geometry) == .imperforate { return true }
        // Real unprinted stamp paper is light/neutral; if even the brightest 35% of the detected rim
        // is dark or strongly colored relative to the light background, flood-fill locked onto ink.
        return rimPaper.brightness < 165 || rimPaper.distance(to: background) > 72
    }

    private static func detectDesign(in image: Pixels, geometry: Geometry) throws -> CGRect? {
        let bounds = geometry.bounds
        let profiles = geometry.profiles
        let minDim = min(geometry.frame.width, geometry.frame.height)
        // Guard against the dark anti-aliased edge transition right next to the background.
        let edgeGuard = max(2, Int((minDim * 0.010).rounded()))
        let sampleInset = max(edgeGuard, Int((minDim * 0.012).rounded()))

        var perSideSamples: [[RGB]] = []
        for side in Side.allCases {
            let profile = profiles[side.rawValue]
            let length = CGFloat(profile.count)
            var sideColors: [RGB] = []
            for position in stride(from: Int(length * 0.15), to: Int((length * 0.85).rounded(.up)), by: 3) {
                let point = side.point(on: bounds, position: CGFloat(position) + 0.5,
                                       depth: CGFloat(profile[position] + sampleInset) + 0.5)
                if point.x >= 0, point.y >= 0, Int(point.x) < image.width, Int(point.y) < image.height {
                    sideColors.append(image.color(at: point))
                }
            }
            if !sideColors.isEmpty {
                perSideSamples.append(sideColors)
            }
        }
        guard !perSideSamples.isEmpty else { return nil }

        let allSamples = perSideSamples.flatMap { $0 }
        let allMedian = RGB.median(of: allSamples)
        let allVariation = percentile(allSamples.map { $0.distance(to: allMedian) }, at: 0.65)

        let paper: RGB
        let variation: Int
        if allVariation <= 28 {
            // All four margins show clean, uniform unprinted paper.
            paper = allMedian
            variation = allVariation
        } else {
            // One or more margins are tight and touch printed ink; isolate the bright paper band
            // (60th–95th percentile of brightness) from the cleanest margin samples.
            let sortedByBrightness = allSamples.sorted { $0.brightness < $1.brightness }
            let lo = Int(Double(sortedByBrightness.count) * 0.60)
            let hi = max(lo + 1, Int(Double(sortedByBrightness.count) * 0.96))
            let paperBand = Array(sortedByBrightness[lo..<min(hi, sortedByBrightness.count)])
            let candidatePaper = RGB.median(of: paperBand)
            let candidateVar = percentile(paperBand.map { $0.distance(to: candidatePaper) }, at: 0.70)
            guard candidateVar <= 88 else { return nil }
            paper = candidatePaper
            variation = candidateVar
        }

        // Compute a per-side paper color from each side's bright paper band (65th–96th percentile)
        // so uneven handheld lighting gradients (e.g. lamp/glare on one side, shadow on the other)
        // don't cause shadowed white margins to be misclassified as printed ink.
        var sidePapers: [RGB] = Array(repeating: paper, count: 4)
        for side in Side.allCases {
            let profile = profiles[side.rawValue]
            let length = CGFloat(profile.count)
            var sColors: [RGB] = []
            for position in stride(from: Int(length * 0.15), to: Int((length * 0.85).rounded(.up)), by: 3) {
                let point = side.point(on: bounds, position: CGFloat(position) + 0.5,
                                       depth: CGFloat(profile[position] + sampleInset) + 0.5)
                if point.x >= 0, point.y >= 0, Int(point.x) < image.width, Int(point.y) < image.height {
                    sColors.append(image.color(at: point))
                }
            }
            guard !sColors.isEmpty else { continue }
            let sSorted = sColors.sorted { $0.brightness < $1.brightness }
            let slo = Int(Double(sSorted.count) * 0.65)
            let shi = max(slo + 1, Int(Double(sSorted.count) * 0.96))
            let sPaper = RGB.median(of: Array(sSorted[slo..<min(shi, sSorted.count)]))
            // Accept per-side paper only if it has the same hue as unprinted paper (a lighting gradient,
            // NOT colored stamp ink touching a tight margin!) and reasonable brightness.
            let paperRG = paper.red - paper.green
            let paperBG = paper.blue - paper.green
            let sideRG = sPaper.red - sPaper.green
            let sideBG = sPaper.blue - sPaper.green
            if sPaper.brightness >= paper.brightness * 0.72,
               abs(sideRG - paperRG) <= 18,
               abs(sideBG - paperBG) <= 18 {
                sidePapers[side.rawValue] = sPaper
            }
        }

        let topPaper = sidePapers[Side.top.rawValue]
        let botPaper = sidePapers[Side.bottom.rawValue]
        let leftPaper = sidePapers[Side.left.rawValue]
        let rightPaper = sidePapers[Side.right.rawValue]
        let hasLightingGradient = leftPaper.distance(to: rightPaper) > 22 || topPaper.distance(to: botPaper) > 22

        let threshold = min(56, max(26, Int((Double(variation) * 2.5 + 12).rounded(.up))))
        let (width, height) = (Int(bounds.width), Int(bounds.height))
        var columns = [Int](repeating: 0, count: width)
        var rows = [Int](repeating: 0, count: height)
        for y in 0..<height {
            try Task.checkCancellation()
            let rowStart = (Int(bounds.minY) + y) * image.width + Int(bounds.minX)
            let ty = height > 1 ? Double(y) / Double(height - 1) : 0.5
            for x in 0..<width {
                guard y >= profiles[Side.top.rawValue][x] + edgeGuard,
                      y < height - profiles[Side.bottom.rawValue][x] - edgeGuard,
                      x >= profiles[Side.left.rawValue][y] + edgeGuard,
                      x < width - profiles[Side.right.rawValue][y] - edgeGuard else { continue }
                let pxColor = image.color(at: rowStart + x)
                let refPaper: RGB
                if hasLightingGradient {
                    let tx = width > 1 ? Double(x) / Double(width - 1) : 0.5
                    let hR = Double(leftPaper.red) * (1 - tx) + Double(rightPaper.red) * tx
                    let hG = Double(leftPaper.green) * (1 - tx) + Double(rightPaper.green) * tx
                    let hB = Double(leftPaper.blue) * (1 - tx) + Double(rightPaper.blue) * tx
                    let vR = Double(topPaper.red) * (1 - ty) + Double(botPaper.red) * ty
                    let vG = Double(topPaper.green) * (1 - ty) + Double(botPaper.green) * ty
                    let vB = Double(topPaper.blue) * (1 - ty) + Double(botPaper.blue) * ty
                    refPaper = RGB(
                        red: Int(((hR + vR) * 0.5).rounded()),
                        green: Int(((hG + vG) * 0.5).rounded()),
                        blue: Int(((hB + vB) * 0.5).rounded())
                    )
                } else {
                    refPaper = paper
                }
                guard pxColor.distance(to: refPaper) >= threshold else { continue }
                columns[x] += 1
                rows[y] += 1
            }
        }

        let horizontal = inkExtent(in: columns, crossLength: height)
        let vertical = inkExtent(in: rows, crossLength: width)
        let design = CGRect(x: Int(bounds.minX) + horizontal.lowerBound, y: Int(bounds.minY) + vertical.lowerBound,
                            width: horizontal.count, height: vertical.count)
        guard design.width >= geometry.frame.width * 0.35, design.height >= geometry.frame.height * 0.35,
              Margins(stamp: geometry.frame, design: design) != nil else {
            return nil
        }
        return design
    }

    private static func inkExtent(in counts: [Int], crossLength: Int) -> Range<Int> {
        let minimum = max(3, Int((Double(crossLength) * 0.08).rounded(.up)),
                          Int((Double(percentile(counts, at: 0.78)) * 0.14).rounded(.up)))
        let window = max(3, Int((Double(counts.count) * 0.015).rounded()))

        func isSustained(at index: Int, threshold: Int) -> Bool {
            guard counts[index] >= threshold else { return false }
            let lo = max(0, index - window)
            let hi = min(counts.count - 1, index + window)
            var active = 0
            for i in lo...hi where counts[i] >= threshold {
                active += 1
            }
            return active >= 2
        }

        if let first = counts.indices.first(where: { isSustained(at: $0, threshold: minimum) }),
           let last = counts.indices.last(where: { isSustained(at: $0, threshold: minimum) }),
           last >= first {
            let outer = first..<(last + 1)
            if Double(outer.count) >= Double(counts.count) * 0.35 {
                return outer
            }
        }

        // Fallback for thin engraved outer frame lines.
        let weakMin = max(2, Int((Double(crossLength) * 0.025).rounded(.up)))
        if let first = counts.indices.first(where: { isSustained(at: $0, threshold: weakMin) }),
           let last = counts.indices.last(where: { isSustained(at: $0, threshold: weakMin) }),
           last >= first {
            return first..<(last + 1)
        }
        return 0..<0
    }

    private static func percentile<Values: Collection>(_ values: Values, at fraction: Double) -> Values.Element
    where Values.Element: Comparable {
        let sorted = values.sorted()
        return sorted[Int(Double(sorted.count - 1) * fraction)]
    }
}
