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

enum StampInfographicFormat: String, CaseIterable, Identifiable {
    case compactEBay
    case detailed
    case cleanPhoto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compactEBay: return String(localized: "Compact (eBay)")
        case .detailed: return String(localized: "Detailed")
        case .cleanPhoto: return String(localized: "Clean Photo")
        }
    }
}

struct StampShareImageConfiguration {
    var format: StampInfographicFormat = .compactEBay
    var countryName: String = ""
    var compactConditionLine: String = ""
    var compactDetailLine: String = ""
    var pitchBlackBackground: Bool = true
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

    /// Clean catalog label without "Estimated" or "?" (used for Compact eBay header and verified listings).
    var cleanCatalogLabel: String {
        catalogSystem.formattedNumber(catalogNumber)
    }

    var formattedCatalogLabel: String {
        let base = cleanCatalogLabel
        guard !base.isEmpty else { return "" }
        if catalogIsEstimated && !base.hasSuffix("?") && !base.lowercased().contains("est") {
            return catalogSystem == .scott ? "Est. \(base)" : "Est. \(base) ?"
        }
        return base
    }

    /// eBay-style top line combining country and clean catalog number (e.g. "US Scott #117", "Canada Scott #1880").
    var compactTopHeader: String {
        let trimmedCountry = Self.abbreviatedCountry(countryName)
        let cat = cleanCatalogLabel
        if !trimmedCountry.isEmpty && !cat.isEmpty {
            return "\(trimmedCountry) \(cat)"
        }
        if !cat.isEmpty { return cat }
        if !trimmedCountry.isEmpty { return trimmedCountry }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func abbreviatedCountry(_ country: String) -> String {
        let trimmed = country.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "united states", "united states of america", "usa", "u.s.a.", "u.s.":
            return "US"
        case "united kingdom", "great britain":
            return "GB"
        default:
            return trimmed
        }
    }
}

enum StampShareImageRenderer {
    /// Renders a crisp 1600px-wide infographic card in Compact (eBay), Detailed, or Clean Photo format.
    static func render(
        obverse: UIImage,
        reverse: UIImage?,
        configuration: StampShareImageConfiguration
    ) -> UIImage {
        switch configuration.format {
        case .compactEBay:
            return renderCompactEBay(obverse: obverse, reverse: reverse, configuration: configuration)
        case .cleanPhoto:
            return renderCleanPhoto(obverse: obverse, reverse: reverse, configuration: configuration)
        case .detailed:
            return renderDetailed(obverse: obverse, reverse: reverse, configuration: configuration)
        }
    }

    /// Minimal eBay-style infographic: Country + Catalog # centered at top (no "Estimated" or "?"),
    /// large stamp filling the frame on pitch-black or crisp white, and 2 brief detail lines below.
    private static func renderCompactEBay(
        obverse: UIImage,
        reverse: UIImage?,
        configuration: StampShareImageConfiguration
    ) -> UIImage {
        let canvasWidth: CGFloat = 1600
        let padX: CGFloat = 56
        let padY: CGFloat = 46
        let contentWidth = canvasWidth - padX * 2
        let isDark = configuration.theme == .dark

        let canvasBg = isDark ? UIColor.black : UIColor.white
        let primaryText = isDark ? UIColor.white : UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        let secondaryText = isDark ? UIColor(white: 0.88, alpha: 1) : UIColor(red: 0.22, green: 0.25, blue: 0.30, alpha: 1)
        let mutedText = isDark ? UIColor(white: 0.68, alpha: 1) : UIColor(red: 0.42, green: 0.46, blue: 0.52, alpha: 1)

        let centerStyle = NSMutableParagraphStyle()
        centerStyle.alignment = .center
        centerStyle.lineBreakMode = .byWordWrapping
        centerStyle.lineSpacing = 4

        let headerText = configuration.compactTopHeader
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 64, weight: .bold),
            .foregroundColor: primaryText,
            .paragraphStyle: centerStyle
        ]

        let condText = configuration.compactConditionLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let condAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 40, weight: .bold),
            .foregroundColor: primaryText,
            .kern: 1.0,
            .paragraphStyle: centerStyle
        ]

        let detailText = configuration.compactDetailLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let detailAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 34, weight: .medium),
            .foregroundColor: secondaryText,
            .paragraphStyle: centerStyle
        ]

        let extraText = configuration.additionalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let extraAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 26, weight: .regular),
            .foregroundColor: mutedText,
            .paragraphStyle: centerStyle
        ]

        let priceText = configuration.askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        let bottomExtra = [priceText, extraText].filter { !$0.isEmpty }.joined(separator: "  ·  ")

        func measure(_ text: String, attrs: [NSAttributedString.Key: Any]) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            return ceil((text as NSString).boundingRect(
                with: CGSize(width: contentWidth, height: 600),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            ).height)
        }

        let headerH = measure(headerText, attrs: headerAttrs)
        let condH = measure(condText, attrs: condAttrs)
        let detailH = measure(detailText, attrs: detailAttrs)
        let extraH = measure(bottomExtra, attrs: extraAttrs)

        var topSectionH: CGFloat = padY
        if headerH > 0 { topSectionH += headerH + 22 }

        var bottomSectionH: CGFloat = padY
        if condH > 0 { bottomSectionH += condH + 10 }
        if detailH > 0 { bottomSectionH += detailH + 8 }
        if extraH > 0 { bottomSectionH += extraH + 8 }
        if condH > 0 || detailH > 0 || extraH > 0 { bottomSectionH += 22 }

        let activeReverse = configuration.includeReverse ? reverse : nil
        let naturalImageH: CGFloat
        if let activeReverse {
            let slotW = (contentWidth - 28) / 2
            let ratio = max(obverse.size.height / max(1, obverse.size.width),
                            activeReverse.size.height / max(1, activeReverse.size.width))
            naturalImageH = min(980, max(540, ceil(slotW * ratio)))
        } else {
            let ratio = obverse.size.height / max(1, obverse.size.width)
            naturalImageH = min(1160, max(620, ceil((contentWidth - 40) * ratio)))
        }

        let totalHeight: CGFloat
        let imageAreaH: CGFloat
        if let fixedH = configuration.aspectRatio.targetHeightFor1600Width {
            let available = fixedH - topSectionH - bottomSectionH
            if available >= 520 {
                totalHeight = fixedH
                imageAreaH = available
            } else {
                imageAreaH = max(560, naturalImageH)
                totalHeight = topSectionH + imageAreaH + bottomSectionH
            }
        } else {
            imageAreaH = naturalImageH
            totalHeight = topSectionH + imageAreaH + bottomSectionH
        }

        let outputSize = CGSize(width: canvasWidth, height: ceil(totalHeight))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { renderer in
            let ctx = renderer.cgContext
            canvasBg.setFill()
            ctx.fill(CGRect(origin: .zero, size: outputSize))

            var y = padY
            if headerH > 0 {
                (headerText as NSString).draw(
                    with: CGRect(x: padX, y: y, width: contentWidth, height: headerH + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: headerAttrs,
                    context: nil
                )
                y += headerH + 22
            }

            // Stamp takes maximum available area cleanly with zero cluttered borders
            let imageBox = CGRect(x: padX, y: y, width: contentWidth, height: imageAreaH)
            if let activeReverse {
                let gap: CGFloat = 28
                let halfW = (contentWidth - gap) / 2
                let leftRect = aspectFitRect(for: obverse.size, inside: CGRect(x: padX, y: y, width: halfW, height: imageAreaH))
                let rightRect = aspectFitRect(for: activeReverse.size, inside: CGRect(x: padX + halfW + gap, y: y, width: halfW, height: imageAreaH))
                obverse.draw(in: leftRect)
                activeReverse.draw(in: rightRect)
            } else {
                let drawRect = aspectFitRect(for: obverse.size, inside: imageBox)
                obverse.draw(in: drawRect)
            }
            y += imageAreaH + 22

            if condH > 0 {
                (condText as NSString).draw(
                    with: CGRect(x: padX, y: y, width: contentWidth, height: condH + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: condAttrs,
                    context: nil
                )
                y += condH + 10
            }

            if detailH > 0 {
                (detailText as NSString).draw(
                    with: CGRect(x: padX, y: y, width: contentWidth, height: detailH + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: detailAttrs,
                    context: nil
                )
                y += detailH + 8
            }

            if extraH > 0 {
                (bottomExtra as NSString).draw(
                    with: CGRect(x: padX, y: y, width: contentWidth, height: extraH + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: extraAttrs,
                    context: nil
                )
            }
        }
    }

    /// Clean, full-size stamp photo (Front alone, or Front + Back side-by-side) with zero text overlays,
    /// maximizing the stamp size for eBay & HipStamp gallery zoom.
    private static func renderCleanPhoto(
        obverse: UIImage,
        reverse: UIImage?,
        configuration: StampShareImageConfiguration
    ) -> UIImage {
        let canvasWidth: CGFloat = 1600
        let pad: CGFloat = 36
        let contentWidth = canvasWidth - pad * 2
        let isDark = configuration.theme == .dark
        let canvasBg = isDark ? UIColor.black : UIColor.white
        let activeReverse = configuration.includeReverse ? reverse : nil

        let naturalH: CGFloat
        if let activeReverse {
            let halfW = (contentWidth - 28) / 2
            let ratio = max(obverse.size.height / max(1, obverse.size.width),
                            activeReverse.size.height / max(1, activeReverse.size.width))
            naturalH = max(720, ceil(halfW * ratio)) + pad * 2
        } else {
            let ratio = obverse.size.height / max(1, obverse.size.width)
            naturalH = max(800, min(2000, ceil(contentWidth * ratio))) + pad * 2
        }

        let totalHeight = configuration.aspectRatio.targetHeightFor1600Width ?? naturalH
        let outputSize = CGSize(width: canvasWidth, height: ceil(totalHeight))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { renderer in
            let ctx = renderer.cgContext
            canvasBg.setFill()
            ctx.fill(CGRect(origin: .zero, size: outputSize))

            let area = CGRect(x: pad, y: pad, width: contentWidth, height: outputSize.height - pad * 2)
            if let activeReverse {
                let gap: CGFloat = 28
                let halfW = (area.width - gap) / 2
                let leftRect = aspectFitRect(for: obverse.size, inside: CGRect(x: area.minX, y: area.minY, width: halfW, height: area.height))
                let rightRect = aspectFitRect(for: activeReverse.size, inside: CGRect(x: area.minX + halfW + gap, y: area.minY, width: halfW, height: area.height))
                obverse.draw(in: leftRect)
                activeReverse.draw(in: rightRect)
            } else {
                let drawRect = aspectFitRect(for: obverse.size, inside: area)
                obverse.draw(in: drawRect)
            }
        }
    }

    private static func renderDetailed(
        obverse: UIImage,
        reverse: UIImage?,
        configuration: StampShareImageConfiguration
    ) -> UIImage {
        let canvasWidth: CGFloat = 1600
        let outerPad: CGFloat = 72
        let contentWidth = canvasWidth - outerPad * 2
        let isDark = configuration.theme == .dark

        // Seamless pitch-black or deep studio dark tones prevent harsh box-inside-a-box edges
        let canvasBg = isDark
            ? (configuration.pitchBlackBackground ? UIColor.black : UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1))
            : UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        let frameBg = isDark
            ? (configuration.pitchBlackBackground ? UIColor.black : UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1))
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

    @State private var format: StampInfographicFormat = .compactEBay
    @State private var countryName: String
    @State private var compactConditionLine: String
    @State private var compactDetailLine: String
    @State private var pitchBlackBackground: Bool = true
    @State private var tightCrop: Bool = true

    @State private var title: String
    @State private var catalogSystem: StampCatalogSystem
    @State private var catalogNumber: String
    @State private var catalogIsEstimated: Bool = false
    @State private var askingPrice: String
    @State private var includeReverse: Bool
    @State private var showSpecBadges: Bool = true
    @State private var includeConditionNotes: Bool
    @State private var conditionNotes: String
    @State private var additionalText: String = ""
    @State private var includeAppAttribution: Bool = false
    @State private var theme: StampShareTheme = .dark
    @State private var aspectRatio: StampShareAspectRatio = .square

    @State private var processedObverse: UIImage
    @State private var processedReverse: UIImage?
    @State private var isProcessingPhotos = false
    @State private var processingGeneration = 0

    @State private var previewImage: UIImage?
    @State private var formatThumbnails: [StampInfographicFormat: UIImage] = [:]
    @State private var shareActivityPayload: ShareableStampImages?

    @State private var copiedInfographicFeedback = false
    @State private var copiedFrontFeedback = false
    @State private var copiedBackFeedback = false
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
        _processedObverse = State(initialValue: obverseImage)
        _processedReverse = State(initialValue: reverseImage)
        _title = State(initialValue: identification.displayTitle)
        _countryName = State(initialValue: identification.displayCountry)
        _compactConditionLine = State(initialValue: Self.defaultCompactConditionLine(for: identification))
        _compactDetailLine = State(initialValue: Self.defaultCompactDetailLine(for: identification))

        let scott = ScottConfidence.clean(identification.scottNumber)
        let michel = identification.michelNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let gibbons = identification.gibbonsNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !scott.isEmpty {
            _catalogSystem = State(initialValue: .scott)
            _catalogNumber = State(initialValue: scott)
        } else if !michel.isEmpty {
            _catalogSystem = State(initialValue: .michel)
            _catalogNumber = State(initialValue: michel)
        } else if !gibbons.isEmpty {
            _catalogSystem = State(initialValue: .gibbons)
            _catalogNumber = State(initialValue: gibbons)
        } else {
            _catalogSystem = State(initialValue: .scott)
            _catalogNumber = State(initialValue: "")
        }

        _askingPrice = State(initialValue: identification.askingPrice.trimmingCharacters(in: .whitespacesAndNewlines))
        _includeReverse = State(initialValue: false)
        let notes = identification.conditionComments.trimmingCharacters(in: .whitespacesAndNewlines)
        _conditionNotes = State(initialValue: notes)
        _includeConditionNotes = State(initialValue: !notes.isEmpty)
    }

    private static func defaultCompactConditionLine(for id: StampIdentification) -> String {
        let rawCentering = id.centering.trimmingCharacters(in: .whitespacesAndNewlines)
        let centeringPrefix: String = {
            let short = (rawCentering.components(separatedBy: " (").first ?? rawCentering)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let upper = short.uppercased()
            switch upper {
            case "GEM", "SUPERB", "XF", "XF-SUPERB", "VF-XF", "VF", "F-VF", "FINE", "F", "VG", "AVG":
                switch upper {
                case "VF": return "VERY FINE"
                case "F": return "FINE"
                case "XF": return "EXTREMELY FINE"
                default: return upper
                }
            default:
                if short.count <= 18 { return upper }
                return ""
            }
        }()

        let rawCond = id.condition.trimmingCharacters(in: .whitespacesAndNewlines)
        let condLabel: String
        if !rawCond.isEmpty {
            condLabel = rawCond.uppercased()
        } else if id.isUsed {
            let cancel = id.cancelType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            condLabel = cancel.contains("cto") ? "USED (CTO)" : "USED"
        } else {
            condLabel = "MINT"
        }

        if !centeringPrefix.isEmpty && !condLabel.contains(centeringPrefix) {
            return "\(centeringPrefix) \(condLabel)"
        }
        return condLabel
    }

    private static func defaultCompactDetailLine(for id: StampIdentification) -> String {
        var leadParts: [String] = []
        let year = id.year.trimmingCharacters(in: .whitespacesAndNewlines)
        if !year.isEmpty { leadParts.append(year) }
        let denom = id.localizedValue(for: "denomination", fallback: id.denomination)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !denom.isEmpty { leadParts.append(denom) }

        let subject = id.localizedValue(for: "design_subject", fallback: id.designSubject)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !subject.isEmpty {
            leadParts.append(subject)
        } else {
            let desc = id.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !desc.isEmpty { leadParts.append(desc) }
        }

        var line = leadParts.joined(separator: " ")

        let color = id.localizedValue(for: "color", fallback: id.color)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !color.isEmpty && !line.localizedCaseInsensitiveContains(color) {
            line = line.isEmpty ? color : "\(line), \(color)"
        }

        let perf = id.perforation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !perf.isEmpty {
            let perfText = perf.lowercased().contains("perf") || perf.lowercased().contains("imperf")
                ? perf
                : "Perf. \(perf)"
            line = line.isEmpty ? perfText : "\(line) · \(perfText)"
        }

        return line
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

    private func config(for targetFormat: StampInfographicFormat) -> StampShareImageConfiguration {
        StampShareImageConfiguration(
            format: targetFormat,
            countryName: countryName,
            compactConditionLine: compactConditionLine,
            compactDetailLine: compactDetailLine,
            pitchBlackBackground: pitchBlackBackground,
            title: title,
            subtitle: metadataSubtitle,
            catalogSystem: catalogSystem,
            catalogNumber: catalogNumber,
            catalogIsEstimated: targetFormat == .compactEBay ? false : catalogIsEstimated,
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

    private var currentConfig: StampShareImageConfiguration {
        config(for: format)
    }

    /// Full export pack for eBay / HipStamp / Windows transfer: Infographic + Tight Full-Size Front + Tight Full-Size Back (if present).
    private func buildExportPackImages() -> [UIImage] {
        var pack: [UIImage] = []
        if format == .cleanPhoto && !includeReverse {
            pack.append(processedObverse)
            if let back = processedReverse {
                pack.append(back)
            }
        } else {
            pack.append(renderCurrentImage())
            pack.append(processedObverse)
            if let back = processedReverse {
                pack.append(back)
            }
        }
        return pack
    }

    private var exportPackCount: Int {
        if format == .cleanPhoto && !includeReverse {
            return processedReverse != nil ? 2 : 1
        }
        return processedReverse != nil ? 3 : 2
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Visual Format Selector Thumbnails at the top
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Infographic Format")
                            .font(.headline)

                        HStack(spacing: 10) {
                            ForEach(StampInfographicFormat.allCases) { option in
                                formatThumbnailButton(for: option)
                            }
                        }
                    }

                    // 2. Live Rendered Preview & Copy / Export Controls
                    VStack(spacing: 10) {
                        ZStack {
                            if let previewImage {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .frame(maxHeight: 380)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                                    }
                                    .shadow(color: .black.opacity(0.24), radius: 12, y: 6)
                            }

                            if isProcessingPhotos {
                                ProgressView()
                                    .padding(12)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }

                        // Instant Stamp Photo Cleanup Toggles (Pitch-Black Background & Tight Auto-Crop)
                        VStack(spacing: 10) {
                            Toggle(isOn: $pitchBlackBackground) {
                                Label("Pitch-Black Background", systemImage: "moon.fill")
                                    .font(.subheadline.weight(.medium))
                            }

                            Divider()

                            Toggle(isOn: $tightCrop) {
                                Label("Auto-Crop Tight", systemImage: "crop")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        // Row 1: Primary Infographic Copy & Full Pack Share
                        HStack(spacing: 10) {
                            Button {
                                copyImageToClipboard(renderCurrentImage(), feedback: $copiedInfographicFeedback)
                            } label: {
                                Label(
                                    copiedInfographicFeedback ? "Copied!" : "Copy Infographic",
                                    systemImage: copiedInfographicFeedback ? "checkmark.circle.fill" : "doc.on.doc"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(copiedInfographicFeedback ? .green : .stampBlue)

                            Button {
                                shareActivityPayload = ShareableStampImages(images: buildExportPackImages())
                            } label: {
                                Label(
                                    String(localized: "Share All (\(exportPackCount))"),
                                    systemImage: "square.and.arrow.up"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.stampTeal)
                        }

                        // Row 2: Direct Full-Size Tightly-Cropped Front / Back Photo Copy + Text
                        HStack(spacing: 8) {
                            Button {
                                copyImageToClipboard(processedObverse, feedback: $copiedFrontFeedback)
                            } label: {
                                Label(
                                    copiedFrontFeedback ? "Copied!" : "Copy Front",
                                    systemImage: copiedFrontFeedback ? "checkmark.circle.fill" : "photo"
                                )
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.bordered)
                            .tint(copiedFrontFeedback ? .green : .primary)

                            if let back = processedReverse {
                                Button {
                                    copyImageToClipboard(back, feedback: $copiedBackFeedback)
                                } label: {
                                    Label(
                                        copiedBackFeedback ? "Copied!" : "Copy Back",
                                        systemImage: copiedBackFeedback ? "checkmark.circle.fill" : "photo.on.rectangle"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.bordered)
                                .tint(copiedBackFeedback ? .green : .primary)
                            }

                            Button {
                                copyListingTextToClipboard()
                            } label: {
                                Label(
                                    copiedTextFeedback ? "Copied!" : "Copy Text",
                                    systemImage: copiedTextFeedback ? "checkmark.circle.fill" : "text.badge.plus"
                                )
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.bordered)
                            .tint(copiedTextFeedback ? .green : .primary)
                        }

                        // Row 3: Save Complete Listing Pack (Infographic + Front + Back) to Photos
                        Button {
                            saveAllToPhotos()
                        } label: {
                            Label(
                                savedFeedback ? "Saved to Photos!" : "Save All to Photos",
                                systemImage: savedFeedback ? "checkmark.circle.fill" : "square.and.arrow.down"
                            )
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .tint(savedFeedback ? .green : .primary)

                        Text("Share All exports the infographic plus full-size tightly cropped Front\(processedReverse != nil ? " & Back" : "") photos for eBay, HipStamp, Instagram, or transfer to Windows/Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    // 3. Infographic Text & Catalog Details
                    if format != .cleanPhoto {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Catalog & Listing Details")
                                .font(.headline)

                            if format == .compactEBay {
                                HStack(spacing: 10) {
                                    Text("Country")
                                        .font(.subheadline)
                                    Spacer()
                                    TextField("e.g. US", text: $countryName)
                                        .textFieldStyle(.roundedBorder)
                                        .multilineTextAlignment(.trailing)
                                        .frame(maxWidth: 200)
                                }
                            }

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

                                TextField("e.g. 117", text: $catalogNumber)
                                    .textFieldStyle(.roundedBorder)
                                    .autocorrectionDisabled()
                            }

                            if format == .detailed && !catalogNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Toggle("Mark as Estimated (?)", isOn: $catalogIsEstimated)
                                    .font(.subheadline)
                            }

                            if format == .compactEBay {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Condition Line")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    TextField("e.g. FINE MINT", text: $compactConditionLine)
                                        .textFieldStyle(.roundedBorder)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Brief Details")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    TextField("e.g. 1869 12c S.S. Adriatic, Green · Perf. 12", text: $compactDetailLine, axis: .vertical)
                                        .lineLimit(1...3)
                                        .textFieldStyle(.roundedBorder)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Additional Text")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    TextField("Optional footer note (e.g. Free shipping)", text: $additionalText, axis: .vertical)
                                        .lineLimit(1...3)
                                        .textFieldStyle(.roundedBorder)
                                }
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
                    }

                    // 4. Layout & Style Options
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Size & Style")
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
                            Toggle("Include Back Photo in Infographic", isOn: $includeReverse)
                                .font(.subheadline)
                        }

                        if format == .detailed && !computedSpecBadges.isEmpty {
                            Toggle("Show Quick-Spec Badges", isOn: $showSpecBadges)
                                .font(.subheadline)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // 5. Detailed Format Fields (Condition Notes, Additional Text, Title & Attribution)
                    if format == .detailed {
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
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Stamp Infographic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $shareActivityPayload) { item in
                StampShareActivitySheet(images: item.images)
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
                reprocessStampPhotos()
            }
            .onChange(of: pitchBlackBackground) { _, _ in reprocessStampPhotos() }
            .onChange(of: tightCrop) { _, _ in reprocessStampPhotos() }
            .onChange(of: format) { _, _ in refreshPreview() }
            .onChange(of: countryName) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: compactConditionLine) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: compactDetailLine) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: title) { _, _ in refreshPreview() }
            .onChange(of: catalogSystem) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: catalogNumber) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: catalogIsEstimated) { _, _ in refreshPreview() }
            .onChange(of: askingPrice) { _, _ in refreshPreview() }
            .onChange(of: includeReverse) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: showSpecBadges) { _, _ in refreshPreview() }
            .onChange(of: includeConditionNotes) { _, _ in refreshPreview() }
            .onChange(of: conditionNotes) { _, _ in refreshPreview() }
            .onChange(of: additionalText) { _, _ in refreshPreview() }
            .onChange(of: includeAppAttribution) { _, _ in refreshPreview() }
            .onChange(of: theme) { _, _ in refreshPreviewAndThumbnails() }
            .onChange(of: aspectRatio) { _, _ in refreshPreview() }
        }
    }

    @ViewBuilder
    private func formatThumbnailButton(for option: StampInfographicFormat) -> some View {
        let isSelected = format == option
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                format = option
            }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let thumb = formatThumbnails[option] {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.black
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isSelected ? Color.stampBlue : Color.primary.opacity(0.14), lineWidth: isSelected ? 2.5 : 1)
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white, Color.stampBlue)
                            .padding(4)
                    }
                }

                Text(option.title)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.stampBlue : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(6)
            .background(
                isSelected ? Color.stampBlue.opacity(0.10) : Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func reprocessStampPhotos() {
        processingGeneration += 1
        let gen = processingGeneration
        let rawFront = obverseImage
        let rawBack = reverseImage
        let wantCrop = tightCrop
        let wantBlack = pitchBlackBackground

        if !wantCrop && !wantBlack {
            processedObverse = rawFront
            processedReverse = rawBack
            isProcessingPhotos = false
            refreshPreviewAndThumbnails()
            return
        }

        isProcessingPhotos = true
        Task.detached(priority: .userInitiated) {
            let cleanFront = StampImageEditor.prepareForInfographic(
                rawFront,
                tightCrop: wantCrop,
                pitchBlackBackground: wantBlack
            )
            let cleanBack = rawBack.map {
                StampImageEditor.prepareForInfographic(
                    $0,
                    tightCrop: wantCrop,
                    pitchBlackBackground: wantBlack
                )
            }
            await MainActor.run {
                guard gen == processingGeneration else { return }
                processedObverse = cleanFront
                processedReverse = cleanBack
                isProcessingPhotos = false
                refreshPreviewAndThumbnails()
            }
        }
    }

    private func renderCurrentImage() -> UIImage {
        StampShareImageRenderer.render(
            obverse: processedObverse,
            reverse: processedReverse,
            configuration: currentConfig
        )
    }

    private func refreshPreview() {
        previewImage = renderCurrentImage()
    }

    private func refreshPreviewAndThumbnails() {
        previewImage = renderCurrentImage()
        var thumbs: [StampInfographicFormat: UIImage] = [:]
        for option in StampInfographicFormat.allCases {
            var cfg = config(for: option)
            cfg.aspectRatio = .square
            let rendered = StampShareImageRenderer.render(
                obverse: processedObverse,
                reverse: processedReverse,
                configuration: cfg
            )
            thumbs[option] = rendered.resizedForStampEditing(maxDimension: 260)
        }
        formatThumbnails = thumbs
    }

    private func copyImageToClipboard(_ image: UIImage, feedback: Binding<Bool>) {
        UIPasteboard.general.image = image
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        feedback.wrappedValue = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            feedback.wrappedValue = false
        }
    }

    private func copyListingTextToClipboard() {
        var lines: [String] = []
        if format == .compactEBay {
            let header = currentConfig.compactTopHeader
            if !header.isEmpty { lines.append(header) }
            let cond = compactConditionLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cond.isEmpty { lines.append(cond) }
            let detail = compactDetailLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !detail.isEmpty { lines.append(detail) }
            let price = askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
            if !price.isEmpty { lines.append("\(String(localized: "Price")): \(price)") }
        } else {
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
        }

        let trimmedExtra = additionalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExtra.isEmpty {
            lines.append("")
            lines.append(trimmedExtra)
        }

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

    private func saveAllToPhotos() {
        let images = buildExportPackImages()
        StampPhotoAlbumSaver.saveAll(images) { error in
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
    }

    private struct ShareableStampImages: Identifiable {
        let id = UUID()
        let images: [UIImage]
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

    static func saveAll(_ images: [UIImage], completion: @escaping (Error?) -> Void) {
        guard let first = images.first else {
            completion(nil)
            return
        }
        let rest = Array(images.dropFirst())
        let saver = StampPhotoAlbumSaver { error in
            if let error {
                completion(error)
            } else {
                saveAll(rest, completion: completion)
            }
        }
        saver.save(first)
    }

    @objc private func didFinishSaving(_ image: UIImage, withError error: Error?, contextInfo: UnsafeRawPointer) {
        DispatchQueue.main.async {
            self.completion(error)
            Self.activeSavers.removeAll { $0 === self }
        }
    }
}

private struct StampShareActivitySheet: UIViewControllerRepresentable {
    let images: [UIImage]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: images, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Multi-Stamp Share Image (Lot / Collage Export)

enum MultiStampShareLayout: String, CaseIterable, Identifiable {
    case stacked
    case fullCards
    case grid2Col

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stacked: return String(localized: "Stacked")
        case .fullCards: return String(localized: "Full Cards")
        case .grid2Col: return String(localized: "2-Col Grid")
        }
    }
}

struct MultiStampShareEntry: Identifiable {
    let id: Int
    let identification: StampIdentification
    let obverseImage: UIImage
    let reverseImage: UIImage?

    var metadataSubtitle: String {
        [
            identification.displayCountry,
            identification.year.trimmingCharacters(in: .whitespacesAndNewlines),
            identification.displayCategory,
            identification.localizedValue(for: "denomination", fallback: identification.denomination)
        ].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    var catalogLabel: String {
        if let scott = identification.scottNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !scott.isEmpty {
            return StampCatalogSystem.scott.formattedNumber(scott)
        }
        if let michel = identification.michelNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !michel.isEmpty {
            return StampCatalogSystem.michel.formattedNumber(michel)
        }
        if let gibbons = identification.gibbonsNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !gibbons.isEmpty {
            return StampCatalogSystem.gibbons.formattedNumber(gibbons)
        }
        return ""
    }

    var specBadges: [String] {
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
            let shortCentering = centering.components(separatedBy: " (").first ?? centering
            badges.append(shortCentering)
        }

        let perf = identification.perforation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !perf.isEmpty {
            let perfText = perf.lowercased().contains("perf") || perf.lowercased().contains("imperf") ? perf : "Perf \(perf)"
            badges.append(perfText)
        }

        let price = identification.askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !price.isEmpty && badges.count < 4 {
            badges.append(price)
        }
        return Array(badges.prefix(4))
    }

    var conditionNotesText: String {
        identification.localizedValue(for: "condition_comments", fallback: identification.conditionComments)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MultiStampShareImageConfiguration {
    var lotTitle: String
    var lotPrice: String
    var layout: MultiStampShareLayout
    var theme: StampShareTheme
    var numberStamps: Bool
    var showSpecBadges: Bool
    var includeConditionNotes: Bool
    var includeReverse: Bool
    var additionalText: String
    var includeAppAttribution: Bool
}

enum MultiStampShareImageRenderer {
    static let maxSupportedStamps = 12

    static func render(
        entries: [MultiStampShareEntry],
        configuration: MultiStampShareImageConfiguration
    ) -> UIImage {
        let items = Array(entries.prefix(maxSupportedStamps))
        let canvasWidth: CGFloat = 1600
        let outerPad: CGFloat = 64
        let contentWidth = canvasWidth - outerPad * 2
        let isDark = configuration.theme == .dark

        let canvasBg = isDark
            ? UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1)
            : UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        let cardBg = isDark
            ? UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)
            : UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1)
        let photoStageBg = isDark
            ? UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1)
            : UIColor(red: 0.91, green: 0.92, blue: 0.94, alpha: 1)
        let cardStroke = isDark
            ? UIColor.white.withAlphaComponent(0.09)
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

        let numBadgeBg = isDark
            ? UIColor(red: 0.14, green: 0.42, blue: 0.72, alpha: 0.38)
            : UIColor(red: 0.09, green: 0.36, blue: 0.68, alpha: 0.14)
        let numBadgeBorder = isDark
            ? UIColor(red: 0.35, green: 0.68, blue: 0.96, alpha: 0.65)
            : UIColor(red: 0.09, green: 0.36, blue: 0.68, alpha: 0.38)
        let numBadgeText = isDark
            ? UIColor(red: 0.65, green: 0.85, blue: 1.0, alpha: 1)
            : UIColor(red: 0.07, green: 0.28, blue: 0.56, alpha: 1)

        let catBg = isDark
            ? UIColor(red: 0.14, green: 0.56, blue: 0.56, alpha: 0.28)
            : UIColor(red: 0.06, green: 0.43, blue: 0.58, alpha: 0.12)
        let catBorder = isDark
            ? UIColor(red: 0.32, green: 0.86, blue: 0.78, alpha: 0.55)
            : UIColor(red: 0.06, green: 0.43, blue: 0.58, alpha: 0.34)
        let catText = isDark
            ? UIColor(red: 0.50, green: 0.95, blue: 0.88, alpha: 1)
            : UIColor(red: 0.05, green: 0.35, blue: 0.48, alpha: 1)

        let priceBg = isDark
            ? UIColor(red: 0.14, green: 0.62, blue: 0.36, alpha: 0.28)
            : UIColor(red: 0.10, green: 0.54, blue: 0.28, alpha: 0.12)
        let priceBorder = isDark
            ? UIColor(red: 0.30, green: 0.84, blue: 0.52, alpha: 0.60)
            : UIColor(red: 0.10, green: 0.54, blue: 0.28, alpha: 0.38)
        let priceText = isDark
            ? UIColor(red: 0.50, green: 0.96, blue: 0.66, alpha: 1)
            : UIColor(red: 0.08, green: 0.44, blue: 0.22, alpha: 1)

        let specBg = isDark ? UIColor.white.withAlphaComponent(0.09) : UIColor.black.withAlphaComponent(0.05)
        let specBorder = isDark ? UIColor.white.withAlphaComponent(0.14) : UIColor.black.withAlphaComponent(0.09)
        let specText = isDark ? UIColor(white: 0.88, alpha: 1) : UIColor(red: 0.18, green: 0.22, blue: 0.28, alpha: 1)

        let lotTitle = configuration.lotTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let lotPrice = configuration.lotPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        let extraText = configuration.additionalText.trimmingCharacters(in: .whitespacesAndNewlines)

        let lotTitleStyle = NSMutableParagraphStyle()
        lotTitleStyle.lineBreakMode = .byWordWrapping
        lotTitleStyle.lineSpacing = 5
        let lotTitleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 52, weight: .bold),
            .foregroundColor: primaryText,
            .paragraphStyle: lotTitleStyle
        ]
        let lotPriceAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 28, weight: .bold),
            .foregroundColor: priceText
        ]

        let extraStyle = NSMutableParagraphStyle()
        extraStyle.lineBreakMode = .byWordWrapping
        extraStyle.lineSpacing = 5
        let extraAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 26, weight: .regular),
            .foregroundColor: mutedText,
            .paragraphStyle: extraStyle
        ]
        let attributionAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 21, weight: .medium),
            .foregroundColor: mutedText.withAlphaComponent(0.78)
        ]

        func measureText(_ text: String, attrs: [NSAttributedString.Key: Any], width: CGFloat) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            let rect = (text as NSString).boundingRect(
                with: CGSize(width: width, height: 1200),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
            return ceil(rect.height)
        }

        struct Badge {
            let text: String
            let attrs: [NSAttributedString.Key: Any]
            let bg: UIColor
            let border: UIColor
            let width: CGFloat
        }

        func makeBadge(_ text: String, font: UIFont, color: UIColor, bg: UIColor, border: UIColor, padX: CGFloat, maxW: CGFloat) -> Badge {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let w = min(maxW, ceil((text as NSString).size(withAttributes: attrs).width) + padX * 2)
            return Badge(text: text, attrs: attrs, bg: bg, border: border, width: w)
        }

        func layoutBadgeRows(_ badges: [Badge], maxWidth: CGFloat, gapX: CGFloat) -> [[Badge]] {
            var rows: [[Badge]] = []
            var row: [Badge] = []
            var x: CGFloat = 0
            for b in badges {
                if !row.isEmpty && x + gapX + b.width > maxWidth {
                    rows.append(row)
                    row = [b]
                    x = b.width
                } else {
                    x += (row.isEmpty ? 0 : gapX) + b.width
                    row.append(b)
                }
            }
            if !row.isEmpty { rows.append(row) }
            return rows
        }

        func drawBadgeRows(_ rows: [[Badge]], startX: CGFloat, startY: CGFloat, height: CGFloat, gapX: CGFloat, gapY: CGFloat, padX: CGFloat) -> CGFloat {
            var y = startY
            for (rIdx, row) in rows.enumerated() {
                var x = startX
                for b in row {
                    let rect = CGRect(x: x, y: y, width: b.width, height: height)
                    let path = UIBezierPath(roundedRect: rect, cornerRadius: height / 2)
                    b.bg.setFill(); path.fill()
                    b.border.setStroke(); path.lineWidth = 1.8; path.stroke()
                    let ts = (b.text as NSString).size(withAttributes: b.attrs)
                    (b.text as NSString).draw(
                        in: CGRect(x: rect.minX + padX, y: rect.minY + (height - ts.height) / 2, width: rect.width - padX * 2, height: ts.height + 2),
                        withAttributes: b.attrs
                    )
                    x += b.width + gapX
                }
                y += height
                if rIdx < rows.count - 1 { y += gapY }
            }
            return y
        }

        func drawPhoto(_ image: UIImage, in stageRect: CGRect, inset: CGFloat, radius: CGFloat) {
            let stagePath = UIBezierPath(roundedRect: stageRect, cornerRadius: radius)
            photoStageBg.setFill()
            stagePath.fill()

            let inner = stageRect.insetBy(dx: inset, dy: inset)
            guard image.size.width > 0, image.size.height > 0 else { return }
            let scale = min(inner.width / image.size.width, inner.height / image.size.height)
            let w = image.size.width * scale
            let h = image.size.height * scale
            let drawRect = CGRect(x: inner.midX - w / 2, y: inner.midY - h / 2, width: w, height: h)

            if let ctx = UIGraphicsGetCurrentContext() {
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 16, color: UIColor.black.withAlphaComponent(0.30).cgColor)
                UIBezierPath(roundedRect: drawRect, cornerRadius: 12).addClip()
                image.draw(in: drawRect)
                ctx.restoreGState()
            }
        }

        // Pre-measure header
        var headerHeight: CGFloat = 0
        let lotPricePillH: CGFloat = 46
        if !lotTitle.isEmpty || !lotPrice.isEmpty {
            let lotPriceWidth: CGFloat = lotPrice.isEmpty ? 0 : (ceil((lotPrice as NSString).size(withAttributes: lotPriceAttrs).width) + 44)
            let titleMaxW = lotPrice.isEmpty ? contentWidth : max(300, contentWidth - lotPriceWidth - 24)
            let th = measureText(lotTitle, attrs: lotTitleAttrs, width: titleMaxW)
            headerHeight = max(th, lotPrice.isEmpty ? 0 : lotPricePillH) + 34
        }

        // Pre-measure each item based on layout
        let cardGap: CGFloat = 30
        var cardHeights: [CGFloat] = []

        let itemTitleStyle = NSMutableParagraphStyle()
        itemTitleStyle.lineBreakMode = .byWordWrapping
        itemTitleStyle.lineSpacing = 4

        let condStyle = NSMutableParagraphStyle()
        condStyle.lineBreakMode = .byWordWrapping
        condStyle.lineSpacing = 4

        let titleFontSize: CGFloat = configuration.layout == .fullCards ? 44 : (configuration.layout == .stacked ? 38 : 30)
        let subFontSize: CGFloat = configuration.layout == .fullCards ? 26 : (configuration.layout == .stacked ? 24 : 21)
        let condFontSize: CGFloat = configuration.layout == .fullCards ? 28 : (configuration.layout == .stacked ? 25 : 22)

        let itemTitleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: titleFontSize, weight: .bold),
            .foregroundColor: primaryText,
            .paragraphStyle: itemTitleStyle
        ]
        let itemSubAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: subFontSize, weight: .medium),
            .foregroundColor: mutedText
        ]
        let itemCondHeaderAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 19, weight: .bold),
            .foregroundColor: mutedText,
            .kern: 1.1
        ]
        let itemCondAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: condFontSize, weight: .regular),
            .foregroundColor: secondaryText,
            .paragraphStyle: condStyle
        ]
        let sideCapAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 19, weight: .semibold),
            .foregroundColor: mutedText,
            .kern: 1.0
        ]

        func itemTopBadges(for entry: MultiStampShareEntry, index: Int, maxW: CGFloat) -> [Badge] {
            var badges: [Badge] = []
            let font = UIFont.monospacedDigitSystemFont(ofSize: configuration.layout == .grid2Col ? 22 : 25, weight: .bold)
            if configuration.numberStamps {
                badges.append(makeBadge("#\(index + 1)", font: font, color: numBadgeText, bg: numBadgeBg, border: numBadgeBorder, padX: 16, maxW: maxW))
            }
            if !entry.catalogLabel.isEmpty {
                badges.append(makeBadge(entry.catalogLabel, font: font, color: catText, bg: catBg, border: catBorder, padX: 18, maxW: maxW))
            }
            return badges
        }

        func itemSpecBadges(for entry: MultiStampShareEntry, maxW: CGFloat) -> [Badge] {
            guard configuration.showSpecBadges else { return [] }
            let font = UIFont.systemFont(ofSize: configuration.layout == .grid2Col ? 20 : 22, weight: .semibold)
            return entry.specBadges.map { makeBadge($0, font: font, color: specText, bg: specBg, border: specBorder, padX: 16, maxW: maxW) }
        }

        let badgeH: CGFloat = configuration.layout == .grid2Col ? 36 : 42

        switch configuration.layout {
        case .stacked:
            let cardPad: CGFloat = 34
            for (idx, entry) in items.enumerated() {
                let hasBack = configuration.includeReverse && entry.reverseImage != nil
                let photoColW: CGFloat = hasBack ? 560 : 420
                let photoColH: CGFloat = hasBack ? 360 : 420
                let textColW = contentWidth - cardPad * 2 - photoColW - 34

                var textH: CGFloat = 0
                let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: textColW), maxWidth: textColW, gapX: 10)
                if !topRows.isEmpty { textH += CGFloat(topRows.count) * badgeH + CGFloat(topRows.count - 1) * 8 + 14 }
                textH += measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: textColW) + 8
                if !entry.metadataSubtitle.isEmpty {
                    textH += measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: textColW) + 14
                }
                let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: textColW), maxWidth: textColW, gapX: 10)
                if !specRows.isEmpty { textH += CGFloat(specRows.count) * badgeH + CGFloat(specRows.count - 1) * 8 + 16 }
                if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                    textH += 24 + 6 + measureText(entry.conditionNotesText, attrs: itemCondAttrs, width: textColW)
                }

                cardHeights.append(max(photoColH, textH) + cardPad * 2)
            }

        case .fullCards:
            let cardPad: CGFloat = 42
            let innerW = contentWidth - cardPad * 2
            for (idx, entry) in items.enumerated() {
                let hasBack = configuration.includeReverse && entry.reverseImage != nil
                var h = cardPad * 2
                let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: innerW), maxWidth: innerW, gapX: 12)
                if !topRows.isEmpty { h += CGFloat(topRows.count) * badgeH + CGFloat(topRows.count - 1) * 10 + 16 }
                h += measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: innerW) + 8
                if !entry.metadataSubtitle.isEmpty {
                    h += measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: innerW) + 16
                }
                let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: innerW), maxWidth: innerW, gapX: 10)
                if !specRows.isEmpty { h += CGFloat(specRows.count) * badgeH + CGFloat(specRows.count - 1) * 10 + 20 }

                let imgBoxH: CGFloat = hasBack ? 560 : 680
                h += imgBoxH
                if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                    h += 24 + 26 + 6 + measureText(entry.conditionNotesText, attrs: itemCondAttrs, width: innerW)
                }
                cardHeights.append(h)
            }

        case .grid2Col:
            let colW = (contentWidth - cardGap) / 2
            let tilePad: CGFloat = 28
            let innerW = colW - tilePad * 2
            let photoH: CGFloat = 440
            for (idx, entry) in items.enumerated() {
                var h = tilePad * 2 + photoH + 18
                let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: innerW), maxWidth: innerW, gapX: 8)
                if !topRows.isEmpty { h += CGFloat(topRows.count) * badgeH + CGFloat(topRows.count - 1) * 8 + 12 }
                h += measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: innerW) + 6
                if !entry.metadataSubtitle.isEmpty {
                    h += measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: innerW) + 10
                }
                let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: innerW), maxWidth: innerW, gapX: 8)
                if !specRows.isEmpty { h += CGFloat(specRows.count) * badgeH + CGFloat(specRows.count - 1) * 8 + 10 }
                if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                    h += 12 + min(110, measureText(entry.conditionNotesText, attrs: itemCondAttrs, width: innerW))
                }
                cardHeights.append(h)
            }
        }

        // Compute total body height
        var bodyHeight: CGFloat = 0
        var gridRowHeights: [CGFloat] = []
        if configuration.layout == .grid2Col {
            for r in stride(from: 0, to: items.count, by: 2) {
                let leftH = cardHeights[r]
                let rightH = (r + 1 < items.count) ? cardHeights[r + 1] : 0
                let rowH = max(leftH, rightH)
                gridRowHeights.append(rowH)
                bodyHeight += rowH + (r + 2 < items.count ? cardGap : 0)
            }
        } else {
            for (idx, ch) in cardHeights.enumerated() {
                bodyHeight += ch + (idx < cardHeights.count - 1 ? cardGap : 0)
            }
        }

        var footerHeight: CGFloat = 0
        let extraH = measureText(extraText, attrs: extraAttrs, width: contentWidth)
        if extraH > 0 {
            footerHeight += 32 + extraH
        }
        if configuration.includeAppAttribution {
            footerHeight += (extraH > 0 ? 22 : 24) + 28
        }

        let totalHeight = outerPad * 2 + headerHeight + bodyHeight + footerHeight
        let outputSize = CGSize(width: canvasWidth, height: ceil(totalHeight))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: outputSize, format: format).image { renderer in
            let ctx = renderer.cgContext
            canvasBg.setFill()
            ctx.fill(CGRect(origin: .zero, size: outputSize))

            var y = outerPad

            // 1. Optional Lot Header (Title + Lot Price Pill)
            if !lotTitle.isEmpty || !lotPrice.isEmpty {
                let lotPriceW: CGFloat = lotPrice.isEmpty ? 0 : (ceil((lotPrice as NSString).size(withAttributes: lotPriceAttrs).width) + 44)
                let titleMaxW = lotPrice.isEmpty ? contentWidth : max(300, contentWidth - lotPriceW - 24)
                let th = measureText(lotTitle, attrs: lotTitleAttrs, width: titleMaxW)

                if !lotTitle.isEmpty {
                    (lotTitle as NSString).draw(
                        with: CGRect(x: outerPad, y: y, width: titleMaxW, height: th + 4),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: lotTitleAttrs,
                        context: nil
                    )
                }

                if !lotPrice.isEmpty {
                    let pillRect = CGRect(x: outerPad + contentWidth - lotPriceW, y: y + 4, width: lotPriceW, height: lotPricePillH)
                    let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: lotPricePillH / 2)
                    priceBg.setFill(); pillPath.fill()
                    priceBorder.setStroke(); pillPath.lineWidth = 2; pillPath.stroke()
                    let ts = (lotPrice as NSString).size(withAttributes: lotPriceAttrs)
                    (lotPrice as NSString).draw(
                        at: CGPoint(x: pillRect.minX + 22, y: pillRect.minY + (lotPricePillH - ts.height) / 2),
                        withAttributes: lotPriceAttrs
                    )
                }
                y += max(th, lotPrice.isEmpty ? 0 : lotPricePillH) + 34
            }

            // 2. Render Stamp Cards
            switch configuration.layout {
            case .stacked:
                let cardPad: CGFloat = 34
                for (idx, entry) in items.enumerated() {
                    let ch = cardHeights[idx]
                    let cardRect = CGRect(x: outerPad, y: y, width: contentWidth, height: ch)
                    let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 28)
                    cardBg.setFill(); cardPath.fill()
                    cardStroke.setStroke(); cardPath.lineWidth = 2; cardPath.stroke()

                    let hasBack = configuration.includeReverse && entry.reverseImage != nil
                    let photoColW: CGFloat = hasBack ? 560 : 420
                    let photoColH = ch - cardPad * 2
                    let photoX = cardRect.minX + cardPad
                    let photoY = cardRect.minY + cardPad

                    if hasBack, let rev = entry.reverseImage {
                        let subGap: CGFloat = 14
                        let halfW = (photoColW - subGap) / 2
                        drawPhoto(entry.obverseImage, in: CGRect(x: photoX, y: photoY, width: halfW, height: photoColH), inset: 16, radius: 18)
                        drawPhoto(rev, in: CGRect(x: photoX + halfW + subGap, y: photoY, width: halfW, height: photoColH), inset: 16, radius: 18)
                    } else {
                        drawPhoto(entry.obverseImage, in: CGRect(x: photoX, y: photoY, width: photoColW, height: photoColH), inset: 20, radius: 20)
                    }

                    let textX = photoX + photoColW + 34
                    let textW = cardRect.maxX - cardPad - textX
                    var ty = cardRect.minY + cardPad

                    let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: textW), maxWidth: textW, gapX: 10)
                    if !topRows.isEmpty {
                        ty = drawBadgeRows(topRows, startX: textX, startY: ty, height: badgeH, gapX: 10, gapY: 8, padX: 16) + 14
                    }

                    let th = measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: textW)
                    (entry.identification.displayTitle as NSString).draw(
                        with: CGRect(x: textX, y: ty, width: textW, height: th + 4),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: itemTitleAttrs,
                        context: nil
                    )
                    ty += th + 8

                    if !entry.metadataSubtitle.isEmpty {
                        let sh = measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: textW)
                        (entry.metadataSubtitle as NSString).draw(
                            with: CGRect(x: textX, y: ty, width: textW, height: sh + 4),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: itemSubAttrs,
                            context: nil
                        )
                        ty += sh + 14
                    }

                    let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: textW), maxWidth: textW, gapX: 10)
                    if !specRows.isEmpty {
                        ty = drawBadgeRows(specRows, startX: textX, startY: ty, height: badgeH, gapX: 10, gapY: 8, padX: 16) + 16
                    }

                    if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                        (String(localized: "CONDITION NOTES").uppercased() as NSString).draw(
                            in: CGRect(x: textX, y: ty, width: textW, height: 24),
                            withAttributes: itemCondHeaderAttrs
                        )
                        ty += 28
                        let cH = measureText(entry.conditionNotesText, attrs: itemCondAttrs, width: textW)
                        (entry.conditionNotesText as NSString).draw(
                            with: CGRect(x: textX, y: ty, width: textW, height: cH + 4),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: itemCondAttrs,
                            context: nil
                        )
                    }

                    y += ch + (idx < items.count - 1 ? cardGap : 0)
                }

            case .fullCards:
                let cardPad: CGFloat = 42
                let innerW = contentWidth - cardPad * 2
                for (idx, entry) in items.enumerated() {
                    let ch = cardHeights[idx]
                    let cardRect = CGRect(x: outerPad, y: y, width: contentWidth, height: ch)
                    let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 30)
                    cardBg.setFill(); cardPath.fill()
                    cardStroke.setStroke(); cardPath.lineWidth = 2; cardPath.stroke()

                    let x0 = cardRect.minX + cardPad
                    var cy = cardRect.minY + cardPad

                    let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: innerW), maxWidth: innerW, gapX: 12)
                    if !topRows.isEmpty {
                        cy = drawBadgeRows(topRows, startX: x0, startY: cy, height: badgeH, gapX: 12, gapY: 10, padX: 16) + 16
                    }

                    let th = measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: innerW)
                    (entry.identification.displayTitle as NSString).draw(
                        with: CGRect(x: x0, y: cy, width: innerW, height: th + 4),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: itemTitleAttrs,
                        context: nil
                    )
                    cy += th + 8

                    if !entry.metadataSubtitle.isEmpty {
                        let sh = measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: innerW)
                        (entry.metadataSubtitle as NSString).draw(
                            with: CGRect(x: x0, y: cy, width: innerW, height: sh + 4),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: itemSubAttrs,
                            context: nil
                        )
                        cy += sh + 16
                    }

                    let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: innerW), maxWidth: innerW, gapX: 10)
                    if !specRows.isEmpty {
                        cy = drawBadgeRows(specRows, startX: x0, startY: cy, height: badgeH, gapX: 10, gapY: 10, padX: 16) + 20
                    }

                    let hasBack = configuration.includeReverse && entry.reverseImage != nil
                    let imgBoxH: CGFloat = hasBack ? 560 : 680
                    if hasBack, let rev = entry.reverseImage {
                        let gap: CGFloat = 24
                        let halfW = (innerW - gap) / 2
                        let leftStage = CGRect(x: x0, y: cy, width: halfW, height: imgBoxH)
                        let rightStage = CGRect(x: x0 + halfW + gap, y: cy, width: halfW, height: imgBoxH)
                        drawPhoto(entry.obverseImage, in: CGRect(x: leftStage.minX, y: leftStage.minY, width: halfW, height: imgBoxH - 36), inset: 22, radius: 22)
                        drawPhoto(rev, in: CGRect(x: rightStage.minX, y: rightStage.minY, width: halfW, height: imgBoxH - 36), inset: 22, radius: 22)
                        let fStr = String(localized: "FRONT").uppercased()
                        let bStr = String(localized: "BACK").uppercased()
                        let fW = (fStr as NSString).size(withAttributes: sideCapAttrs).width
                        let bW = (bStr as NSString).size(withAttributes: sideCapAttrs).width
                        (fStr as NSString).draw(at: CGPoint(x: leftStage.midX - fW / 2, y: leftStage.maxY - 26), withAttributes: sideCapAttrs)
                        (bStr as NSString).draw(at: CGPoint(x: rightStage.midX - bW / 2, y: rightStage.maxY - 26), withAttributes: sideCapAttrs)
                    } else {
                        drawPhoto(entry.obverseImage, in: CGRect(x: x0, y: cy, width: innerW, height: imgBoxH), inset: 28, radius: 24)
                    }
                    cy += imgBoxH

                    if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                        cy += 24
                        (String(localized: "CONDITION NOTES").uppercased() as NSString).draw(
                            in: CGRect(x: x0, y: cy, width: innerW, height: 26),
                            withAttributes: itemCondHeaderAttrs
                        )
                        cy += 30
                        let cH = measureText(entry.conditionNotesText, attrs: itemCondAttrs, width: innerW)
                        (entry.conditionNotesText as NSString).draw(
                            with: CGRect(x: x0, y: cy, width: innerW, height: cH + 4),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: itemCondAttrs,
                            context: nil
                        )
                    }

                    y += ch + (idx < items.count - 1 ? cardGap : 0)
                }

            case .grid2Col:
                let colW = (contentWidth - cardGap) / 2
                let tilePad: CGFloat = 28
                let innerW = colW - tilePad * 2
                let photoH: CGFloat = 440

                for (rowIdx, rowStart) in stride(from: 0, to: items.count, by: 2).enumerated() {
                    let rowH = gridRowHeights[rowIdx]
                    for col in 0..<2 {
                        let idx = rowStart + col
                        guard idx < items.count else { break }
                        let entry = items[idx]
                        let tileX = outerPad + CGFloat(col) * (colW + cardGap)
                        let tileRect = CGRect(x: tileX, y: y, width: colW, height: rowH)
                        let tilePath = UIBezierPath(roundedRect: tileRect, cornerRadius: 26)
                        cardBg.setFill(); tilePath.fill()
                        cardStroke.setStroke(); tilePath.lineWidth = 2; tilePath.stroke()

                        let x0 = tileRect.minX + tilePad
                        var ty = tileRect.minY + tilePad

                        let topRows = layoutBadgeRows(itemTopBadges(for: entry, index: idx, maxW: innerW), maxWidth: innerW, gapX: 8)
                        if !topRows.isEmpty {
                            ty = drawBadgeRows(topRows, startX: x0, startY: ty, height: badgeH, gapX: 8, gapY: 8, padX: 14) + 12
                        }

                        drawPhoto(entry.obverseImage, in: CGRect(x: x0, y: ty, width: innerW, height: photoH), inset: 18, radius: 18)
                        ty += photoH + 18

                        let th = measureText(entry.identification.displayTitle, attrs: itemTitleAttrs, width: innerW)
                        (entry.identification.displayTitle as NSString).draw(
                            with: CGRect(x: x0, y: ty, width: innerW, height: th + 4),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: itemTitleAttrs,
                            context: nil
                        )
                        ty += th + 6

                        if !entry.metadataSubtitle.isEmpty {
                            let sh = measureText(entry.metadataSubtitle, attrs: itemSubAttrs, width: innerW)
                            (entry.metadataSubtitle as NSString).draw(
                                with: CGRect(x: x0, y: ty, width: innerW, height: sh + 4),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: itemSubAttrs,
                                context: nil
                            )
                            ty += sh + 10
                        }

                        let specRows = layoutBadgeRows(itemSpecBadges(for: entry, maxW: innerW), maxWidth: innerW, gapX: 8)
                        if !specRows.isEmpty {
                            ty = drawBadgeRows(specRows, startX: x0, startY: ty, height: badgeH, gapX: 8, gapY: 8, padX: 14) + 10
                        }

                        if configuration.includeConditionNotes && !entry.conditionNotesText.isEmpty {
                            let maxCondH = max(40, tileRect.maxY - tilePad - ty)
                            (entry.conditionNotesText as NSString).draw(
                                with: CGRect(x: x0, y: ty + 4, width: innerW, height: min(110, maxCondH)),
                                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                                attributes: itemCondAttrs,
                                context: nil
                            )
                        }
                    }
                    y += rowH + (rowStart + 2 < items.count ? cardGap : 0)
                }
            }

            // 3. Footer (Additional Text + Optional App Attribution)
            if extraH > 0 {
                y += 16
                dividerColor.setFill()
                ctx.fill(CGRect(x: outerPad, y: y, width: contentWidth, height: 2))
                y += 16
                (extraText as NSString).draw(
                    with: CGRect(x: outerPad, y: y, width: contentWidth, height: extraH + 4),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: extraAttrs,
                    context: nil
                )
                y += extraH
            }

            if configuration.includeAppAttribution {
                let brand = String(localized: "Cataloged with StampManage ID")
                (brand as NSString).draw(
                    in: CGRect(x: outerPad, y: y + 20, width: contentWidth, height: 28),
                    withAttributes: attributionAttrs
                )
            }
        }
    }
}

struct MultiStampShareImageSheet: View {
    @Environment(\.dismiss) private var dismiss

    let entries: [MultiStampShareEntry]

    @State private var lotTitle: String
    @State private var lotPrice: String = ""
    @State private var layout: MultiStampShareLayout = .stacked
    @State private var theme: StampShareTheme = .dark
    @State private var pitchBlackBackground: Bool = true
    @State private var tightCrop: Bool = true
    @State private var numberStamps: Bool = true
    @State private var showSpecBadges: Bool = true
    @State private var includeConditionNotes: Bool = true
    @State private var includeReverse: Bool = false
    @State private var additionalText: String = ""
    @State private var includeAppAttribution: Bool = false

    @State private var processedEntries: [MultiStampShareEntry]
    @State private var isProcessingPhotos = false
    @State private var processingGeneration = 0

    @State private var previewImage: UIImage?
    @State private var shareActivityImage: ShareableImage?
    @State private var copiedImageFeedback = false
    @State private var copiedTextFeedback = false
    @State private var savedFeedback = false
    @State private var photoSaveError: String?

    init(entries: [MultiStampShareEntry]) {
        self.entries = entries
        _processedEntries = State(initialValue: entries)
        let displayedCount = min(entries.count, MultiStampShareImageRenderer.maxSupportedStamps)
        let countries = Array(Set(entries.prefix(displayedCount).map(\.identification.displayCountry).filter { !$0.isEmpty }))
        if countries.count == 1, let onlyCountry = countries.first {
            _lotTitle = State(initialValue: "\(onlyCountry) — \(displayedCount) Stamps")
        } else {
            _lotTitle = State(initialValue: String(localized: "\(displayedCount) Stamps"))
        }
    }

    private var hasAnyReverse: Bool {
        entries.prefix(MultiStampShareImageRenderer.maxSupportedStamps).contains { $0.reverseImage != nil }
    }

    private var currentConfig: MultiStampShareImageConfiguration {
        MultiStampShareImageConfiguration(
            lotTitle: lotTitle,
            lotPrice: lotPrice,
            layout: layout,
            theme: theme,
            numberStamps: numberStamps,
            showSpecBadges: showSpecBadges,
            includeConditionNotes: includeConditionNotes,
            includeReverse: includeReverse,
            additionalText: additionalText,
            includeAppAttribution: includeAppAttribution
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if entries.count > MultiStampShareImageRenderer.maxSupportedStamps {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(Color.stampBlue)
                            Text("Showing the first \(MultiStampShareImageRenderer.maxSupportedStamps) of \(entries.count) selected stamps to keep image quality sharp.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.stampBlue.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    // Live Rendered Preview & Primary Export Actions
                    VStack(spacing: 10) {
                        ZStack {
                            if let previewImage {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .frame(maxHeight: 420)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                    }
                                    .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                            }

                            if isProcessingPhotos {
                                ProgressView()
                                    .padding(12)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }

                        VStack(spacing: 10) {
                            Toggle(isOn: $pitchBlackBackground) {
                                Label("Pitch-Black Background", systemImage: "moon.fill")
                                    .font(.subheadline.weight(.medium))
                            }

                            Divider()

                            Toggle(isOn: $tightCrop) {
                                Label("Auto-Crop Tight", systemImage: "crop")
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        HStack(spacing: 10) {
                            Button {
                                copyImageToClipboard()
                            } label: {
                                Label(
                                    copiedImageFeedback ? "Copied!" : "Copy Infographic",
                                    systemImage: copiedImageFeedback ? "checkmark.circle.fill" : "doc.on.doc"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(copiedImageFeedback ? .green : .stampBlue)

                            Button {
                                shareActivityImage = ShareableImage(image: renderCurrentImage())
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
                    }

                    // Layout & Style
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Layout & Style")
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Layout")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker("Layout", selection: $layout) {
                                ForEach(MultiStampShareLayout.allCases) { option in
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

                        Toggle("Number Stamps (#1, #2…)", isOn: $numberStamps)
                            .font(.subheadline)
                        Toggle("Show Quick-Spec Badges", isOn: $showSpecBadges)
                            .font(.subheadline)
                        Toggle("Include Condition Notes", isOn: $includeConditionNotes)
                            .font(.subheadline)
                        if hasAnyReverse {
                            Toggle("Include Back Photos", isOn: $includeReverse)
                                .font(.subheadline)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Lot Title, Price & Additional Text
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Lot Details")
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Header Title (optional)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("e.g. Classic Stamp Lot", text: $lotTitle)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 10) {
                            Text("Lot Price (optional)")
                                .font(.subheadline)
                            Spacer()
                            TextField("e.g. $35.00", text: $lotPrice)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 130)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Additional Text")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("e.g. Claim by # · Combined shipping available", text: $additionalText, axis: .vertical)
                                .lineLimit(2...4)
                                .textFieldStyle(.roundedBorder)
                        }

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
            .navigationTitle("Stamp Infographic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $shareActivityImage) { item in
                StampShareActivitySheet(images: [item.image])
            }
            .alert("Could Not Save Photo", isPresented: Binding(
                get: { photoSaveError != nil },
                set: { if !$0 { photoSaveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(photoSaveError ?? "")
            }
            .onAppear { reprocessEntries() }
            .onChange(of: pitchBlackBackground) { _, _ in reprocessEntries() }
            .onChange(of: tightCrop) { _, _ in reprocessEntries() }
            .onChange(of: lotTitle) { _, _ in refreshPreview() }
            .onChange(of: lotPrice) { _, _ in refreshPreview() }
            .onChange(of: layout) { _, _ in refreshPreview() }
            .onChange(of: theme) { _, _ in refreshPreview() }
            .onChange(of: numberStamps) { _, _ in refreshPreview() }
            .onChange(of: showSpecBadges) { _, _ in refreshPreview() }
            .onChange(of: includeConditionNotes) { _, _ in refreshPreview() }
            .onChange(of: includeReverse) { _, _ in refreshPreview() }
            .onChange(of: additionalText) { _, _ in refreshPreview() }
            .onChange(of: includeAppAttribution) { _, _ in refreshPreview() }
        }
    }

    private func reprocessEntries() {
        processingGeneration += 1
        let gen = processingGeneration
        let rawEntries = Array(entries.prefix(MultiStampShareImageRenderer.maxSupportedStamps))
        let wantCrop = tightCrop
        let wantBlack = pitchBlackBackground

        if !wantCrop && !wantBlack {
            processedEntries = rawEntries
            isProcessingPhotos = false
            refreshPreview()
            return
        }

        isProcessingPhotos = true
        Task.detached(priority: .userInitiated) {
            let cleaned = rawEntries.map { entry in
                MultiStampShareEntry(
                    id: entry.id,
                    identification: entry.identification,
                    obverseImage: StampImageEditor.prepareForInfographic(
                        entry.obverseImage,
                        tightCrop: wantCrop,
                        pitchBlackBackground: wantBlack
                    ),
                    reverseImage: entry.reverseImage.map {
                        StampImageEditor.prepareForInfographic(
                            $0,
                            tightCrop: wantCrop,
                            pitchBlackBackground: wantBlack
                        )
                    }
                )
            }
            await MainActor.run {
                guard gen == processingGeneration else { return }
                processedEntries = cleaned
                isProcessingPhotos = false
                refreshPreview()
            }
        }
    }

    private func renderCurrentImage() -> UIImage {
        MultiStampShareImageRenderer.render(entries: processedEntries, configuration: currentConfig)
    }

    private func refreshPreview() {
        previewImage = renderCurrentImage()
    }

    private func copyImageToClipboard() {
        UIPasteboard.general.image = renderCurrentImage()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        copiedImageFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedImageFeedback = false }
    }

    private func copyListingTextToClipboard() {
        var lines: [String] = []
        let header = lotTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let price = lotPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !header.isEmpty && !price.isEmpty {
            lines.append("\(header) — \(price)")
        } else if !header.isEmpty {
            lines.append(header)
        } else if !price.isEmpty {
            lines.append(price)
        }

        let items = Array(entries.prefix(MultiStampShareImageRenderer.maxSupportedStamps))
        for (idx, entry) in items.enumerated() {
            lines.append("")
            let prefix = numberStamps ? "#\(idx + 1) " : "• "
            let cat = entry.catalogLabel.isEmpty ? "" : " (\(entry.catalogLabel))"
            lines.append("\(prefix)\(entry.identification.displayTitle)\(cat)")
            if !entry.metadataSubtitle.isEmpty {
                lines.append(entry.metadataSubtitle)
            }
            if showSpecBadges && !entry.specBadges.isEmpty {
                lines.append(entry.specBadges.joined(separator: " | "))
            }
            if includeConditionNotes && !entry.conditionNotesText.isEmpty {
                lines.append(entry.conditionNotesText)
            }
        }

        let extra = additionalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            lines.append("")
            lines.append(extra)
        }

        lines.append("")
        lines.append("#philately #stamps #stampcollecting #stamplot")

        UIPasteboard.general.string = lines.joined(separator: "\n")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        copiedTextFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedTextFeedback = false }
    }

    private func saveImageToPhotos() {
        let img = renderCurrentImage()
        let saver = StampPhotoAlbumSaver { error in
            if let error {
                photoSaveError = error.localizedDescription
            } else {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                savedFeedback = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { savedFeedback = false }
            }
        }
        saver.save(img)
    }

    private struct ShareableImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }
}
