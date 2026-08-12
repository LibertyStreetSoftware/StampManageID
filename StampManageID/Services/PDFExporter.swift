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
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $1000 or more"), lowerBound: 1000, upperBound: nil, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $500 or more"), lowerBound: 500, upperBound: 1000, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $100 or more"), lowerBound: 100, upperBound: 500, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $25 or more"), lowerBound: 25, upperBound: 100, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $10 or more"), lowerBound: 10, upperBound: 25, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $5 or more"), lowerBound: 5, upperBound: 10, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth $2 or more"), lowerBound: 2, upperBound: 5, acceptsFaceValue: false),
            PDFValueBreakdownGroup(title: pdfLocalized("Stamps worth Face Value or less"), lowerBound: 0, upperBound: 2, acceptsFaceValue: true)
        ]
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
            partialResult + decimalValue(from: record.identification.estimatedValue)
        }
    }

    static func formatted(_ total: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .current
        return formatter.string(from: total as NSDecimalNumber) ?? "\(total)"
    }

    static func decimalValue(from text: String) -> Decimal {
        decimalValues(from: text).first ?? .zero
    }

    static func highDecimalValue(from text: String) -> Decimal {
        decimalValues(from: text).max() ?? .zero
    }

    private static func decimalValues(from text: String) -> [Decimal] {
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let tokens = text.components(separatedBy: allowed.inverted)
        return tokens
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .compactMap { token in
                Decimal(string: token.replacingOccurrences(of: ",", with: ""))
            }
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
        [condition, color, estimatedValue].filter { !$0.isEmpty }.joined(separator: " - ")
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
