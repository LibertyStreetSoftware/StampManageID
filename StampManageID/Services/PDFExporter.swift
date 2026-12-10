import Foundation
import UIKit

private func pdfLocalized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

private func pdfLocalized(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: pdfLocalized(key), locale: Locale.current, arguments: arguments)
}

enum PDFExporter {
    static func export(
        identification: StampIdentification,
        obverse: UIImage?,
        reverse: UIImage?,
        recordGUID: String = "",
        createdAt: String = "",
        updatedAt: String = ""
    ) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-ID-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        try renderer.writePDF(to: output) { context in
            context.beginPage()
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 18),
                .foregroundColor: UIColor.black
            ]
            let bodyAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor.darkGray
            ]
            let labelAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11),
                .foregroundColor: UIColor.black
            ]
            let footerAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8),
                .foregroundColor: UIColor.systemGray
            ]

            func drawFooter() {
                "stampmanageidentifier.app".draw(
                    in: CGRect(x: pageBounds.width - 180, y: pageBounds.height - 28, width: 144, height: 12),
                    withAttributes: footerAttributes
                )
            }

            drawFooter()
            identification.displayTitle.draw(in: CGRect(x: 36, y: 32, width: pageBounds.width - 72, height: 44), withAttributes: titleAttributes)

            var y: CGFloat = 86
            if let obverse {
                obverse.draw(in: CGRect(x: 36, y: y, width: 180, height: 180))
            }
            if let reverse {
                reverse.draw(in: CGRect(x: 240, y: y, width: 180, height: 180))
            }
            y += 210

            for field in identification.fieldRows {
                if y > 744 {
                    context.beginPage()
                    drawFooter()
                    y = 36
                }
                pdfLocalized(field.label).draw(in: CGRect(x: 36, y: y, width: 150, height: 18), withAttributes: labelAttributes)
                field.value.draw(in: CGRect(x: 190, y: y, width: 380, height: 32), withAttributes: bodyAttributes)
                y += max(20, field.value.height(constrainedTo: 380, attributes: bodyAttributes) + 8)
            }

            let topics = identification.localizedTopics.joined(separator: ", ")
            if !topics.isEmpty {
                if y > 724 {
                    context.beginPage()
                    y = 36
                }
                pdfLocalized("Topics").draw(in: CGRect(x: 36, y: y, width: 150, height: 18), withAttributes: labelAttributes)
                topics.draw(in: CGRect(x: 190, y: y, width: 380, height: 18), withAttributes: bodyAttributes)
                y += 20
            }

            let metadataRows = [
                (pdfLocalized("Stamp ID"), recordGUID),
                (pdfLocalized("Date Created"), formattedTimestamp(createdAt)),
                (pdfLocalized("Date Modified"), formattedTimestamp(updatedAt))
            ].filter { !$0.1.isEmpty }

            if !metadataRows.isEmpty {
                if y > 700 {
                    context.beginPage()
                    y = 36
                }

                y += 8
                UIColor.systemGray3.setStroke()
                let separator = UIBezierPath()
                separator.move(to: CGPoint(x: 36, y: y))
                separator.addLine(to: CGPoint(x: pageBounds.width - 36, y: y))
                separator.lineWidth = 0.75
                separator.stroke()
                y += 14

                for row in metadataRows {
                    row.0.draw(in: CGRect(x: 36, y: y, width: 150, height: 18), withAttributes: labelAttributes)
                    row.1.draw(in: CGRect(x: 190, y: y, width: 380, height: 18), withAttributes: bodyAttributes)
                    y += 20
                }
            }
        }

        return output
    }

    static func exportCountryCategoryReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Country-Category-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let countryAttributes = PDFTextAttributes.country
        let categoryAttributes = PDFTextAttributes.category
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = countryCategoryGroups(from: records)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamps by Country and Category").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.isEmpty {
                pdfLocalized("No stamps found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for countryGroup in groups {
                ensureSpace(46)
                countryGroup.country.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.58, height: 24),
                    withAttributes: countryAttributes
                )
                countryGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.58, y: y + 3, width: contentWidth * 0.42, height: 18),
                    withAttributes: subtotalAttributes.rightAligned
                )
                y += 30

                for categoryGroup in countryGroup.categories {
                    ensureSpace(38)
                    categoryGroup.category.draw(
                        in: CGRect(x: margins.left + 12, y: y, width: contentWidth * 0.58, height: 20),
                        withAttributes: categoryAttributes
                    )
                    categoryGroup.summaryText.draw(
                        in: CGRect(x: margins.left + contentWidth * 0.58, y: y + 2, width: contentWidth * 0.42, height: 16),
                        withAttributes: subtotalAttributes.rightAligned
                    )
                    y += 24

                    for record in categoryGroup.records {
                        ensureSpace(88)
                        drawRecordRow(
                            record,
                            x: margins.left + 12,
                            y: y,
                            width: contentWidth - 12,
                            titleAttributes: rowTitleAttributes,
                            bodyAttributes: rowBodyAttributes,
                            detailAttributes: rowDetailAttributes
                        )
                        y += 84
                    }

                    y += 8
                }

                y += 8
            }
        }

        return output
    }

    static func exportTopicReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Topic-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let topicAttributes = PDFTextAttributes.country
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = topicGroups(from: records)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamps by Topic").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.isEmpty {
                pdfLocalized("No stamps found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for topicGroup in groups {
                ensureSpace(46)
                topicGroup.topic.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.66, height: 24),
                    withAttributes: topicAttributes
                )
                topicGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.66, y: y + 3, width: contentWidth * 0.34, height: 18),
                    withAttributes: subtotalAttributes.rightAligned
                )
                y += 30

                for record in topicGroup.records {
                    ensureSpace(88)
                    drawRecordRow(
                        record,
                        x: margins.left + 12,
                        y: y,
                        width: contentWidth - 12,
                        titleAttributes: rowTitleAttributes,
                        bodyAttributes: rowBodyAttributes,
                        detailAttributes: rowDetailAttributes
                    )
                    y += 84
                }

                y += 16
            }
        }

        return output
    }

    static func exportEraReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Era-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let eraAttributes = PDFTextAttributes.country
        let rangeAttributes = PDFTextAttributes.category
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let descriptionAttributes = PDFTextAttributes.wrappingDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = eraGroups(from: records)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamps by Era").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.allSatisfy(\.records.isEmpty) {
                pdfLocalized("No stamps found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for eraGroup in groups where !eraGroup.records.isEmpty {
                let lineHeight = UIFont.systemFont(ofSize: 9).lineHeight
                let descriptionHeight = min(
                    eraGroup.reason.height(constrainedTo: contentWidth, attributes: descriptionAttributes),
                    lineHeight * 2
                )
                ensureSpace(62 + descriptionHeight)
                eraGroup.title.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.58, height: 24),
                    withAttributes: eraAttributes
                )
                eraGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.58, y: y + 3, width: contentWidth * 0.42, height: 18),
                    withAttributes: subtotalAttributes.rightAligned
                )
                y += 22

                eraGroup.rangeText.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 18),
                    withAttributes: rangeAttributes
                )
                y += 18

                eraGroup.reason.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: descriptionHeight + 4),
                    withAttributes: descriptionAttributes
                )
                y += descriptionHeight + 14

                for record in eraGroup.records {
                    ensureSpace(88)
                    drawRecordRow(
                        record,
                        x: margins.left + 12,
                        y: y,
                        width: contentWidth - 12,
                        titleAttributes: rowTitleAttributes,
                        bodyAttributes: rowBodyAttributes,
                        detailAttributes: rowDetailAttributes
                    )
                    y += 84
                }

                y += 16
            }
        }

        return output
    }

    static func exportDecadeReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Decade-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let decadeAttributes = PDFTextAttributes.country
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = decadeGroups(from: records)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamps by Decade").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.isEmpty {
                pdfLocalized("No stamps with parseable issue years from 1840 onward were found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for decadeGroup in groups {
                ensureSpace(46)
                decadeGroup.title.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.58, height: 24),
                    withAttributes: decadeAttributes
                )
                decadeGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.58, y: y + 3, width: contentWidth * 0.42, height: 18),
                    withAttributes: subtotalAttributes.rightAligned
                )
                y += 30

                for record in decadeGroup.records {
                    ensureSpace(88)
                    drawRecordRow(
                        record,
                        x: margins.left + 12,
                        y: y,
                        width: contentWidth - 12,
                        titleAttributes: rowTitleAttributes,
                        bodyAttributes: rowBodyAttributes,
                        detailAttributes: rowDetailAttributes
                    )
                    y += 84
                }

                y += 16
            }
        }

        return output
    }

    static func exportMostValuableStampsReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Most-Valuable-25-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let sortedRecords = records
            .sorted { lhs, rhs in
                let lhsValue = PDFReportValue.highDecimalValue(from: lhs.identification.estimatedValue)
                let rhsValue = PDFReportValue.highDecimalValue(from: rhs.identification.estimatedValue)
                if lhsValue == rhsValue {
                    return lhs.identification.displayTitle.localizedCaseInsensitiveCompare(rhs.identification.displayTitle) == .orderedAscending
                }
                return lhsValue > rhsValue
            }
            .prefix(25)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Most Valuable 25 Stamps").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if sortedRecords.isEmpty {
                pdfLocalized("No stamps found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for (index, record) in sortedRecords.enumerated() {
                ensureSpace(88)
                "#\(index + 1)".draw(
                    in: CGRect(x: margins.left, y: y + 2, width: 28, height: 16),
                    withAttributes: rowDetailAttributes
                )
                drawRecordRow(
                    record,
                    x: margins.left + 34,
                    y: y,
                    width: contentWidth - 34,
                    titleAttributes: rowTitleAttributes,
                    bodyAttributes: rowBodyAttributes,
                    detailAttributes: rowDetailAttributes
                )
                y += 84
            }
        }

        return output
    }

    static func exportStampValueBreakdownReport(records: [StampRecord]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Value-Breakdown-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let groupAttributes = PDFTextAttributes.country
        let subtotalAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = valueBreakdownGroups(from: records)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamp Value Breakdown").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: subtotalAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.allSatisfy(\.records.isEmpty) {
                pdfLocalized("No stamps found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for valueGroup in groups where !valueGroup.records.isEmpty {
                ensureSpace(46)
                valueGroup.title.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.66, height: 24),
                    withAttributes: groupAttributes
                )
                valueGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.66, y: y + 3, width: contentWidth * 0.34, height: 18),
                    withAttributes: subtotalAttributes.rightAligned
                )
                y += 30

                for record in valueGroup.records {
                    ensureSpace(88)
                    drawRecordRow(
                        record,
                        x: margins.left + 12,
                        y: y,
                        width: contentWidth - 12,
                        titleAttributes: rowTitleAttributes,
                        bodyAttributes: rowBodyAttributes,
                        detailAttributes: rowDetailAttributes
                    )
                    y += 84
                }

                y += 16
            }
        }

        return output
    }

    static func exportAlbumReport(records: [StampRecord], albums: [StampAlbum]) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margins = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let contentWidth = pageBounds.width - margins.left - margins.right
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Album-Report-\(UUID().uuidString)")
            .appendingPathExtension("pdf")

        let titleAttributes = PDFTextAttributes.title
        let albumAttributes = PDFTextAttributes.country
        let pageAttributes = PDFTextAttributes.category
        let rowGroupAttributes = PDFTextAttributes.subtotal
        let rowTitleAttributes = PDFTextAttributes.rowTitle
        let rowBodyAttributes = PDFTextAttributes.rowBody
        let rowDetailAttributes = PDFTextAttributes.rowDetail
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let groups = albumGroups(from: records, albums: albums)

        try renderer.writePDF(to: output) { context in
            var y = margins.top
            var pageNumber = 0

            func beginPage() {
                context.beginPage()
                pageNumber += 1
                y = margins.top
                pdfLocalized("Stamps by Album").draw(
                    at: CGPoint(x: margins.left, y: y),
                    withAttributes: titleAttributes
                )

                let generated = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))
                generated.draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowDetailAttributes
                )

                pdfLocalized("Page %lld", Int64(pageNumber)).draw(
                    in: CGRect(x: margins.left, y: y + 28, width: contentWidth, height: 16),
                    withAttributes: rowGroupAttributes.rightAligned
                )

                y += 58
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageBounds.height - margins.bottom {
                    beginPage()
                }
            }

            beginPage()

            if groups.isEmpty {
                pdfLocalized("No stamps assigned to an album were found.").draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth, height: 24),
                    withAttributes: rowBodyAttributes
                )
                return
            }

            for albumGroup in groups {
                ensureSpace(48)
                albumGroup.title.draw(
                    in: CGRect(x: margins.left, y: y, width: contentWidth * 0.68, height: 24),
                    withAttributes: albumAttributes
                )
                albumGroup.summaryText.draw(
                    in: CGRect(x: margins.left + contentWidth * 0.68, y: y + 3, width: contentWidth * 0.32, height: 18),
                    withAttributes: rowGroupAttributes.rightAligned
                )
                y += 30

                for pageGroup in albumGroup.pages {
                    ensureSpace(36)
                    pageGroup.title.draw(
                        in: CGRect(x: margins.left + 12, y: y, width: contentWidth - 12, height: 18),
                        withAttributes: pageAttributes
                    )
                    y += 22

                    for rowGroup in pageGroup.rows {
                        ensureSpace(30)
                        rowGroup.title.draw(
                            in: CGRect(x: margins.left + 24, y: y, width: contentWidth - 24, height: 16),
                            withAttributes: rowGroupAttributes
                        )
                        y += 18

                        for record in rowGroup.records {
                            ensureSpace(88)
                            pdfLocalized("Col %lld", Int64(record.xColumn)).draw(
                                in: CGRect(x: margins.left + 24, y: y + 2, width: 46, height: 16),
                                withAttributes: rowDetailAttributes
                            )
                            drawRecordRow(
                                record,
                                x: margins.left + 76,
                                y: y,
                                width: contentWidth - 76,
                                titleAttributes: rowTitleAttributes,
                                bodyAttributes: rowBodyAttributes,
                                detailAttributes: rowDetailAttributes
                            )
                            y += 84
                        }

                        y += 6
                    }

                    y += 8
                }

                y += 12
            }
        }

        return output
    }

    private static func formattedTimestamp(_ timestamp: String) -> String {
        guard !timestamp.isEmpty else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let date = formatter.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
        guard let date else { return timestamp }

        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private static func drawRecordRow(
        _ record: StampRecord,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        titleAttributes: [NSAttributedString.Key: Any],
        bodyAttributes: [NSAttributedString.Key: Any],
        detailAttributes: [NSAttributedString.Key: Any]
    ) {
        let thumbnailRect = CGRect(x: x, y: y, width: 72, height: 72)
        UIColor.systemGray5.setFill()
        UIBezierPath(roundedRect: thumbnailRect, cornerRadius: 6).fill()

        if let image = ImageStorage.load(path: record.obverseImagePath) {
            image.drawAspectFit(in: thumbnailRect.insetBy(dx: 3, dy: 3))
        }

        let textX = x + 84
        let textWidth = width - 84
        record.identification.pdfReportTitle.draw(
            in: CGRect(x: textX, y: y, width: textWidth, height: 15),
            withAttributes: titleAttributes
        )
        record.identification.pdfReportSubtitle.draw(
            in: CGRect(x: textX, y: y + 16, width: textWidth, height: 14),
            withAttributes: bodyAttributes
        )
        record.identification.pdfReportDetail.draw(
            in: CGRect(x: textX, y: y + 31, width: textWidth, height: 14),
            withAttributes: detailAttributes
        )
        record.identification.pdfReportGradingDetail.draw(
            in: CGRect(x: textX, y: y + 46, width: textWidth, height: 14),
            withAttributes: detailAttributes
        )
        record.identification.pdfReportNotes.draw(
            in: CGRect(x: textX, y: y + 61, width: textWidth, height: 14),
            withAttributes: detailAttributes
        )
    }

    private static func countryCategoryGroups(from records: [StampRecord]) -> [PDFCountryGroup] {
        let recordsByCountry = Dictionary(grouping: records) { record in
            let country = record.identification.country.trimmingCharacters(in: .whitespacesAndNewlines)
            return country.isEmpty ? pdfLocalized("Unknown Country") : country
        }

        return recordsByCountry.keys.sorted().map { country in
            PDFCountryGroup(country: country, records: recordsByCountry[country] ?? [])
        }
    }

    private static func topicGroups(from records: [StampRecord]) -> [PDFTopicGroup] {
        var recordsByTopic: [String: [StampRecord]] = [:]

        for record in records {
            let topics = Set(record.identification.topics.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })

            if topics.isEmpty {
                recordsByTopic[pdfLocalized("No Topic"), default: []].append(record)
            } else {
                for topic in topics {
                    recordsByTopic[topic, default: []].append(record)
                }
            }
        }

        return recordsByTopic.keys.sorted().map { topic in
            PDFTopicGroup(topic: localizedTopicName(topic), records: recordsByTopic[topic] ?? [])
        }
    }

    private static func valueBreakdownGroups(from records: [StampRecord]) -> [PDFValueBreakdownGroup] {
        var groups = PDFValueBreakdownGroup.defaultGroups

        for record in records {
            let valueText = record.identification.estimatedValue
            let value = PDFReportValue.decimalValue(from: valueText)
            let isFaceValue = valueText.localizedCaseInsensitiveContains("face")
            guard let index = groups.firstIndex(where: { $0.contains(value: value, isFaceValue: isFaceValue) }) else {
                continue
            }
            groups[index].records.append(record)
        }

        for index in groups.indices {
            groups[index].records.sort { lhs, rhs in
                lhs.identification.pdfReportTitle.localizedCaseInsensitiveCompare(rhs.identification.pdfReportTitle) == .orderedAscending
            }
        }

        return groups
    }

    private static func eraGroups(from records: [StampRecord]) -> [PDFEraGroup] {
        var groups = PDFEraGroup.defaultGroups
        var unknownRecords: [StampRecord] = []

        for record in records {
            guard let year = issuedYear(from: record.identification.year),
                  let index = groups.firstIndex(where: { $0.contains(year: year) }) else {
                unknownRecords.append(record)
                continue
            }
            groups[index].records.append(record)
        }

        for index in groups.indices {
            groups[index].records.sort(by: eraRecordSort)
        }

        if !unknownRecords.isEmpty {
            groups.append(PDFEraGroup.unknown(records: unknownRecords.sorted(by: eraRecordSort)))
        }

        return groups
    }

    private static func decadeGroups(from records: [StampRecord]) -> [PDFDecadeGroup] {
        var recordsByDecade: [Int: [StampRecord]] = [:]

        for record in records {
            guard let year = issuedYear(from: record.identification.year), year >= 1840 else {
                continue
            }
            let decade = (year / 10) * 10
            recordsByDecade[decade, default: []].append(record)
        }

        return recordsByDecade.keys.sorted().map { decade in
            PDFDecadeGroup(decade: decade, records: recordsByDecade[decade] ?? [])
        }
    }

    private static func albumGroups(from records: [StampRecord], albums: [StampAlbum]) -> [PDFAlbumGroup] {
        let albumsByID = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, $0) })
        let albumRecords = records.filter { !$0.albumID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let recordsByAlbum = Dictionary(grouping: albumRecords, by: \.albumID)

        return recordsByAlbum.keys.sorted { lhs, rhs in
            let lhsTitle = albumsByID[lhs]?.displayTitle ?? lhs
            let rhsTitle = albumsByID[rhs]?.displayTitle ?? rhs
            return lhsTitle.localizedCaseInsensitiveCompare(rhsTitle) == .orderedAscending
        }.map { albumID in
            PDFAlbumGroup(
                albumID: albumID,
                albumTitle: albumsByID[albumID]?.displayTitle ?? pdfLocalized("Unknown Album"),
                records: recordsByAlbum[albumID] ?? []
            )
        }
    }

    private static func issuedYear(from text: String) -> Int? {
        let yearCandidates = text
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { $0.count >= 4 }

        for candidate in yearCandidates {
            let prefix = String(candidate.prefix(4))
            guard let year = Int(prefix), (1840...2100).contains(year) else {
                continue
            }
            return year
        }

        return nil
    }

    fileprivate static func eraRecordSort(_ lhs: StampRecord, _ rhs: StampRecord) -> Bool {
        let lhsYear = issuedYear(from: lhs.identification.year) ?? Int.max
        let rhsYear = issuedYear(from: rhs.identification.year) ?? Int.max
        if lhsYear != rhsYear {
            return lhsYear < rhsYear
        }
        return lhs.identification.pdfReportTitle.localizedCaseInsensitiveCompare(rhs.identification.pdfReportTitle) == .orderedAscending
    }

    static func exportCenteringReport(
        annotatedImage: UIImage,
        measurement: StampCenteringAnalyzer.Measurement,
        stampTitle: String = "",
        catalogNumber: String = "",
        collectorNotes: String = "",
        annotationOptions: StampCenteringAnalyzer.AnnotationOptions = .init()
    ) throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 34
        let contentWidth = pageBounds.width - margin * 2
        let certificateToken = String(UUID().uuidString.prefix(6)).uppercased()
        let dayStamp: String = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd"
            return f.string(from: Date())
        }()
        let certificateID = "SM-CTR-\(dayStamp)-\(certificateToken)"
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("StampManage-Centering-Certificate-\(certificateToken)")
            .appendingPathExtension("pdf")

        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)

        let effectiveScore = measurement.finalNumericScore
        let gradeColor: UIColor = {
            switch effectiveScore {
            case 95...: return UIColor(red: 0.10, green: 0.56, blue: 0.34, alpha: 1)
            case 85..<95: return UIColor(red: 0.08, green: 0.50, blue: 0.54, alpha: 1)
            case 75..<85: return UIColor(red: 0.14, green: 0.42, blue: 0.68, alpha: 1)
            case 70..<75: return UIColor(red: 0.78, green: 0.48, blue: 0.10, alpha: 1)
            default: return UIColor(red: 0.72, green: 0.22, blue: 0.20, alpha: 1)
            }
        }()

        func formattedMarginText(_ px: CGFloat, share: Double, mm: Double?) -> String {
            if let mm {
                return String(format: "%.2f mm (%.1f%%)", mm, share)
            }
            return String(format: "%d px (%.1f%%)", Int(px.rounded()), share)
        }

        try renderer.writePDF(to: output) { context in
            func drawCertificateFrameAndFooter() {
                // Formal double-line philatelic certificate border
                let outerFrame = pageBounds.insetBy(dx: 16, dy: 16)
                let innerFrame = pageBounds.insetBy(dx: 20, dy: 20)
                UIColor(red: 0.09, green: 0.15, blue: 0.22, alpha: 0.85).setStroke()
                let outerPath = UIBezierPath(roundedRect: outerFrame, cornerRadius: 8)
                outerPath.lineWidth = 1.4
                outerPath.stroke()

                UIColor(red: 0.18, green: 0.48, blue: 0.52, alpha: 0.45).setStroke()
                let innerPath = UIBezierPath(roundedRect: innerFrame, cornerRadius: 6)
                innerPath.lineWidth = 0.6
                innerPath.stroke()

                // Compact PSE reference strip + disclaimer
                let pseLegend = "PSE Scale: 100 Gem · 98 Sup · 95 XF-Sup · 90 XF · 85 VF-XF · 80 VF · 75 F-VF · 70 F · 60 VG-F · 50 Avg"
                let centerStyle = NSMutableParagraphStyle()
                centerStyle.alignment = .center
                pseLegend.draw(
                    in: CGRect(x: margin, y: pageBounds.height - 54, width: contentWidth, height: 11),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 7.5, weight: .semibold),
                        .foregroundColor: UIColor(red: 0.20, green: 0.30, blue: 0.38, alpha: 1),
                        .paragraphStyle: centerStyle
                    ]
                )

                let disclaimer = pdfLocalized("Optical centering assessment based on philatelic PSE-style margin balance standards. Soundness, gum, and faults are evaluated separately.")
                disclaimer.draw(
                    in: CGRect(x: margin, y: pageBounds.height - 41, width: contentWidth - 130, height: 18),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 7.0),
                        .foregroundColor: UIColor.systemGray
                    ]
                )

                let rightStyle = NSMutableParagraphStyle()
                rightStyle.alignment = .right
                "stampmanageidentifier.app".draw(
                    in: CGRect(x: pageBounds.width - margin - 130, y: pageBounds.height - 37, width: 130, height: 12),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 7.5, weight: .semibold),
                        .foregroundColor: UIColor.systemGray,
                        .paragraphStyle: rightStyle
                    ]
                )
            }

            context.beginPage()
            drawCertificateFrameAndFooter()

            var y: CGFloat = margin

            // 1. Bold Overall Grade Certificate Banner
            let bannerRect = CGRect(x: margin, y: y, width: contentWidth, height: 86)
            UIColor(red: 0.08, green: 0.14, blue: 0.21, alpha: 1).setFill()
            UIBezierPath(roundedRect: bannerRect, cornerRadius: 10).fill()

            let eyebrowText = "\(pdfLocalized("STAMP CENTERING CERTIFICATE").uppercased())   •   \(certificateID)"
            eyebrowText.draw(
                in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 10, width: contentWidth - 118, height: 13),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8.5, weight: .bold),
                    .foregroundColor: UIColor(red: 0.45, green: 0.85, blue: 0.82, alpha: 1),
                    .kern: 0.8
                ]
            )

            let overallHeadline = "\(pdfLocalized("Overall Grade")): \(measurement.overallGradeCode)"
            overallHeadline.draw(
                in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 26, width: contentWidth - 118, height: 29),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 21, weight: .heavy),
                    .foregroundColor: UIColor.white
                ]
            )

            let sublineText: String = {
                if let finalGrade = measurement.finalGrade {
                    if measurement.profile.totalFaultDeduction > 0, let rawGrade = measurement.grade {
                        return "\(finalGrade.fullName)  •  \(pdfLocalized("Centering")): \(rawGrade.shortCode) (-\(measurement.profile.totalFaultDeduction) pts)"
                    }
                    return finalGrade.fullName
                }
                return "\(measurement.leftPercent)/\(measurement.rightPercent) L/R • \(measurement.topPercent)/\(measurement.bottomPercent) T/B"
            }()
            sublineText.draw(
                in: CGRect(x: bannerRect.minX + 16, y: bannerRect.minY + 58, width: contentWidth - 118, height: 16),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.84)
                ]
            )

            // Formal Numeric PSE Seal on right of banner
            let badgeRect = CGRect(x: bannerRect.maxX - 90, y: bannerRect.minY + 13, width: 74, height: 60)
            gradeColor.setFill()
            UIBezierPath(roundedRect: badgeRect, cornerRadius: 10).fill()
            UIColor.white.withAlphaComponent(0.35).setStroke()
            let sealBorder = UIBezierPath(roundedRect: badgeRect.insetBy(dx: 2, dy: 2), cornerRadius: 8)
            sealBorder.lineWidth = 1
            sealBorder.stroke()

            let centerStyle = NSMutableParagraphStyle()
            centerStyle.alignment = .center
            let jumboTag = (measurement.isJumboCandidate && measurement.profile.totalFaultDeduction == 0) ? "J" : ""
            "\(effectiveScore)\(jumboTag)".draw(
                in: CGRect(x: badgeRect.minX, y: badgeRect.minY + 8, width: badgeRect.width, height: 28),
                withAttributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .black),
                    .foregroundColor: UIColor.white,
                    .paragraphStyle: centerStyle
                ]
            )
            "/ 100".draw(
                in: CGRect(x: badgeRect.minX, y: badgeRect.minY + 38, width: badgeRect.width, height: 14),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.88),
                    .paragraphStyle: centerStyle
                ]
            )

            y += bannerRect.height + 9

            // 2. Stamp Identity / Metadata Strip (2 clean lines so nothing ever truncates)
            let trimmedTitle = stampTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedCatalog = catalogNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            let rightStyle = NSMutableParagraphStyle()
            rightStyle.alignment = .right
            let dateLine = pdfLocalized("Generated %@", Date().formatted(date: .abbreviated, time: .shortened))

            if !trimmedTitle.isEmpty {
                trimmedTitle.draw(
                    in: CGRect(x: margin, y: y, width: contentWidth * 0.68, height: 15),
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 10.5),
                        .foregroundColor: UIColor(white: 0.10, alpha: 1)
                    ]
                )
                dateLine.draw(
                    in: CGRect(x: margin + contentWidth * 0.68, y: y + 1, width: contentWidth * 0.32, height: 14),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 8.5),
                        .foregroundColor: UIColor.darkGray,
                        .paragraphStyle: rightStyle
                    ]
                )
                y += 15
            }

            let detailParts = [
                trimmedCatalog.isEmpty ? "" : "\(pdfLocalized("Catalog #")): \(trimmedCatalog)",
                measurement.profile.format.localizedTitle,
                measurement.profile.gumStatus == .unspecified ? "" : measurement.profile.gumStatus.localizedTitle
            ].filter { !$0.isEmpty }
            let detailLine = detailParts.joined(separator: "  •  ")
            detailLine.draw(
                in: CGRect(x: margin, y: y, width: trimmedTitle.isEmpty ? contentWidth * 0.68 : contentWidth, height: 14),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 8.8, weight: .medium),
                    .foregroundColor: UIColor.darkGray
                ]
            )
            if trimmedTitle.isEmpty {
                dateLine.draw(
                    in: CGRect(x: margin + contentWidth * 0.68, y: y, width: contentWidth * 0.32, height: 14),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 8.5),
                        .foregroundColor: UIColor.darkGray,
                        .paragraphStyle: rightStyle
                    ]
                )
            }
            y += 18

            // 3. Annotated Stamp Presentation Frame (JPEG-backed for compact, sharp PDF embedding)
            let imageCardRect = CGRect(x: margin, y: y, width: contentWidth, height: 222)
            UIColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1).setFill()
            UIBezierPath(roundedRect: imageCardRect, cornerRadius: 10).fill()
            let pdfImage: UIImage
            if let jpegData = annotatedImage.jpegData(compressionQuality: 0.90),
               let compressed = UIImage(data: jpegData) {
                pdfImage = compressed
            } else {
                pdfImage = annotatedImage
            }
            pdfImage.drawAspectFit(in: imageCardRect.insetBy(dx: 12, dy: 10))
            y += imageCardRect.height + 5

            // Overlay Legend
            var legendParts: [String] = []
            if annotationOptions.showBoundaries {
                legendParts.append(pdfLocalized("Cyan: Stamp Outline"))
                legendParts.append(pdfLocalized("Yellow: Design Boundary"))
            }
            if annotationOptions.showMarginCallouts {
                legendParts.append(pdfLocalized("Teal: Margin % Callouts"))
            }
            if annotationOptions.showCenterCrosshairs {
                legendParts.append(pdfLocalized("Crosshairs: Stamp vs. Design Center"))
            }
            if annotationOptions.showAlignmentGrid {
                legendParts.append(pdfLocalized("Grid: Alignment Reference"))
            }
            if !legendParts.isEmpty {
                legendParts.joined(separator: "  •  ").draw(
                    in: CGRect(x: margin, y: y, width: contentWidth, height: 13),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 8.0, weight: .medium),
                        .foregroundColor: UIColor.darkGray,
                        .paragraphStyle: centerStyle
                    ]
                )
                y += 16
            } else {
                y += 5
            }

            // 4. Visual PSE Numeric Centering Scale Bar (50 to 100)
            let scaleCardRect = CGRect(x: margin, y: y, width: contentWidth, height: 48)
            UIColor(white: 0.96, alpha: 1).setFill()
            UIBezierPath(roundedRect: scaleCardRect, cornerRadius: 8).fill()

            let barX = scaleCardRect.minX + 16
            let barW = scaleCardRect.width - 32
            let barY = scaleCardRect.minY + 15
            UIColor(white: 0.85, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: barX, y: barY, width: barW, height: 8), cornerRadius: 4).fill()

            let finalFraction = CGFloat(min(max(Double(effectiveScore - 50) / 50.0, 0), 1))
            gradeColor.setFill()
            UIBezierPath(roundedRect: CGRect(x: barX, y: barY, width: max(8, barW * finalFraction), height: 8), cornerRadius: 4).fill()

            // If faults lowered the score, also draw a subtle hollow ring at the raw optical centering score
            if measurement.profile.totalFaultDeduction > 0, let rawGrade = measurement.grade {
                let rawFrac = CGFloat(min(max(Double(rawGrade.numericScore - 50) / 50.0, 0), 1))
                let rawMarkerRect = CGRect(x: barX + barW * rawFrac - 5, y: barY - 1, width: 10, height: 10)
                UIColor.darkGray.setStroke()
                let rawRing = UIBezierPath(ovalIn: rawMarkerRect)
                rawRing.lineWidth = 1.6
                rawRing.stroke()
            }

            let markerRect = CGRect(x: barX + barW * finalFraction - 6, y: barY - 2, width: 12, height: 12)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: markerRect).fill()
            gradeColor.setStroke()
            let markerStroke = UIBezierPath(ovalIn: markerRect)
            markerStroke.lineWidth = 2.5
            markerStroke.stroke()

            let scaleTicks: [(Int, String)] = [(50, "50 Avg"), (60, "60 VG-F"), (70, "70 F"), (80, "80 VF"), (90, "90 XF"), (100, "100 Gem")]
            for (score, label) in scaleTicks {
                let frac = CGFloat(score - 50) / 50.0
                let tickX = barX + barW * frac
                let style = NSMutableParagraphStyle()
                style.alignment = score == 50 ? .left : (score == 100 ? .right : .center)
                let labelWidth: CGFloat = 50
                let labelX: CGFloat = score == 50 ? tickX : (score == 100 ? tickX - labelWidth : tickX - labelWidth / 2)
                label.draw(
                    in: CGRect(x: labelX, y: barY + 12, width: labelWidth, height: 11),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 7.5, weight: .semibold),
                        .foregroundColor: UIColor.darkGray,
                        .paragraphStyle: style
                    ]
                )
            }
            y += scaleCardRect.height + 10

            // 5. Two-Column Comprehensive Grading & Margin Metrics Grid
            let colGap: CGFloat = 12
            let colWidth = (contentWidth - colGap) / 2
            let cardHeight: CGFloat = 152
            let leftCardRect = CGRect(x: margin, y: y, width: colWidth, height: cardHeight)
            let rightCardRect = CGRect(x: margin + colWidth + colGap, y: y, width: colWidth, height: cardHeight)

            func drawMetricsCard(in rect: CGRect, title: String, rows: [(String, String)]) {
                UIColor(white: 0.96, alpha: 1).setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: 8).fill()

                title.draw(
                    in: CGRect(x: rect.minX + 11, y: rect.minY + 9, width: rect.width - 22, height: 15),
                    withAttributes: [
                        .font: UIFont.boldSystemFont(ofSize: 10),
                        .foregroundColor: UIColor(red: 0.09, green: 0.15, blue: 0.22, alpha: 1)
                    ]
                )

                var rowY = rect.minY + 29
                let labelAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9),
                    .foregroundColor: UIColor.darkGray
                ]
                for (label, value) in rows {
                    let measuredLabelWidth = ceil((label as NSString).size(withAttributes: labelAttrs).width)
                    let labelWidth = min(measuredLabelWidth + 2, rect.width * 0.46)
                    label.draw(
                        in: CGRect(x: rect.minX + 11, y: rowY, width: labelWidth, height: 15),
                        withAttributes: labelAttrs
                    )
                    let valueX = rect.minX + 11 + labelWidth + 6
                    let valueWidth = max(40, rect.maxX - 11 - valueX)
                    var valueFont = UIFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
                    if (value as NSString).size(withAttributes: [.font: valueFont]).width > valueWidth {
                        valueFont = UIFont.monospacedDigitSystemFont(ofSize: 8.0, weight: .semibold)
                    }
                    value.draw(
                        in: CGRect(x: valueX, y: rowY, width: valueWidth, height: 15),
                        withAttributes: [
                            .font: valueFont,
                            .foregroundColor: UIColor.black,
                            .paragraphStyle: rightStyle
                        ]
                    )
                    rowY += 19
                }
            }

            let hSym = String(format: "%.1f%%", measurement.horizontalBalancePercent)
            let vSym = String(format: "%.1f%%", measurement.verticalBalancePercent)
            let overallSym = String(format: "%.1f%%", measurement.overallBalancePercent)
            let rawGradeText = measurement.grade.map { "\($0.shortCode) (\(measurement.exactCenteringScore))" } ?? "—"
            let faultText = measurement.profile.totalFaultDeduction > 0
                ? "-\(measurement.profile.totalFaultDeduction) pts"
                : pdfLocalized("None")

            drawMetricsCard(
                in: leftCardRect,
                title: pdfLocalized("Centering & Grade Analysis"),
                rows: [
                    (pdfLocalized("Optical Centering"), rawGradeText),
                    (pdfLocalized("Fault Adjustment"), faultText),
                    (pdfLocalized("Left / Right"), "\(measurement.leftPercent)/\(measurement.rightPercent) (\(hSym))"),
                    (pdfLocalized("Top / Bottom"), "\(measurement.topPercent)/\(measurement.bottomPercent) (\(vSym))"),
                    (pdfLocalized("Overall Balance"), overallSym),
                    (pdfLocalized("Shift"), "\(measurement.horizontalShiftDescription), \(measurement.verticalShiftDescription)")
                ]
            )

            drawMetricsCard(
                in: rightCardRect,
                title: pdfLocalized("Margin & Condition Details"),
                rows: [
                    (pdfLocalized("Top Margin"), formattedMarginText(measurement.top, share: measurement.topMarginSharePercent, mm: measurement.topMM)),
                    (pdfLocalized("Bottom Margin"), formattedMarginText(measurement.bottom, share: measurement.bottomMarginSharePercent, mm: measurement.bottomMM)),
                    (pdfLocalized("Left Margin"), formattedMarginText(measurement.left, share: measurement.leftMarginSharePercent, mm: measurement.leftMM)),
                    (pdfLocalized("Right Margin"), formattedMarginText(measurement.right, share: measurement.rightMarginSharePercent, mm: measurement.rightMM)),
                    (pdfLocalized("Clearance"), measurement.clearanceStatus.localizedTitle),
                    (pdfLocalized("Gum / Status"), measurement.profile.gumStatus.localizedTitle)
                ]
            )

            y += cardHeight + 10

            // 6. Assessment Summary & Collector Notes
            let narrativeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9.2),
                .foregroundColor: UIColor(white: 0.15, alpha: 1)
            ]
            let methodLine = measurement.isManualEstimate
                ? pdfLocalized("Method: User-refined boundaries")
                : pdfLocalized("Method: Automatic edge & perforation clearance analysis")

            var fullAssessment = "\(measurement.summaryNarrative)\n\(methodLine)"
            if !measurement.profile.sortedFaults.isEmpty {
                let faultsJoined = measurement.profile.sortedFaults.map { "\($0.localizedTitle) (-\($0.pointDeduction))" }.joined(separator: ", ")
                fullAssessment += "\n\(pdfLocalized("Noted Faults")): \(faultsJoined)"
            }
            let trimmedNotes = collectorNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNotes.isEmpty {
                fullAssessment += "\n\(pdfLocalized("Collector Notes")): \(trimmedNotes)"
            }

            let availableHeight = max(62, pageBounds.height - 62 - y)
            let narrativeCardRect = CGRect(x: margin, y: y, width: contentWidth, height: availableHeight)
            UIColor(white: 0.96, alpha: 1).setFill()
            UIBezierPath(roundedRect: narrativeCardRect, cornerRadius: 8).fill()

            pdfLocalized("Assessment Summary").draw(
                in: CGRect(x: narrativeCardRect.minX + 12, y: narrativeCardRect.minY + 8, width: contentWidth - 24, height: 14),
                withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 10),
                    .foregroundColor: UIColor(red: 0.09, green: 0.15, blue: 0.22, alpha: 1)
                ]
            )
            fullAssessment.draw(
                in: CGRect(x: narrativeCardRect.minX + 12, y: narrativeCardRect.minY + 24, width: contentWidth - 24, height: availableHeight - 28),
                withAttributes: narrativeAttrs
            )
        }

        return output
    }
}

private struct PDFCountryGroup {
    let country: String
    let categories: [PDFCategoryGroup]
    let quantity: Int
    let totalValue: Decimal

    init(country: String, records: [StampRecord]) {
        self.country = country
        quantity = records.count
        totalValue = PDFReportValue.total(for: records)

        let recordsByCategory = Dictionary(grouping: records) { record in
            let category = record.identification.displayCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            return category.isEmpty ? "Uncategorized" : category
        }

        categories = recordsByCategory.keys.sorted().map { category in
            PDFCategoryGroup(category: category, records: recordsByCategory[category] ?? [])
        }
    }

    var summaryText: String {
        if quantity == 1 {
            return pdfLocalized("1 stamp - %@", PDFReportValue.formatted(totalValue))
        }
        return pdfLocalized("%lld stamps - %@", Int64(quantity), PDFReportValue.formatted(totalValue))
    }
}

private struct PDFCategoryGroup {
    let category: String
    let records: [StampRecord]
    let quantity: Int
    let totalValue: Decimal

    init(category: String, records: [StampRecord]) {
        self.category = category
        self.records = records.sorted { lhs, rhs in
            lhs.identification.pdfReportTitle.localizedCaseInsensitiveCompare(rhs.identification.pdfReportTitle) == .orderedAscending
        }
        quantity = records.count
        totalValue = PDFReportValue.total(for: records)
    }

    var summaryText: String {
        pdfLocalized("%lld - %@", Int64(quantity), PDFReportValue.formatted(totalValue))
    }
}

private struct PDFTopicGroup {
    let topic: String
    let records: [StampRecord]
    let quantity: Int

    init(topic: String, records: [StampRecord]) {
        self.topic = topic
        self.records = records.sorted { lhs, rhs in
            lhs.identification.pdfReportTitle.localizedCaseInsensitiveCompare(rhs.identification.pdfReportTitle) == .orderedAscending
        }
        quantity = records.count
    }

    var summaryText: String {
        quantity == 1 ? pdfLocalized("1 stamp") : pdfLocalized("%lld stamps", Int64(quantity))
    }
}

private struct PDFEraGroup {
    let title: String
    let rangeText: String
    let lowerYear: Int?
    let upperYear: Int?
    let reason: String
    var records: [StampRecord] = []

    static var defaultGroups: [PDFEraGroup] {
        [
            PDFEraGroup(
                title: pdfLocalized("The 19th Century / Early Classic"),
                rangeText: "1840 - 1899",
                lowerYear: 1840,
                upperYear: 1899,
                reason: pdfLocalized("From the Penny Black in 1840 to the turn of the century. These are almost exclusively line-engraved or typographed stamps, mostly imperforate early on, and highly valuable.")
            ),
            PDFEraGroup(
                title: pdfLocalized("The Late Classic Era"),
                rangeText: "1900 - 1940",
                lowerYear: 1900,
                upperYear: 1940,
                reason: pdfLocalized("The golden age of beautifully engraved stamps and the rise of the first commemoratives. 1940 is the universal cutoff used by major worldwide classic catalogs.")
            ),
            PDFEraGroup(
                title: pdfLocalized("The Semi-Modern / Post-War Era"),
                rangeText: "1941 - 1960",
                lowerYear: 1941,
                upperYear: 1960,
                reason: pdfLocalized("Covers WWII overprints, major geopolitical border shifts, and the transition from traditional steel engraving to high-volume photogravure printing.")
            ),
            PDFEraGroup(
                title: pdfLocalized("The Modern Era"),
                rangeText: "1961 - 1999",
                lowerYear: 1961,
                upperYear: 1999,
                reason: pdfLocalized("Characterized by a large increase in commemorative issues, colorful topical stamps including animals, space, and sports, and the introduction of greeting-card style stamps.")
            ),
            PDFEraGroup(
                title: pdfLocalized("The Contemporary / 21st Century"),
                rangeText: pdfLocalized("2000 - Present"),
                lowerYear: 2000,
                upperYear: nil,
                reason: pdfLocalized("The era of self-adhesive stamps, die-cut perforations, hidden security features, and digital barcodes.")
            )
        ]
    }

    static func unknown(records: [StampRecord]) -> PDFEraGroup {
        PDFEraGroup(
            title: pdfLocalized("Unknown Era"),
            rangeText: pdfLocalized("No parseable issue year"),
            lowerYear: nil,
            upperYear: nil,
            reason: pdfLocalized("These stamps do not have a recognized four-digit issue year in the saved identification data."),
            records: records
        )
    }

    var summaryText: String {
        let totalValue = PDFReportValue.formatted(PDFReportValue.total(for: records))
        if records.count == 1 {
            return pdfLocalized("1 stamp - %@", totalValue)
        }
        return pdfLocalized("%lld stamps - %@", Int64(records.count), totalValue)
    }

    func contains(year: Int) -> Bool {
        guard let lowerYear, year >= lowerYear else {
            return false
        }
        guard let upperYear else {
            return true
        }
        return year <= upperYear
    }
}

private struct PDFDecadeGroup {
    let decade: Int
    let records: [StampRecord]
    let quantity: Int
    let totalValue: Decimal

    init(decade: Int, records: [StampRecord]) {
        self.decade = decade
        self.records = records.sorted(by: PDFExporter.eraRecordSort)
        quantity = records.count
        totalValue = PDFReportValue.total(for: records)
    }

    var title: String {
        "\(decade) - \(decade + 9)"
    }

    var summaryText: String {
        if quantity == 1 {
            return pdfLocalized("1 stamp - %@", PDFReportValue.formatted(totalValue))
        }
        return pdfLocalized("%lld stamps - %@", Int64(quantity), PDFReportValue.formatted(totalValue))
    }
}

private struct PDFAlbumGroup {
    let albumID: String
    let albumTitle: String
    let pages: [PDFAlbumPageGroup]
    let quantity: Int

    init(albumID: String, albumTitle: String, records: [StampRecord]) {
        self.albumID = albumID
        self.albumTitle = albumTitle
        quantity = records.count
        let recordsByPage = Dictionary(grouping: records) { max($0.albumPage, 1) }
        pages = recordsByPage.keys.sorted().map { page in
            PDFAlbumPageGroup(page: page, records: recordsByPage[page] ?? [])
        }
    }

    var title: String {
        albumTitle
    }

    var summaryText: String {
        quantity == 1 ? pdfLocalized("1 stamp") : pdfLocalized("%lld stamps", Int64(quantity))
    }
}

private struct PDFAlbumPageGroup {
    let page: Int
    let rows: [PDFAlbumRowGroup]
    let quantity: Int

    init(page: Int, records: [StampRecord]) {
        self.page = page
        quantity = records.count
        let recordsByRow = Dictionary(grouping: records) { max($0.yRow, 1) }
        rows = recordsByRow.keys.sorted().map { row in
            PDFAlbumRowGroup(row: row, records: recordsByRow[row] ?? [])
        }
    }

    var title: String {
        quantity == 1 ? pdfLocalized("Page %lld - 1 stamp", Int64(page)) : pdfLocalized("Page %1$lld - %2$lld stamps", Int64(page), Int64(quantity))
    }
}

private struct PDFAlbumRowGroup {
    let row: Int
    let records: [StampRecord]

    init(row: Int, records: [StampRecord]) {
        self.row = row
        self.records = records.sorted { lhs, rhs in
            let lhsColumn = max(lhs.xColumn, 1)
            let rhsColumn = max(rhs.xColumn, 1)
            if lhsColumn != rhsColumn {
                return lhsColumn < rhsColumn
            }
            return lhs.identification.pdfReportTitle.localizedCaseInsensitiveCompare(rhs.identification.pdfReportTitle) == .orderedAscending
        }
    }

    var title: String {
        pdfLocalized("Row %lld", Int64(row))
    }
}

private struct PDFValueBreakdownGroup {
    let title: String
    let lowerBound: Decimal
    let upperBound: Decimal?
    let acceptsFaceValue: Bool
    var records: [StampRecord] = []

    static var defaultGroups: [PDFValueBreakdownGroup] {
        [
            group(lowerBound: 1000, upperBound: nil),
            group(lowerBound: 500, upperBound: 1000),
            group(lowerBound: 100, upperBound: 500),
            group(lowerBound: 25, upperBound: 100),
            group(lowerBound: 10, upperBound: 25),
            group(lowerBound: 5, upperBound: 10),
            group(lowerBound: 2, upperBound: 5),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth Face Value or less"), lowerBound: 0, upperBound: 2, acceptsFaceValue: true)
        ]
    }

    private static func group(lowerBound: Decimal, upperBound: Decimal?) -> PDFValueBreakdownGroup {
        PDFValueBreakdownGroup(
            title: pdfLocalized("Stamps worth %@ or more", CurrencyValueService.formattedCurrency(lowerBound)),
            lowerBound: lowerBound,
            upperBound: upperBound,
            acceptsFaceValue: false
        )
    }

    var summaryText: String {
        let totalValue = PDFReportValue.formatted(PDFReportValue.total(for: records))
        if records.count == 1 {
            return pdfLocalized("1 stamp - %@", totalValue)
        }
        return pdfLocalized("%lld stamps - %@", Int64(records.count), totalValue)
    }

    func contains(value: Decimal, isFaceValue: Bool) -> Bool {
        if acceptsFaceValue, isFaceValue {
            return true
        }
        guard value >= lowerBound else {
            return false
        }
        guard let upperBound else {
            return true
        }
        return value < upperBound
    }
}

private enum PDFTextAttributes {
    static let paragraph: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    static let rightParagraph: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    static let wrappingParagraph: NSMutableParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return style
    }()

    static let title: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 22),
        .foregroundColor: UIColor.black
    ]

    static let country: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 15),
        .foregroundColor: UIColor.black,
        .paragraphStyle: paragraph
    ]

    static let category: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 12),
        .foregroundColor: UIColor.darkGray,
        .paragraphStyle: paragraph
    ]

    static let subtotal: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
        .foregroundColor: UIColor.darkGray,
        .paragraphStyle: paragraph
    ]

    static let rowTitle: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 10),
        .foregroundColor: UIColor.black,
        .paragraphStyle: paragraph
    ]

    static let rowBody: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 9),
        .foregroundColor: UIColor.darkGray,
        .paragraphStyle: paragraph
    ]

    static let rowDetail: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 9),
        .foregroundColor: UIColor.gray,
        .paragraphStyle: paragraph
    ]

    static let wrappingDetail: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 9),
        .foregroundColor: UIColor.gray,
        .paragraphStyle: wrappingParagraph
    ]
}

private extension Dictionary where Key == NSAttributedString.Key, Value == Any {
    var rightAligned: [NSAttributedString.Key: Any] {
        var copy = self
        copy[.paragraphStyle] = PDFTextAttributes.rightParagraph
        return copy
    }
}

private enum PDFReportValue {
    static func total(for records: [StampRecord]) -> Decimal {
        records.reduce(Decimal.zero) { partialResult, record in
            partialResult + CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
        }
    }

    static func formatted(_ total: Decimal) -> String {
        CurrencyValueService.formattedCurrency(total)
    }

    static func decimalValue(from text: String) -> Decimal {
        CurrencyValueService.decimalValue(from: text)
    }

    static func highDecimalValue(from text: String) -> Decimal {
        CurrencyValueService.highDecimalValue(from: text)
    }
}

private extension StampIdentification {
    var pdfReportTitle: String {
        let yearPrefix = year.isEmpty ? "" : "\(year) "
        let title = shortDesc.isEmpty ? designSubject : shortDesc
        return yearPrefix + (title.isEmpty ? pdfLocalized("Unidentified stamp") : title)
    }

    var pdfReportSubtitle: String {
        [country, displayCategory, denomination].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    var pdfReportDetail: String {
        [condition, color, CurrencyValueService.localizedEstimatedValue(estimatedValue)].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    var pdfReportGradingDetail: String {
        let rarityText = rarity == 0 ? "" : pdfLocalized("Rarity %lld/10", Int64(rarity))
        return [rarityText, centering, variety].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    var pdfReportNotes: String {
        conditionComments.isEmpty ? faults : conditionComments
    }
}

private extension UIImage {
    func drawAspectFit(in rect: CGRect) {
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
        let drawRect = CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        draw(in: drawRect)
    }
}

private extension String {
    func height(constrainedTo width: CGFloat, attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        self.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        ).height
    }
}
