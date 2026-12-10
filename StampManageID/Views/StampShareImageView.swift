import SwiftUI
import UIKit

enum StampCatalogSystem: String, CaseIterable, Identifiable {
    case scott
    case michel
    case gibbons

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .scott: return String(localized: "Scott Number")
        case .michel: return String(localized: "Michel Number")
        case .gibbons: return String(localized: "Gibbons Number")
        }
    }

    var shortPrefix: String {
        switch self {
        case .scott: return "Scott"
        case .michel: return "Michel"
        case .gibbons: return "SG"
        }
    }

    func formattedNumber(_ rawInput: String) -> String {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("scott") || lower.hasPrefix("michel") || lower.hasPrefix("sg") || lower.hasPrefix("gibbons") {
            return trimmed
        }
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed
        guard !cleaned.isEmpty else { return "" }
        return "\(shortPrefix) #\(cleaned)"
    }
}

enum StampShareTheme: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return String(localized: "Dark Studio")
        case .light: return String(localized: "Light (HipStamp / eBay)")
        }
    }
}

enum StampShareAspectRatio: String, CaseIterable, Identifiable {
    case auto
    case square
    case portrait4x5

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return String(localized: "Auto")
        case .square: return String(localized: "1:1 Square")
        case .portrait4x5: return String(localized: "4:5 Instagram")
        }
    }

    /// Target pixel height for a 1600px-wide canvas (nil = fit content dynamically).
    var targetHeightFor1600Width: CGFloat? {
        switch self {
        case .auto: return nil
        case .square: return 1600
        case .portrait4x5: return 2000
        }
    }
}

struct StampShareImageConfiguration {
    var title: String
    var subtitle: String
    var catalogSystem: StampCatalogSystem
    var catalogNumber: String
    var catalogIsEstimated: Bool = false
    var includeReverse: Bool
    var showSpecBadges: Bool
    var specBadges: [String]
    var askingPrice: String
    var includeConditionNotes: Bool
    var conditionNotes: String
    var additionalText: String
    var includeAppAttribution: Bool
    var theme: StampShareTheme
    var aspectRatio: StampShareAspectRatio

    var formattedCatalogLabel: String {
        let base = catalogSystem.formattedNumber(catalogNumber)
        guard !base.isEmpty else { return "" }
        if catalogIsEstimated && !base.hasSuffix("?") && !base.lowercased().contains("est") {
            return "Est. \(base) ?"
        }
        return base
    }
}

enum StampShareImageRenderer {
    /// Renders a crisp 1600px-wide social/marketplace stamp card meeting eBay & HipStamp zoom minimums,
    /// supporting Auto, 1:1 Square (HipStamp/eBay/IG grid), and 4:5 Portrait (Instagram Feed).
    static func render(
        obverse: UIImage,
        reverse: UIImage?,
        configuration: StampShareImageConfiguration
    ) -> UIImage {
        let canvasWidth: CGFloat = 1600
        let outerPad: CGFloat = 72
        let contentWidth = canvasWidth - outerPad * 2
        let isDark = configuration.theme == .dark

        // Seamless deep dark tones prevent harsh box-inside-a-box edges on dark-mounted stamp photos
        let canvasBg = isDark
            ? UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
            : UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        let frameBg = isDark
            ? UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)
            : UIColor(red: 0.95, green: 0.96, blue: 0.97, alpha: 1)
        let frameStroke = isDark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.08)
        let primaryText = isDark ? UIColor.white : UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        let secondaryText = isDark
            ? UIColor(white: 0.80, alpha: 1)
            : UIColor(red: 0.24, green: 0.28, blue: 0.34, alpha: 1)
        let mutedText = isDark
            ? UIColor(white: 0.58, alpha: 1)
            : UIColor(red: 0.44, green: 0.48, blue: 0.54, alpha: 1)
        let dividerColor = isDark
            ? UIColor.white.withAlphaComponent(0.13)
            : UIColor.black.withAlphaComponent(0.10)

        let catalogBadgeBg = isDark
            ? UIColor(red: 0.14, green: 0.56, blue: 0.56, alpha: 0.28)
            : UIColor(red: 0.06, green: 0.43, blue: 0.58, alpha: 0.12)
        let catalogBadgeBorder = isDark
            ? UIColor(red: 0.32, green: 0.86, blue: 0.78, alpha: 0.55)
            : UIColor(red: 0.06, green: 0.43, blue: 0.58, alpha: 0.34)
        let catalogBadgeText = isDark
            ? UIColor(red: 0.50, green: 0.95, blue: 0.88, alpha: 1)
            : UIColor(red: 0.05, green: 0.35, blue: 0.48, alpha: 1)

        let specPillBg = isDark
            ? UIColor.white.withAlphaComponent(0.09)
            : UIColor.black.withAlphaComponent(0.05)
        let specPillBorder = isDark
            ? UIColor.white.withAlphaComponent(0.14)
            : UIColor.black.withAlphaComponent(0.09)
        let specPillText = isDark ? UIColor(white: 0.88, alpha: 1) : UIColor(red: 0.18, green: 0.22, blue: 0.28, alpha: 1)

        let pricePillBg = isDark
            ? UIColor(red: 0.14, green: 0.62, blue: 0.36, alpha: 0.28)
            : UIColor(red: 0.10, green: 0.54, blue: 0.28, alpha: 0.12)
        let pricePillBorder = isDark
            ? UIColor(red: 0.30, green: 0.84, blue: 0.52, alpha: 0.60)
            : UIColor(red: 0.10, green: 0.54, blue: 0.28, alpha: 0.38)
        let pricePillText = isDark
            ? UIColor(red: 0.50, green: 0.96, blue: 0.66, alpha: 1)
            : UIColor(red: 0.08, green: 0.44, blue: 0.22, alpha: 1)

        let titleText = configuration.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitleText = configuration.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let catalogText = configuration.formattedCatalogLabel
        let priceText = configuration.askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeBadges = configuration.showSpecBadges
            ? configuration.specBadges.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            : []
        let conditionText = configuration.includeConditionNotes
            ? configuration.conditionNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let extraText = configuration.additionalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeReverse = configuration.includeReverse ? reverse : nil

        // Typography matching StampDetailView (.title2.bold() scaled for 1600px high-res export)
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.lineBreakMode = .byWordWrapping
        titleStyle.lineSpacing = 6
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 52, weight: .bold),
            .foregroundColor: primaryText,
            .paragraphStyle: titleStyle
        ]

        let subtitleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 28, weight: .medium),
            .foregroundColor: mutedText
        ]

        let catalogFont = UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .bold)
        let catalogAttrs: [NSAttributedString.Key: Any] = [
            .font: catalogFont,
            .foregroundColor: catalogBadgeText
        ]

        let specFont = UIFont.systemFont(ofSize: 25, weight: .semibold)
        let specAttrs: [NSAttributedString.Key: Any] = [
            .font: specFont,
            .foregroundColor: specPillText
        ]
        let priceAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 26, weight: .bold),
            .foregroundColor: pricePillText
        ]

        let conditionHeaderAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .bold),
            .foregroundColor: mutedText,
            .kern: 1.3
        ]
        let conditionStyle = NSMutableParagraphStyle()
        conditionStyle.lineBreakMode = .byWordWrapping
        conditionStyle.lineSpacing = 6
        let conditionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 31, weight: .medium),
            .foregroundColor: secondaryText,
            .paragraphStyle: conditionStyle
        ]

        let extraStyle = NSMutableParagraphStyle()
        extraStyle.lineBreakMode = .byWordWrapping
        extraStyle.lineSpacing = 5
        let extraAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 25, weight: .regular),
            .foregroundColor: mutedText,
            .paragraphStyle: extraStyle
        ]

        let sideCaptionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: mutedText,
            .kern: 1.1
        ]

        let attributionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 21, weight: .medium),
            .foregroundColor: mutedText.withAlphaComponent(0.78)
        ]

        func measureHeight(_ text: String, attrs: [NSAttributedString.Key: Any], width: CGFloat) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            let rect = (text as NSString).boundingRect(
                with: CGSize(width: width, height: 1200),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            return ceil(rect.height)
        }

        // Build top pills (Catalog # + Asking Price + Spec Badges)
        struct PillItem {
            let text: String
            let attrs: [NSAttributedString.Key: Any]
            let bg: UIColor
            let border: UIColor
            let width: CGFloat
        }

        let pillHeight: CGFloat = 48
        let pillGapX: CGFloat = 14
        let pillGapY: CGFloat = 12
        let pillPadX: CGFloat = 22

        var topHeaderPills: [PillItem] = []
        if !catalogText.isEmpty {
            let w = min(contentWidth, ceil((catalogText as NSString).size(withAttributes: catalogAttrs).width) + pillPadX * 2)
            topHeaderPills.append(PillItem(text: catalogText, attrs: catalogAttrs, bg: catalogBadgeBg, border: catalogBadgeBorder, width: w))
        }
        if !priceText.isEmpty {
            let w = min(contentWidth, ceil((priceText as NSString).size(withAttributes: priceAttrs).width) + pillPadX * 2)
            topHeaderPills.append(PillItem(text: priceText, attrs: priceAttrs, bg: pricePillBg, border: pricePillBorder, width: w))
        }

        let specPillItems: [PillItem] = activeBadges.map { badge in
            let w = min(contentWidth, ceil((badge as NSString).size(withAttributes: specAttrs).width) + pillPadX * 2)
            return PillItem(text: badge, attrs: specAttrs, bg: specPillBg, border: specPillBorder, width: w)
        }

        func layoutPillRows(_ pills: [PillItem]) -> [[PillItem]] {
            var rows: [[PillItem]] = []
            var currentRow: [PillItem] = []
            var currentX: CGFloat = 0
            for pill in pills {
                if !currentRow.isEmpty && currentX + pillGapX + pill.width > contentWidth {
                    rows.append(currentRow)
                    currentRow = [pill]
                    currentX = pill.width
                } else {
                    currentX += (currentRow.isEmpty ? 0 : pillGapX) + pill.width
                    currentRow.append(pill)
                }
            }
            if !currentRow.isEmpty { rows.append(currentRow) }
            return rows
        }

        let topPillRows = layoutPillRows(topHeaderPills)
        let specPillRows = layoutPillRows(specPillItems)

        func pillBlockHeight(_ rows: [[PillItem]]) -> CGFloat {
            guard !rows.isEmpty else { return 0 }
            return CGFloat(rows.count) * pillHeight + CGFloat(rows.count - 1) * pillGapY
        }

        // Measure header & footer heights first so fixed-aspect modes (1:1 / 4:5) allocate exact space to the stamp showcase!
        let topPillsHeight = pillBlockHeight(topPillRows)
        let titleHeight = measureHeight(titleText, attrs: titleAttrs, width: contentWidth)
        let subtitleHeight = measureHeight(subtitleText, attrs: subtitleAttrs, width: contentWidth)
        let specPillsHeight = pillBlockHeight(specPillRows)

        var headerHeight: CGFloat = 0
        if topPillsHeight > 0 { headerHeight += topPillsHeight + 18 }
        if titleHeight > 0 { headerHeight += titleHeight + (subtitleHeight > 0 ? 10 : 22) }
        if subtitleHeight > 0 { headerHeight += subtitleHeight + 22 }
        if specPillsHeight > 0 { headerHeight += specPillsHeight + 24 }

        let hasFooterText = !conditionText.isEmpty || !extraText.isEmpty
        let conditionHeight = measureHeight(conditionText, attrs: conditionAttrs, width: contentWidth)
        let extraHeight = measureHeight(extraText, attrs: extraAttrs, width: contentWidth)

        var footerHeight: CGFloat = 0
        if hasFooterText {
            footerHeight += 36 // top spacing + divider
            if !conditionText.isEmpty {
                footerHeight += 30 + 8 + conditionHeight
                if !extraText.isEmpty {
                    footerHeight += 22
                }
            }
            if !extraText.isEmpty {
                footerHeight += extraHeight
            }
        }
        if configuration.includeAppAttribution {
            footerHeight += (hasFooterText ? 26 : 22) + 28
        }

        // Natural showcase frame height
        let naturalImageHeight: CGFloat
        if let activeReverse {
            let slotWidth = (contentWidth - 30) / 2 - 48
            let frontRatio = obverse.size.height / max(1, obverse.size.width)
            let backRatio = activeReverse.size.height / max(1, activeReverse.size.width)
            naturalImageHeight = min(880, max(500, ceil(slotWidth * max(frontRatio, backRatio)) + 84))
        } else {
            let slotWidth = contentWidth - 96
            let frontRatio = obverse.size.height / max(1, obverse.size.width)
            naturalImageHeight = min(980, max(560, ceil(slotWidth * frontRatio) + 80))
        }

        let totalHeight: CGFloat
        let imageFrameHeight: CGFloat
        if let fixedHeight = configuration.aspectRatio.targetHeightFor1600Width {
            let availableForImage = fixedHeight - outerPad * 2 - headerHeight - footerHeight
            if availableForImage >= 420 {
                totalHeight = fixedHeight
                imageFrameHeight = availableForImage
            } else {
                // Content is unusually long; expand cleanly so text and stamp never clip
                imageFrameHeight = max(460, naturalImageHeight * 0.85)
                totalHeight = outerPad * 2 + headerHeight + imageFrameHeight + footerHeight
            }
        } else {
            imageFrameHeight = naturalImageHeight
            totalHeight = outerPad * 2 + headerHeight + imageFrameHeight + footerHeight
        }

        let outputSize = CGSize(width: canvasWidth, height: ceil(totalHeight))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        func drawPills(_ rows: [[PillItem]], startY: CGFloat) -> CGFloat {
            var yCursor = startY
            for (rowIndex, row) in rows.enumerated() {
                var xCursor = outerPad
                for pill in row {
                    let pillRect = CGRect(x: xCursor, y: yCursor, width: pill.width, height: pillHeight)
                    let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillHeight / 2)
                    pill.bg.setFill()
                    pillPath.fill()
                    pill.border.setStroke()
                    pillPath.lineWidth = 2
                    pillPath.stroke()

                    let textSize = (pill.text as NSString).size(withAttributes: pill.attrs)
                    (pill.text as NSString).draw(
                        in: CGRect(
                            x: pillRect.minX + pillPadX,
                            y: pillRect.minY + (pillHeight - textSize.height) / 2,
                            width: pillRect.width - pillPadX * 2,
                            height: textSize.height + 2
                        ),
                        withAttributes: pill.attrs
                    )
                    xCursor += pill.width + pillGapX
                }
                yCursor += pillHeight
                if rowIndex < rows.count - 1 {
                    yCursor += pillGapY
                }
            }
            return yCursor
        }

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { renderer in
            let ctx = renderer.cgContext
            canvasBg.setFill()
            ctx.fill(CGRect(origin: .zero, size: outputSize))

            var y = outerPad

            // 1. Top Catalog # + Asking Price Pills
            if !topPillRows.isEmpty {
                y = drawPills(topPillRows, startY: y) + 18
            }

            // 2. Bold Short Description Title
            if titleHeight > 0 {
                (titleText as NSString).draw(
                    with: CGRect(x: outerPad, y: y, width: contentWidth, height: titleHeight + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: titleAttrs,
                    context: nil
                )
                y += titleHeight + (subtitleHeight > 0 ? 10 : 22)
            }

            // 3. Concise Metadata Subtitle (Country • Year • Category • Denomination)
            if subtitleHeight > 0 {
                (subtitleText as NSString).draw(
                    with: CGRect(x: outerPad, y: y, width: contentWidth, height: subtitleHeight + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: subtitleAttrs,
                    context: nil
                )
                y += subtitleHeight + 22
            }

            // 4. Quick-Glance Collector Spec Pills (Condition / Gum / Centering / Perforation)
            if !specPillRows.isEmpty {
                y = drawPills(specPillRows, startY: y) + 24
            }

            // 5. Stamp Showcase (Obverse alone or Obverse + Reverse side by side)
            if let activeReverse {
                let gap: CGFloat = 30
                let cardWidth = (contentWidth - gap) / 2
                let leftCard = CGRect(x: outerPad, y: y, width: cardWidth, height: imageFrameHeight)
                let rightCard = CGRect(x: outerPad + cardWidth + gap, y: y, width: cardWidth, height: imageFrameHeight)

                drawStampCard(
                    image: obverse,
                    in: leftCard,
                    caption: String(localized: "FRONT").uppercased(),
                    frameBg: frameBg,
                    frameStroke: frameStroke,
                    captionAttrs: sideCaptionAttrs
                )
                drawStampCard(
                    image: activeReverse,
                    in: rightCard,
                    caption: String(localized: "BACK").uppercased(),
                    frameBg: frameBg,
                    frameStroke: frameStroke,
                    captionAttrs: sideCaptionAttrs
                )
            } else {
                let singleCard = CGRect(x: outerPad, y: y, width: contentWidth, height: imageFrameHeight)
                drawStampCard(
                    image: obverse,
                    in: singleCard,
                    caption: nil,
                    frameBg: frameBg,
                    frameStroke: frameStroke,
                    captionAttrs: sideCaptionAttrs
                )
            }
            y += imageFrameHeight

            // 6. Footer: Condition Notes & Additional Text
            if hasFooterText {
                y += 20
                dividerColor.setFill()
                ctx.fill(CGRect(x: outerPad, y: y, width: contentWidth, height: 2))
                y += 16

                if !conditionText.isEmpty {
                    let header = String(localized: "CONDITION NOTES").uppercased()
                    (header as NSString).draw(
                        in: CGRect(x: outerPad, y: y, width: contentWidth, height: 30),
                        withAttributes: conditionHeaderAttrs
                    )
                    y += 38
                    (conditionText as NSString).draw(
                        with: CGRect(x: outerPad, y: y, width: contentWidth, height: conditionHeight + 4),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: conditionAttrs,
                        context: nil
                    )
                    y += conditionHeight
                    if !extraText.isEmpty {
                        y += 22
                    }
                }

                if !extraText.isEmpty {
                    (extraText as NSString).draw(
                        with: CGRect(x: outerPad, y: y, width: contentWidth, height: extraHeight + 4),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: extraAttrs,
                        context: nil
                    )
                    y += extraHeight
                }
            }

            // 7. Optional Subtle Attribution Footer
            if configuration.includeAppAttribution {
                let brandText = String(localized: "Cataloged with StampManage ID")
                let brandY = max(y + 20, outputSize.height - outerPad - 26)
                (brandText as NSString).draw(
                    in: CGRect(x: outerPad, y: brandY, width: contentWidth, height: 28),
                    withAttributes: attributionAttrs
                )
            }
        }
    }

    private static func drawStampCard(
        image: UIImage,
        in rect: CGRect,
        caption: String?,
        frameBg: UIColor,
        frameStroke: UIColor,
        captionAttrs: [NSAttributedString.Key: Any]
    ) {
        let cardPath = UIBezierPath(roundedRect: rect, cornerRadius: 30)
        frameBg.setFill()
        cardPath.fill()
        frameStroke.setStroke()
        cardPath.lineWidth = 2
        cardPath.stroke()

        let captionSpace: CGFloat = caption != nil ? 42 : 0
        let imageArea = CGRect(
            x: rect.minX + 30,
            y: rect.minY + 30,
            width: rect.width - 60,
            height: rect.height - 60 - captionSpace
        )

        let drawRect = aspectFitRect(for: image.size, inside: imageArea)
        if let ctx = UIGraphicsGetCurrentContext() {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: 8),
                blur: 22,
                color: UIColor.black.withAlphaComponent(0.32).cgColor
            )
            // Soft rounded-corner clip avoids harsh dark-rectangle box-inside-a-box edges
            let photoClip = UIBezierPath(roundedRect: drawRect, cornerRadius: 16)
            photoClip.addClip()
            image.draw(in: drawRect)
            ctx.restoreGState()
        }

        if let caption {
            let capSize = (caption as NSString).size(withAttributes: captionAttrs)
            (caption as NSString).draw(
                at: CGPoint(
                    x: rect.midX - capSize.width / 2,
                    y: rect.maxY - captionSpace - 4
                ),
                withAttributes: captionAttrs
            )
        }
    }

    private static func aspectFitRect(for size: CGSize, inside container: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, container.width > 0, container.height > 0 else {
            return container
        }
        let scale = min(container.width / size.width, container.height / size.height)
        let w = size.width * scale
        let h = size.height * scale
        return CGRect(
            x: container.midX - w / 2,
            y: container.midY - h / 2,
            width: w,
            height: h
        )
    }
}

struct StampShareImageSheet: View {
    @Environment(\.dismiss) private var dismiss

    let identification: StampIdentification
    let obverseImage: UIImage
    let reverseImage: UIImage?

    @State private var title: String
    @State private var catalogSystem: StampCatalogSystem
    @State private var catalogNumber: String
    @State private var catalogIsEstimated: Bool
    @State private var askingPrice: String
    @State private var includeReverse: Bool
    @State private var showSpecBadges: Bool = true
    @State private var includeConditionNotes: Bool
    @State private var conditionNotes: String
    @State private var additionalText: String = ""
    @State private var includeAppAttribution: Bool = false
    @State private var theme: StampShareTheme = .dark
    @State private var aspectRatio: StampShareAspectRatio = .square

    @State private var previewImage: UIImage?
    @State private var shareActivityImage: ShareableStampImage?
    @State private var copiedImageFeedback = false
    @State private var copiedTextFeedback = false
    @State private var savedFeedback = false
    @State private var photoSaveError: String?

    init(
        identification: StampIdentification,
        obverseImage: UIImage,
        reverseImage: UIImage?
    ) {
        self.identification = identification
        self.obverseImage = obverseImage
        self.reverseImage = reverseImage
        _title = State(initialValue: identification.displayTitle)

        let scott = identification.scottNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let michel = identification.michelNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let gibbons = identification.gibbonsNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !scott.isEmpty {
            _catalogSystem = State(initialValue: .scott)
            _catalogNumber = State(initialValue: scott)
            _catalogIsEstimated = State(initialValue: true)
        } else if !michel.isEmpty {
            _catalogSystem = State(initialValue: .michel)
            _catalogNumber = State(initialValue: michel)
            _catalogIsEstimated = State(initialValue: false)
        } else if !gibbons.isEmpty {
            _catalogSystem = State(initialValue: .gibbons)
            _catalogNumber = State(initialValue: gibbons)
            _catalogIsEstimated = State(initialValue: false)
        } else {
            _catalogSystem = State(initialValue: .scott)
            _catalogNumber = State(initialValue: "")
            _catalogIsEstimated = State(initialValue: false)
        }

        _askingPrice = State(initialValue: identification.askingPrice.trimmingCharacters(in: .whitespacesAndNewlines))
        _includeReverse = State(initialValue: reverseImage != nil)
        let notes = identification.conditionComments.trimmingCharacters(in: .whitespacesAndNewlines)
        _conditionNotes = State(initialValue: notes)
        _includeConditionNotes = State(initialValue: !notes.isEmpty)
    }

    private var metadataSubtitle: String {
        let parts = [
            identification.displayCountry,
            identification.year.trimmingCharacters(in: .whitespacesAndNewlines),
            identification.displayCategory,
            identification.localizedValue(for: "denomination", fallback: identification.denomination)
        ].filter { !$0.isEmpty }
        return parts.joined(separator: " • ")
    }

    private var computedSpecBadges: [String] {
        var badges: [String] = []
        let cond = identification.localizedValue(for: "condition", fallback: identification.condition)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cond.isEmpty {
            badges.append(cond)
        } else if identification.isUsed {
            let cancel = identification.cancelType.trimmingCharacters(in: .whitespacesAndNewlines)
            badges.append(cancel.lowercased().contains("cto") ? "Used (CTO)" : String(localized: "Used"))
        }

        let centering = identification.localizedValue(for: "centering", fallback: identification.centering)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !centering.isEmpty {
            // Keep centering pill crisp if a long ratio string was saved
            let shortCentering = centering.components(separatedBy: " (").first ?? centering
            badges.append(shortCentering)
        }

        let perf = identification.perforation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !perf.isEmpty {
            let perfText = perf.lowercased().contains("perf") || perf.lowercased().contains("imperf") ? perf : "Perf \(perf)"
            badges.append(perfText)
        }

        let gum = identification.localizedValue(for: "gum_type", fallback: identification.gumType)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !gum.isEmpty && badges.count < 4 && !identification.isUsed {
            badges.append(gum)
        }
        return Array(badges.prefix(4))
    }

    private var currentConfig: StampShareImageConfiguration {
        StampShareImageConfiguration(
            title: title,
            subtitle: metadataSubtitle,
            catalogSystem: catalogSystem,
            catalogNumber: catalogNumber,
            catalogIsEstimated: catalogIsEstimated,
            includeReverse: includeReverse,
            showSpecBadges: showSpecBadges,
            specBadges: computedSpecBadges,
            askingPrice: askingPrice,
            includeConditionNotes: includeConditionNotes,
            conditionNotes: conditionNotes,
            additionalText: additionalText,
            includeAppAttribution: includeAppAttribution,
            theme: theme,
            aspectRatio: aspectRatio
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Live Rendered Preview & Primary Export Controls
                    VStack(spacing: 10) {
                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 380)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                }
                                .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                        }

                        // Primary Export Actions (Copy Image for HipStamp/eBay/IG/FB, Share)
                        HStack(spacing: 10) {
                            Button {
                                copyImageToClipboard()
                            } label: {
                                Label(
                                    copiedImageFeedback ? "Image Copied!" : "Copy Image",
                                    systemImage: copiedImageFeedback ? "checkmark.circle.fill" : "doc.on.doc"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(copiedImageFeedback ? .green : .stampBlue)

                            Button {
                                let img = renderCurrentImage()
                                shareActivityImage = ShareableStampImage(image: img)
                            } label: {
                                Label("Share", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.stampTeal)
                        }

                        HStack(spacing: 10) {
                            Button {
                                copyListingTextToClipboard()
                            } label: {
                                Label(
                                    copiedTextFeedback ? "Text Copied!" : "Copy Listing Text",
                                    systemImage: copiedTextFeedback ? "checkmark.circle.fill" : "text.badge.plus"
                                )
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .tint(copiedTextFeedback ? .green : .primary)

                            Button {
                                saveImageToPhotos()
                            } label: {
                                Label(
                                    savedFeedback ? "Saved!" : "Save to Photos",
                                    systemImage: savedFeedback ? "checkmark.circle.fill" : "square.and.arrow.down"
                                )
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                        }

                        Text("1600px HD export — use 1:1 Light for HipStamp & eBay zoom, or 4:5 Dark for Instagram.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    // Format & Background Presets
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Format & Style")
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Aspect Ratio")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker("Aspect Ratio", selection: $aspectRatio) {
                                ForEach(StampShareAspectRatio.allCases) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Background Style")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker("Background Style", selection: $theme) {
                                ForEach(StampShareTheme.allCases) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        if reverseImage != nil {
                            Toggle("Include Back Photo", isOn: $includeReverse)
                                .font(.subheadline)
                        }

                        if !computedSpecBadges.isEmpty {
                            Toggle("Show Quick-Spec Badges", isOn: $showSpecBadges)
                                .font(.subheadline)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Catalog Number & Optional Price Tag
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Catalog Number & Price")
                            .font(.headline)

                        HStack(spacing: 10) {
                            Menu {
                                ForEach(StampCatalogSystem.allCases) { system in
                                    Button {
                                        catalogSystem = system
                                    } label: {
                                        if catalogSystem == system {
                                            Label(system.menuTitle, systemImage: "checkmark")
                                        } else {
                                            Text(system.menuTitle)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(catalogSystem.menuTitle)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            TextField("e.g. C12", text: $catalogNumber)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                        }

                        if !catalogNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Toggle("Mark as Estimated (?)", isOn: $catalogIsEstimated)
                                .font(.subheadline)
                        }

                        HStack(spacing: 10) {
                            Text("Price Tag (optional)")
                                .font(.subheadline)
                            Spacer()
                            TextField("e.g. $15.00", text: $askingPrice)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 130)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Condition Notes (Checkbox + Editable Text) & Additional Text
                    VStack(alignment: .leading, spacing: 14) {
                        Button {
                            includeConditionNotes.toggle()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: includeConditionNotes ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(includeConditionNotes ? Color.stampBlue : .secondary)
                                Text("Include Condition Notes")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        TextField("Condition notes (e.g. MNH, VF centering, sound)", text: $conditionNotes, axis: .vertical)
                            .lineLimit(2...5)
                            .textFieldStyle(.roundedBorder)
                            .opacity(includeConditionNotes ? 1 : 0.55)

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Additional Text")
                                .font(.headline)
                            Text("Shown below condition notes in smaller text (great for HipStamp, eBay, Instagram, or Facebook).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("e.g. Free shipping · 30-day returns · From my collection", text: $additionalText, axis: .vertical)
                                .lineLimit(2...5)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Title & Attribution
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Title & Attribution")
                            .font(.headline)

                        TextField("Short description", text: $title, axis: .vertical)
                            .lineLimit(1...3)
                            .textFieldStyle(.roundedBorder)

                        Toggle("Include StampManage ID Credit", isOn: $includeAppAttribution)
                            .font(.subheadline)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Share Stamp Image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $shareActivityImage) { item in
                StampShareActivitySheet(image: item.image)
            }
            .alert("Could Not Save Photo", isPresented: Binding(
                get: { photoSaveError != nil },
                set: { if !$0 { photoSaveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(photoSaveError ?? "")
            }
            .onAppear {
                refreshPreview()
            }
            .onChange(of: title) { _, _ in refreshPreview() }
            .onChange(of: catalogSystem) { _, _ in refreshPreview() }
            .onChange(of: catalogNumber) { _, _ in refreshPreview() }
            .onChange(of: catalogIsEstimated) { _, _ in refreshPreview() }
            .onChange(of: askingPrice) { _, _ in refreshPreview() }
            .onChange(of: includeReverse) { _, _ in refreshPreview() }
            .onChange(of: showSpecBadges) { _, _ in refreshPreview() }
            .onChange(of: includeConditionNotes) { _, _ in refreshPreview() }
            .onChange(of: conditionNotes) { _, _ in refreshPreview() }
            .onChange(of: additionalText) { _, _ in refreshPreview() }
            .onChange(of: includeAppAttribution) { _, _ in refreshPreview() }
            .onChange(of: theme) { _, _ in refreshPreview() }
            .onChange(of: aspectRatio) { _, _ in refreshPreview() }
        }
    }

    private func renderCurrentImage() -> UIImage {
        StampShareImageRenderer.render(
            obverse: obverseImage,
            reverse: reverseImage,
            configuration: currentConfig
        )
    }

    private func refreshPreview() {
        previewImage = renderCurrentImage()
    }

    private func copyImageToClipboard() {
        let img = renderCurrentImage()
        UIPasteboard.general.image = img
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        copiedImageFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedImageFeedback = false
        }
    }

    private func copyListingTextToClipboard() {
        var lines: [String] = []
        let catalog = currentConfig.formattedCatalogLabel
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !catalog.isEmpty && !trimmedTitle.isEmpty {
            lines.append("\(trimmedTitle) (\(catalog))")
        } else if !trimmedTitle.isEmpty {
            lines.append(trimmedTitle)
        } else if !catalog.isEmpty {
            lines.append(catalog)
        }

        if !metadataSubtitle.isEmpty {
            lines.append(metadataSubtitle)
        }

        var specs: [String] = showSpecBadges ? computedSpecBadges : []
        let trimmedPrice = askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPrice.isEmpty {
            specs.append("\(String(localized: "Price")): \(trimmedPrice)")
        }
        if !specs.isEmpty {
            lines.append(specs.joined(separator: " | "))
        }

        let trimmedNotes = conditionNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if includeConditionNotes && !trimmedNotes.isEmpty {
            lines.append("")
            lines.append("\(String(localized: "Condition Notes")): \(trimmedNotes)")
        }

        let trimmedExtra = additionalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExtra.isEmpty {
            lines.append("")
            lines.append(trimmedExtra)
        }

        // Clean hashtags tailored to the stamp's country & category for Instagram/Facebook
        var hashtags = ["#philately", "#stamps", "#stampcollecting"]
        let countryTag = identification.country
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
            .lowercased()
        if !countryTag.isEmpty {
            hashtags.append("#\(countryTag)stamps")
        }
        lines.append("")
        lines.append(hashtags.joined(separator: " "))

        UIPasteboard.general.string = lines.joined(separator: "\n")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        copiedTextFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedTextFeedback = false
        }
    }

    private func saveImageToPhotos() {
        let img = renderCurrentImage()
        let saver = StampPhotoAlbumSaver { error in
            if let error {
                photoSaveError = error.localizedDescription
            } else {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                savedFeedback = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    savedFeedback = false
                }
            }
        }
        saver.save(img)
    }

    private struct ShareableStampImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }
}

private final class StampPhotoAlbumSaver: NSObject {
    private static var activeSavers: [StampPhotoAlbumSaver] = []
    private let completion: (Error?) -> Void

    init(completion: @escaping (Error?) -> Void) {
        self.completion = completion
    }

    func save(_ image: UIImage) {
        Self.activeSavers.append(self)
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(didFinishSaving(_:withError:contextInfo:)), nil)
    }

    @objc private func didFinishSaving(_ image: UIImage, withError error: Error?, contextInfo: UnsafeRawPointer) {
        DispatchQueue.main.async {
            self.completion(error)
            Self.activeSavers.removeAll { $0 === self }
        }
    }
}

private struct StampShareActivitySheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
