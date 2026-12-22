import PDFKit
import UIKit

struct WorldMapReport: Identifiable {
    let url: URL
    var id: URL { url }

    @concurrent
    static func export(snapshot: WorldMapSnapshot, selection: WorldMapSelection?, showHistoricalPins: Bool) async throws -> Self {
        let report = WorldReportRenderer(snapshot: snapshot, selection: selection, showPins: showHistoricalPins)
        let data = try report.render()
        try Task.checkCancellation()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let file = folder.appendingPathComponent(report.title).appendingPathExtension("pdf")
        try data.write(to: file, options: .atomic)
        return Self(url: file)
    }
}

private final class WorldReportRenderer {
    let title = String(localized: "Stamps Around the World")
    private let snapshot: WorldMapSnapshot
    private let selection: WorldMapSelection?
    private let showPins: Bool
    private let date = Date().formatted(date: .abbreviated, time: .shortened)
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let left: CGFloat = 34
    private let width: CGFloat = 544
    private let bottom: CGFloat = 746
    private let ink = UIColor(red: 0.07, green: 0.16, blue: 0.24, alpha: 1)
    private let accent = UIColor(red: 0, green: 0.43, blue: 0.41, alpha: 1)
    private let muted = UIColor(red: 0.28, green: 0.37, blue: 0.43, alpha: 1)
    private let rule = UIColor(red: 0.84, green: 0.89, blue: 0.91, alpha: 1)
    private let orange = UIColor(red: 0.95, green: 0.44, blue: 0.09, alpha: 1)
    private var number = 0
    private var boxes: [CountryChecklist.Box] = []

    init(snapshot: WorldMapSnapshot, selection: WorldMapSelection?, showPins: Bool) {
        self.snapshot = snapshot
        self.selection = selection
        self.showPins = showPins && !snapshot.historicalEntities.isEmpty
    }

    func render() throws -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "StampManage ID"]
        let data = UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
            beginPage(context)
            drawSummary()
            drawMap(context.cgContext)
            let tableTop = drawContinents(at: drawSelection(at: 413))
            drawTables(context, top: tableTop)
        }
        guard !boxes.isEmpty else { return data }
        if let form = CountryChecklist.adding(boxes, to: data, pageCount: number) { return form }
        guard let document = PDFDocument(data: data), let lastPage = document.page(at: number - 1) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for box in boxes {
            let field = PDFAnnotation(bounds: box.rect, forType: .widget, withProperties: nil)
            field.widgetFieldType = .button
            field.widgetControlType = .checkBoxControl
            field.fieldName = "country_\(box.code)"
            field.setValue(box.name, forAnnotationKey: .widgetTextLabelUI)
            field.buttonWidgetStateString = "Yes"
            field.buttonWidgetState = .offState
            field.shouldPrint = true
            field.backgroundColor = .white
            field.color = muted
            let border = PDFBorder()
            border.lineWidth = 0.65
            field.border = border
            lastPage.addAnnotation(field)
        }
        guard let interactive = document.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
        return interactive
    }

    private func beginPage(_ context: UIGraphicsPDFRendererContext) {
        context.beginPage()
        number += 1
        text(title, left, 24, width - 100, number == 1 ? 22 : 16, .bold)
        text("StampManage ID", left + width - 100, 30, 100, 10, .semibold, accent, right: true)
        fill(left, 754, width, 0.7, rule)
        text(String(localized: "Generated \(date)"), left, 761, width - 95, 8.5, .regular, muted)
        text(String(localized: "Page \(number)"), left + width - 95, 761, 95, 8.5, .medium, muted, right: true)
    }

    private func drawSummary() {
        fill(left, 60, width, 1.5, accent)
        let count = String(localized: "\(snapshot.collectedUNCountryCount) of \(snapshot.totalUNCountries) Countries")
        text(count, left, 73, 188, 16, .bold)
        text(percent(snapshot.completionRatio), left + 190, 74, 54, 14, .bold, accent, right: true)
        text(String(localized: "Modern sovereign countries collected"), left, 95, 244, 9, .regular, muted)
        progress(snapshot.completionRatio, left, 113, 244)
        let stats = [
            (String(localized: "Stamps"), String(snapshot.totalStamps)),
            (String(localized: "Historical"), String(snapshot.historicalEntities.count)),
            (String(localized: "Continents"), "\(snapshot.coveredContinentsCount)/\(WorldContinent.allCases.count)")
        ]
        for (index, item) in stats.enumerated() {
            let x = left + 270 + CGFloat(index) * 94
            fill(x, 75, 0.7, 39, rule)
            text(item.0, x + 14, 75, 74, 9.5, .medium, muted)
            text(item.1, x + 14, 90, 74, 17, .bold)
        }
    }

    private func drawMap(_ cg: CGContext) {
        let mapWidth: CGFloat = 480
        let rect = CGRect(x: page.midX - mapWidth / 2, y: 128,
                          width: mapWidth, height: mapWidth / WorldMapCatalog.mapAspectRatio)
        let empty = UIColor(red: 0.87, green: 0.90, blue: 0.92, alpha: 1)
        func shade(_ count: Int) -> UIColor {
            count == 0 ? empty : UIColor(WorldMapColorScale.color(for: count))
        }
        func paint(_ path: CGPath, _ color: UIColor, _ selected: Bool, pin: Bool = false) {
            cg.setFillColor(color.cgColor)
            cg.setStrokeColor((selected ? ink : pin ? .white : muted.withAlphaComponent(0.64)).cgColor)
            cg.setLineWidth(selected ? 1.6 : pin ? 0.9 : 0.4)
            cg.addPath(path)
            cg.drawPath(using: .fillStroke)
        }
        cg.saveGState()
        cg.setLineJoin(.round)
        paint(snapshot.projectedGlobeOutline(in: rect), UIColor(white: 0.985, alpha: 1), false)
        for shape in WorldMapCatalog.shapes {
            let count = snapshot.modernCountries[shape.code]?.stampCount ?? 0
            paint(snapshot.projectedPath(for: shape, in: rect), shade(count), selection == .modernCountry(shape.code))
        }
        for pin in WorldMapCatalog.microstatePins {
            guard let country = snapshot.modernCountries[pin.code] else { continue }
            let p = snapshot.projectedPoint(for: pin.coordinate, in: rect)
            let circle = CGPath(ellipseIn: CGRect(x: p.x - 3.3, y: p.y - 3.3, width: 6.6, height: 6.6), transform: nil)
            paint(circle, shade(country.stampCount), selection == .modernCountry(pin.code), pin: true)
        }
        let markers = showPins ? snapshot.historicalMarkers : []
        let pins = snapshot.placedHistoricalPins(markers, in: rect, flagWidth: 14, microstateRadius: 3.3)
        snapshot.drawHistoricalPins(pins, in: cg, selection: selection)
        cg.restoreGState()

        text(String(localized: "Stamps"), left, 388, 64, 9, .semibold)
        for (i, item) in [(0, "0"), (1, "1-4"), (5, "5-19"), (20, "20-49"), (50, "50+")].enumerated() {
            let x = left + 69 + CGFloat(i) * 61
            fill(x, 389, 9, 9, shade(item.0))
            text(item.1, x + 14, 388, 40, 9)
        }
        if !markers.isEmpty {
            var x = left + 443
            if markers.contains(where: { $0.flag == nil }) {
                orange.setFill()
                cg.addPath(snapshot.diamondPath(centeredAt: CGPoint(x: x, y: 394), radius: 5))
                cg.fillPath()
                x -= 14
            }
            if markers.contains(where: { $0.flag != nil }) {
                // Draw a vector pennant so the legend prints reliably in PDF readers.
                fill(x - 5, 388, 1.2, 11, orange)
                cg.setFillColor(orange.cgColor)
                cg.move(to: CGPoint(x: x - 4, y: 388))
                cg.addLine(to: CGPoint(x: x + 6, y: 391.5))
                cg.addLine(to: CGPoint(x: x - 4, y: 395))
                cg.fillPath()
            }
            text(String(localized: "Historical"), left + 454, 388, 90, 9)
        }
    }

    private func drawSelection(at top: CGFloat) -> CGFloat {
        let details: [String]
        let flags: Flags
        switch selection {
        case .modernCountry(let code):
            let name = WorldMapCatalog.localizedCountryName(for: code)
            flags = .modern(WorldMapCatalog.flagEmoji(for: code))
            if let item = snapshot.modernCountries[code] {
                let aliases = item.rawCountryNames.count > 1 ? item.rawCountryNames.filter { $0 != name } : []
                details = [name, stampCount(item.stampCount), CurrencyValueService.formattedCurrency(item.totalValue)] + aliases
            } else {
                details = [name, String(localized: "No stamps collected yet")]
            }
        case .historical(let name):
            guard let item = snapshot.historicalEntities.first(where: { $0.rawCountryName == name }) else { return top }
            flags = .historical(HistoricalFlags.images(for: item))
            details = [item.displayName, String(localized: "Historical / Former Issuing Entity"), item.modernRegionName,
                       stampCount(item.stampCount), CurrencyValueService.formattedCurrency(item.totalValue)].compactMap { $0 }
        case nil: return top
        }
        drawFlags(flags, x: left + 9, centerY: top + 9.5)
        let inset = flags.inset
        let label = details.joined(separator: "  ·  ")
        let height = wrapped(label, left + 9 + inset, top + 4, width - 18 - inset, 9, .medium, draw: true)
        fill(left, top, 2, height + 8, accent)
        return top + height + 18
    }

    private func drawContinents(at top: CGFloat) -> CGFloat {
        text(String(localized: "Continents"), left, top, width, 13, .bold)
        for (index, item) in snapshot.continentStats.enumerated() {
            let x = left + CGFloat(index / 3) * 284
            let y = top + 23 + CGFloat(index % 3) * 30
            text(item.continent.localizedName, x, y, 99, 9.5, .semibold)
            text(stampCount(item.stampCount), x + 100, y, 61, 8.5, .regular, muted, right: true)
            text("\(item.collectedCount) / \(item.totalCount)", x + 166, y, 46, 9, .medium, right: true)
            text(percent(item.completionRatio), x + 215, y, 45, 9, .bold, accent, right: true)
            progress(item.completionRatio, x, y + 16, 260)
        }
        return top + 120
    }

    private enum Flags {
        case modern(String)
        case historical([UIImage])

        var inset: CGFloat {
            switch self {
            case .modern: return 18
            case .historical(let images): return CGFloat(max(1, images.count)) * 18
            }
        }
    }

    private struct Row {
        let name: String
        let flags: Flags
        let region: String?
        let count: Int
        let value: Decimal
    }

    // Flow down each column, repeating headings rather than splitting a row.
    private func drawTables(_ context: UIGraphicsPDFRendererContext, top: CGFloat) {
        var columnTop = top
        var x = left
        var y = top
        var deepest = top

        func nextColumn() {
            if x == left && columnTop + 66 < bottom {
                deepest = max(deepest, y)
                x = left + 284
            } else {
                beginPage(context)
                columnTop = 65
                deepest = columnTop
                x = left
            }
            y = columnTop
        }

        func section(_ title: String, _ rows: [Row], empty: String) {
            func header() {
                text(title, x, y, 143, 13, .bold)
                text(String(localized: "Stamps"), x + 145, y + 4, 44, 8, .semibold, muted, right: true)
                text(String(localized: "Total Value"), x + 192, y + 4, 68, 8, .semibold, muted, right: true)
                fill(x, y + 20, 260, 1, accent)
                y += 23
            }
            if y + 66 > bottom { nextColumn() }
            header()
            if rows.isEmpty {
                text(empty, x, y + 4, 260, 9, .regular, muted)
                y += 19
            }
            for row in rows {
                let inset = row.flags.inset
                let height = wrapped(row.name, x + inset, y, 147 - inset, 9.5, .medium, draw: false)
                let rowHeight = height + (row.region == nil ? 7 : 18)
                if y + rowHeight > bottom {
                    nextColumn()
                    header()
                }
                drawFlags(row.flags, x: x, centerY: y + 9)
                _ = wrapped(row.name, x + inset, y + 3, 147 - inset, 9.5, .medium, draw: true)
                if let region = row.region {
                    text(region, x + inset, y + 4 + height, 147 - inset, 8.5, .regular, muted)
                }
                text(String(row.count), x + 149, y + 3, 40, 9.5, .semibold, accent, right: true)
                text(CurrencyValueService.formattedCurrency(row.value), x + 191, y + 3, 69, 9, right: true)
                y += rowHeight
                fill(x, y - 0.5, 260, 0.5, rule)
            }
            deepest = max(deepest, y)
        }

        let countries = snapshot.sortedModernCountries.map {
            Row(name: $0.localizedName, flags: .modern($0.flag), region: nil,
                count: $0.stampCount, value: $0.totalValue)
        }
        let historical = snapshot.historicalEntities.map {
            Row(name: $0.displayName, flags: .historical(HistoricalFlags.images(for: $0)),
                region: $0.modernRegionName, count: $0.stampCount, value: $0.totalValue)
        }
        section(String(localized: "Countries (\(countries.count))"), countries,
                empty: String(localized: "No countries collected yet"))
        if x == left { nextColumn() } else { y += 15 }
        section(String(localized: "Historical (\(historical.count))"), historical,
                empty: String(localized: "No historical or dead countries yet"))
        drawChecklist(context, top: deepest + 16, rightColumnTop: x > left ? y + 16 : columnTop)
    }

    private func drawChecklist(_ context: UIGraphicsPDFRendererContext, top: CGFloat, rightColumnTop: CGFloat) {
        let countries = snapshot.missingCountries
        let line: CGFloat = 13
        func fits(at y: CGFloat, columns: Int) -> Bool {
            y + 42 + CGFloat((countries.count + columns - 1) / columns) * line <= bottom
        }
        var columns = 4
        var origin = left
        var y = top
        // Keep the entire checklist together. Prefer space under the tables, then
        // the unused part of the right column, then a dedicated checklist page.
        if !fits(at: top, columns: 4) {
            if fits(at: rightColumnTop, columns: 2) {
                y = rightColumnTop
                origin = left + 284
                columns = 2
            } else {
                guard !countries.isEmpty else { return }
                beginPage(context)
                y = 61
            }
        }
        let available = left + width - origin
        let rows = (countries.count + columns - 1) / columns
        let columnWidth = available / CGFloat(columns)
        text(String(localized: "Countries Not Present"), origin, y, available - 40, 15, .bold)
        text(String(countries.count), left + width - 40, y, 40, 15, .bold, accent, right: true)
        let note = countries.isEmpty
            ? String(localized: "All countries are represented.")
            : String(localized: "Check off each country as you add its first stamp.")
        text(note, origin, y + 21, available, 9, .regular, muted)
        fill(origin, y + 35, available, 0.8, accent)
        y += 42
        for (index, country) in countries.enumerated() {
            let x = origin + CGFloat(index / rows) * columnWidth
            let rowY = y + CGFloat(index % rows) * line
            let rect = CGRect(x: x, y: page.height - rowY - 9.5, width: 9.5, height: 9.5)
            boxes.append(.init(code: country.code, name: country.name, rect: rect))
            drawFlag(WorldMapCatalog.flagEmoji(for: country.code), x: x + 12, centerY: rowY + 4.75, width: 12)
            text(country.name, x + 26, rowY - 0.25, columnWidth - 31, 8.4)
        }
    }

    private func drawFlags(_ flags: Flags, x: CGFloat, centerY: CGFloat) {
        switch flags {
        case .modern(let emoji):
            drawFlag(emoji, x: x, centerY: centerY, width: 15)
        case .historical(let images):
            drawHistoricalFlags(images, x: x, centerY: centerY)
        }
    }

    private func drawHistoricalFlags(_ flags: [UIImage], x: CGFloat, centerY: CGFloat) {
        guard !flags.isEmpty else {
            // Use the map's historical marker for unknown or ambiguous issuers.
            orange.setFill()
            UIBezierPath(cgPath: snapshot.diamondPath(centeredAt: CGPoint(x: x + 7, y: centerY), radius: 4)).fill()
            return
        }
        for (index, image) in flags.enumerated() {
            let scale = min(15 / image.size.width, 10 / image.size.height)
            let w = image.size.width * scale
            let h = image.size.height * scale
            let rect = CGRect(x: x + CGFloat(index) * 18 + (15 - w) / 2, y: centerY - h / 2, width: w, height: h)
            image.draw(in: rect)
            let border = UIBezierPath(rect: rect)
            border.lineWidth = 0.35
            muted.withAlphaComponent(0.5).setStroke()
            border.stroke()
        }
    }

    // Embed the app's color emoji as artwork so PDF readers and printers
    // don't need a flag font. Keep the country name as searchable text.
    private func drawFlag(_ emoji: String, x: CGFloat, centerY: CGFloat, width: CGFloat) {
        guard !emoji.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 48)]
        let size = emoji.size(withAttributes: attributes)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            emoji.draw(at: .zero, withAttributes: attributes)
        }
        let height = width * image.size.height / image.size.width
        image.draw(in: CGRect(x: x, y: centerY - height / 2, width: width, height: height))
    }

    private func stampCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 stamp") : String(localized: "\(count) stamps")
    }

    private func percent(_ ratio: Double) -> String {
        (ratio * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func progress(_ ratio: Double, _ x: CGFloat, _ y: CGFloat, _ length: CGFloat) {
        fill(x, y, length, 3, rule)
        if ratio > 0 { fill(x, y, max(2, length * ratio), 3, accent) }
    }

    private func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor) {
        color.setFill()
        UIRectFill(CGRect(x: x, y: y, width: w, height: h))
    }

    private func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
                      _ weight: UIFont.Weight = .regular, _ color: UIColor? = nil, right: Bool = false) {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        let measured = value.size(withAttributes: [.font: font]).width
        let scale = min(1, width / max(1, measured))
        let fitted = font.withSize(size * scale)
        let start = right ? x + width - value.size(withAttributes: [.font: fitted]).width : x
        let origin = CGPoint(x: start, y: y + (font.lineHeight - fitted.lineHeight) / 2)
        value.draw(at: origin, withAttributes: [.font: fitted, .foregroundColor: color ?? ink])
    }

    private func wrapped(_ value: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat,
                         _ weight: UIFont.Weight, draw: Bool) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: ink
        ]
        let bounds = value.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude),
                                        options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
        let height = ceil(bounds.height)
        if draw {
            value.draw(in: CGRect(x: x, y: y, width: w, height: height), withAttributes: attributes)
        }
        return height
    }
}

// iOS PDFKit can save a button with just a single static appearance and
// omit the document's field list. Write one standard PDF form update to our
// own Quartz output. All widgets share the same two vector appearances.
private enum CountryChecklist {
    struct Box {
        let code: String
        let name: String
        let rect: CGRect  // PDF coordinates, measured from the lower left
    }

    static func adding(_ boxes: [Box], to pdf: Data, pageCount: Int) -> Data? {
        // Read only the classic cross-reference table and dictionaries produced
        // by UIGraphicsPDFRenderer. Leave other formats to the PDFKit fallback.
        guard let marker = pdf.range(of: Data("startxref".utf8), options: .backwards),
              let offset = Int(String(decoding: pdf[marker.upperBound...], as: UTF8.self)
                .split(whereSeparator: \.isWhitespace).first ?? ""),
              offset >= 0, offset < marker.lowerBound else { return nil }
        let lines = String(decoding: pdf[offset..<marker.lowerBound], as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.count > 3, lines[0] == "xref", lines[1].hasPrefix("0 "),
              let size = Int(lines[1].dropFirst(2)), size > 1, size < lines.count - 2,
              lines[size + 2] == "trailer" else { return nil }

        func dictionary(_ id: Int) -> String? {
            guard (1..<size).contains(id), let start = Int(lines[id + 2].prefix(10)), start > 0, start < offset,
                  let end = pdf.range(of: Data("endobj".utf8), in: start..<offset) else { return nil }
            let object = String(decoding: pdf[start..<end.lowerBound], as: UTF8.self)
            guard object.hasPrefix("\(id) 0 obj"), let open = object.range(of: "<<"),
                  let close = object.range(of: ">>", options: .backwards), open.upperBound <= close.lowerBound else { return nil }
            return String(object[open.upperBound..<close.lowerBound])
        }
        func number(after key: String, in string: String) -> Int? {
            guard let range = string.range(of: key) else { return nil }
            return Int(string[range.upperBound...].split(whereSeparator: \.isWhitespace).first ?? "")
        }
        let trailer = lines.dropFirst(size + 3).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root = number(after: "/Root", in: trailer), let catalog = dictionary(root),
              !catalog.contains("/AcroForm"), let pages = number(after: "/Pages", in: catalog),
              let tree = dictionary(pages), let kids = tree.range(of: "/Kids"),
              let end = tree[kids.upperBound...].firstIndex(of: "]") else { return nil }
        let references = tree[kids.upperBound..<end].split { $0.isWhitespace || $0 == "[" }
        guard references.count == pageCount * 3, let last = Int(references[references.count - 3]),
              let page = dictionary(last), !page.contains("/Annots"), !page.contains("/Kids"),
              let sizeKey = trailer.range(of: "/Size \(size)"), trailer.hasSuffix(">>") else { return nil }

        var data = pdf
        data.append(10)
        var positions = [Int: Int]()
        func appendObject(_ id: Int, _ body: String) {
            positions[id] = data.count
            data.append(contentsOf: "\(id) 0 obj\n\(body)\nendobj\n".utf8)
        }
        func appearance(_ id: Int, checked: Bool) {
            var drawing = "1 g 0 0 10 10 re f 0.28 0.37 0.43 RG 0.75 w 0.5 0.5 9 9 re S"
            if checked { drawing += " 0 0.43 0.41 RG 1.5 w 1 J 1 j 2.2 5 m 4.1 2.8 l 7.9 7.4 l S" }
            appendObject(id, """
            << /Type /XObject /Subtype /Form /BBox [0 0 10 10] /Resources << >> /Length \(drawing.utf8.count) >>
            stream
            \(drawing)
            endstream
            """)
        }
        appearance(size, checked: false)
        appearance(size + 1, checked: true)
        let first = size + 2
        let fields = boxes.indices.map { "\(first + $0) 0 R" }.joined(separator: " ")
        appendObject(root, "<< \(catalog) /AcroForm << /Fields [\(fields)] >> >>")
        appendObject(last, "<< \(page) /Annots [\(fields)] >>")
        for (index, box) in boxes.enumerated() {
            let rect = [box.rect.minX, box.rect.minY, box.rect.maxX, box.rect.maxY]
                .map { String(format: "%.2f", Double($0)) }.joined(separator: " ")
            let label = box.name.utf16.map { String(format: "%04X", $0) }.joined()
            appendObject(first + index, """
            << /Type /Annot /Subtype /Widget /P \(last) 0 R /Rect [\(rect)] /F 4 /FT /Btn
            /T (country_\(box.code)) /TU <FEFF\(label)> /V /Off /AS /Off
            /AP << /N << /Off \(size) 0 R /Yes \(size + 1) 0 R >> >> >>
            """)
        }

        // Replace the catalog and final page, leaving all page content and
        // resources at their original offsets. /Prev links the other entries.
        let xref = data.count
        var update = "xref\n0 1\n0000000000 65535 f \n"
        let replacements = [root, last].sorted().map { $0..<($0 + 1) }
        for range in replacements + [size..<(first + boxes.count)] {
            update += "\(range.lowerBound) \(range.count)\n"
            for id in range {
                guard let position = positions[id] else { return nil }
                update += String(format: "%010lld 00000 n \n", Int64(position))
            }
        }
        let revised = trailer.replacingCharacters(in: sizeKey, with: "/Size \(first + boxes.count)")
        update += "trailer\n\(revised.dropLast(2)) /Prev \(offset) >>\nstartxref\n\(xref)\n%%EOF\n"
        data.append(contentsOf: update.utf8)
        return data
    }
}
