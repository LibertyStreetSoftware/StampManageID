import ImageIO
import UIKit

enum InfographicField: String, CaseIterable, Codable {
    case country, scott, year, denomination, description, color, information, perforation, grade, condition, price

    var title: String {
        switch self {
        case .country: return String(localized: "Country")
        case .scott: return String(localized: "Scott Number")
        case .year: return String(localized: "Year")
        case .denomination: return String(localized: "Denomination")
        case .description: return String(localized: "Description")
        case .color: return String(localized: "Color")
        case .information: return String(localized: "Information")
        case .perforation: return String(localized: "Perforation")
        case .grade: return String(localized: "Grade")
        case .condition: return String(localized: "Condition")
        case .price: return String(localized: "Price")
        }
    }
}

// Only the shared sheet settings survive dismissal. The stamp values and photos
// belong to this export, and are never written to the collection or preferences.
struct InfographicOptions: Codable, Equatable {
    enum Photos: String, Codable { case both, front, catalog }
    enum Theme: String, Codable, CaseIterable {
        case charcoal, ivory, white

        var title: String {
            switch self {
            case .charcoal: return String(localized: "Charcoal")
            case .ivory: return String(localized: "Ivory")
            case .white: return String(localized: "White")
            }
        }
    }
    enum Placement: String, Codable { case split, above, below }
    enum Face: String, Codable, CaseIterable {
        case system, arial = "Arial", georgia = "Georgia", times = "Times New Roman", verdana = "Verdana"

        func font(_ size: CGFloat, bold: Bool = false) -> UIFont {
            let names: (String, String)
            switch self {
            case .system: return .systemFont(ofSize: size, weight: bold ? .bold : .regular)
            case .arial: names = ("ArialMT", "Arial-BoldMT")
            case .georgia: names = ("Georgia", "Georgia-Bold")
            case .times: names = ("TimesNewRomanPSMT", "TimesNewRomanPS-BoldMT")
            case .verdana: names = ("Verdana", "Verdana-Bold")
            }
            return UIFont(name: bold ? names.1 : names.0, size: size)
                ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        }
    }
    enum Size: String, Codable { case automatic, square, portrait, story }

    var individual = false
    var photos: Photos = .both
    var theme: Theme = .charcoal
    var face: Face = .system
    var placement: Placement = .split
    var size: Size = .automatic
    var title = ""
    var footer = ""
    var hideText = false
    var hidden: Set<InfographicField> = []

    private static let key = "stampInfographic.options.v2"

    static func load(from defaults: UserDefaults = .standard) -> Self {
        let saved = defaults.data(forKey: key)
        guard let data = saved ?? defaults.data(forKey: "stampInfographic.options.v1"),
              var settings = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        // A remembered sample title hides the optional prompt and gets printed.
        // Clean it only on upgrade so future titles always reflect the user's input.
        if saved == nil {
            if settings.title.trimmedForExport.caseInsensitiveCompare("Title goes here") == .orderedSame {
                settings.title = ""
            }
            settings.save(to: defaults)
        }
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

struct InfographicStamp: Identifiable, Equatable {
    let id: Int
    let frontPath: String
    let backPath: String
    var catalogImage: Data?
    var fields: [InfographicField: String]

    init(_ record: StampRecord) {
        id = record.id
        frontPath = record.obverseImagePath
        backPath = record.reverseImagePath
        let stamp = record.identification
        let description = stamp.localizedValue(for: "short_desc", fallback: stamp.shortDesc).trimmedForExport
        let condition = stamp.localizedValue(for: "condition", fallback: stamp.condition).trimmedForExport
        let quality = [
            condition.isEmpty && stamp.isUsed ? String(localized: "Used") : condition,
            stamp.localizedValue(for: "gum_type", fallback: stamp.gumType),
            stamp.localizedValue(for: "faults", fallback: stamp.faults)
        ].map(\.trimmedForExport).filter { !$0.isEmpty }
        fields = [
            .country: stamp.displayCountry,
            .scott: stamp.scottNumber ?? "",
            .year: stamp.year,
            .denomination: stamp.localizedValue(for: "denomination", fallback: stamp.denomination),
            .description: description.isEmpty ? stamp.localizedValue(for: "design_subject", fallback: stamp.designSubject) : description,
            .color: stamp.localizedValue(for: "color", fallback: stamp.color),
            .information: stamp.localizedValue(for: "variety", fallback: stamp.variety),
            .perforation: stamp.perforation,
            .grade: stamp.localizedValue(for: "centering", fallback: stamp.centering),
            .condition: quality.joined(separator: ", "),
            .price: stamp.askingPrice
        ]
    }

    // Keep the user's visual order. A search can temporarily hide selected rows.
    static func selection(_ ids: Set<Int>, displayed: [StampRecord], all: [StampRecord]) -> [StampRecord] {
        var remaining = ids
        let visible = displayed.filter { remaining.remove($0.id) != nil }
        return visible + all.filter { remaining.remove($0.id) != nil }
    }

    func lines(_ options: InfographicOptions) -> [String] {
        func value(_ field: InfographicField) -> String {
            guard !options.hideText, !options.hidden.contains(field) else { return "" }
            return fields[field, default: ""].trimmedForExport
        }
        func joined(_ items: [String], separator: String = "  ·  ") -> String {
            items.filter { !$0.isEmpty }.joined(separator: separator)
        }
        var number = value(.scott)
        if number.lowercased().hasPrefix("scott") {
            number = String(number.dropFirst(5)).trimmedForExport
        }
        number = String(number.drop(while: { $0 == "#" || $0.isWhitespace }))
        if !number.isEmpty { number = "Scott #\(number)" }
        var perf = value(.perforation)
        if !perf.isEmpty && !perf.lowercased().hasPrefix("perf") && !perf.lowercased().hasPrefix("imperf") {
            perf = "Perf. \(perf)"
        }
        var grade = value(.grade)
        if !grade.isEmpty && !grade.lowercased().hasPrefix("grade ") {
            grade = "\(InfographicField.grade.title) \(grade)"
        }
        return [
            joined([value(.country), number], separator: "  "),
            joined([value(.year), value(.denomination), value(.description)], separator: " "),
            joined([value(.color), value(.information)]),
            joined([perf, grade, value(.condition)]),
            value(.price)
        ]
    }
}

private extension String {
    var trimmedForExport: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct InfographicSheet: Equatable {
    var stamps: [InfographicStamp]
    var options: InfographicOptions

    var caption: String {
        let details = stamps.map { $0.lines(options).filter { !$0.isEmpty }.joined(separator: "\n") }
        return ([options.title.trimmedForExport] + details + [options.footer.trimmedForExport])
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func page(at index: Int) -> Self {
        options.individual && stamps.count > 1 ? Self(stamps: [stamps[index]], options: options) : self
    }
}

enum InfographicError: LocalizedError {
    case oversized, noImage, writeFailed

    var errorDescription: String? {
        switch self {
        case .oversized: return String(localized: "This sheet is too large. Shorten the text, select fewer stamps or choose one PNG per stamp.")
        case .noImage: return String(localized: "The selected image could not be read. Please choose another photo.")
        case .writeFailed: return String(localized: "The PNG could not be created. Check available storage and try again.")
        }
    }
}

struct InfographicPreview {
    let image: UIImage
    let size: CGSize
    let missingPhotos: Int
    let catalogFallbacks: Int
}

// Keep at most one full-size render in memory during a batch. Retain the
// temporary files only while Photos, Quick Look or the share sheet uses them.
final class InfographicFiles {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    fileprivate(set) var urls: [URL] = []

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

actor InfographicRenderer {
    func preview(_ page: InfographicSheet) throws -> InfographicPreview {
        try autoreleasepool { try draw(page, preview: true) }
    }

    func png(_ page: InfographicSheet) throws -> Data {
        try autoreleasepool {
            guard let data = try draw(page, preview: false).image.pngData() else { throw InfographicError.writeFailed }
            return data
        }
    }

    func export(_ document: InfographicSheet) throws -> InfographicFiles {
        let files = try InfographicFiles()
        let count = document.options.individual ? document.stamps.count : 1
        for index in 0..<count {
            try Task.checkCancellation()
            try autoreleasepool {
                let page = document.page(at: index)
                // A sequence number keeps duplicates distinct and hidden stamp data out of filenames.
                let name = count > 1 ? String(format: "Stamp-%03d.png", index + 1) : "Stamp-infographic.png"
                let url = files.directory.appendingPathComponent(name)
                try png(page).write(to: url, options: .atomic)
                files.urls.append(url)
            }
        }
        return files
    }

    func catalogPhoto(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, pixels: 1080), let png = image.pngData() else {
            throw InfographicError.noImage
        }
        return png
    }

    private func thumbnail(_ source: CGImageSource, pixels: Int) -> UIImage? {
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func photo(_ path: String, pixels: Int) -> UIImage? {
        guard let url = ImageStorage.url(for: path) else { return nil }
        // Older records can contain absolute paths from the original container.
        for candidate in path.hasPrefix("/") ? [url, URL(fileURLWithPath: path)] : [url] {
            if let source = CGImageSourceCreateWithURL(candidate as CFURL, nil),
               let image = thumbnail(source, pixels: pixels) { return image }
        }
        return nil
    }

    private struct Palette {
        let paper, ink, secondary, accent, rule: UIColor

        init(_ theme: InfographicOptions.Theme) {
            func rgb(_ hex: Int) -> UIColor {
                UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                        blue: CGFloat(hex & 255) / 255, alpha: 1)
            }
            switch theme {
            case .charcoal:
                (paper, ink, secondary, accent, rule) = (rgb(0x232527), rgb(0xfffefa), rgb(0xe1e3e2), rgb(0xf5cd87), rgb(0x595d5f))
            case .ivory:
                (paper, ink, secondary, accent, rule) = (rgb(0xf9f5ea), rgb(0x242c2e), rgb(0x414a48), rgb(0x80431d), rgb(0xccc4b0))
            case .white:
                (paper, ink, secondary, accent, rule) = (.white, rgb(0x152537), rgb(0x374453), rgb(0x00635b), rgb(0xccd4dc))
            }
        }
    }

    private struct TextBlock {
        let width: CGFloat
        var lines: [(NSAttributedString, CGFloat)] = []
        var height: CGFloat = 0

        mutating func append(_ text: String, font: UIFont, color: UIColor) {
            guard !text.isEmpty else { return }
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let string = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: style
            ])
            let bounds = string.boundingRect(with: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            let lineHeight = ceil(bounds.height) + 2
            height += lineHeight + (lines.isEmpty ? 0 : 8)
            lines.append((string, lineHeight))
        }

        func draw(x: CGFloat, y: CGFloat) {
            var top = y
            for (string, lineHeight) in lines {
                string.draw(with: CGRect(x: x, y: top, width: width, height: lineHeight),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                top += lineHeight + 8
            }
        }
    }

    private func draw(_ page: InfographicSheet, preview: Bool) throws -> InfographicPreview {
        let stamps = page.stamps
        guard (1...46).contains(stamps.count) else { throw InfographicError.oversized }
        let options = page.options
        let colors = Palette(options.theme)
        let face = options.face
        let single = stamps.count == 1
        let columns = single || (stamps.count == 2 && options.size != .automatic) ? 1 : 2
        let rows = CGFloat((stamps.count + columns - 1) / columns)
        let width = CGFloat(columns) * 1080
        let margin: CGFloat = 52, gap: CGFloat = 28, content: CGFloat = 976
        var title = TextBlock(width: width - 2 * margin)
        var footer = TextBlock(width: title.width)
        title.append(options.title.trimmedForExport, font: face.font(single ? 76 : 88, bold: true), color: colors.ink)
        footer.append(options.footer.trimmedForExport, font: face.font(single ? 32 : 36), color: colors.secondary)
        let gridTop = title.height > 0 ? margin + title.height : 0
        let footerSpace = footer.height > 0 ? gap + footer.height : 0

        let cards = stamps.map { stamp -> (above: TextBlock, below: TextBlock) in
            let lines = stamp.lines(options)
            var above = TextBlock(width: content), below = TextBlock(width: content)
            if options.placement != .below {
                above.append(lines[0], font: face.font(62, bold: true), color: colors.ink)
            } else {
                below.append(lines[0], font: face.font(62, bold: true), color: colors.ink)
            }
            var details = options.placement == .above ? above : below
            details.append(lines[1], font: face.font(55, bold: true), color: colors.ink)
            details.append(lines[2], font: face.font(43), color: colors.secondary)
            details.append(lines[3], font: face.font(43), color: colors.secondary)
            details.append(lines[4], font: face.font(53, bold: true), color: colors.accent)
            return options.placement == .above ? (details, below) : (above, details)
        }
        let above = cards.map(\.above.height).max() ?? 0
        let below = cards.map(\.below.height).max() ?? 0
        let photoTop = margin + above + (above > 0 ? gap : 0)
        let nonPhotoHeight = photoTop + (below > 0 ? gap : 0) + below + margin
        let paired = options.photos == .both && stamps.contains { !$0.frontPath.isEmpty && !$0.backPath.isEmpty }
        let slotWidth = paired ? (content - gap) / 2 : content
        var photoHeight: CGFloat = paired ? 600 : 940
        let target: CGSize?
        switch options.size {
        case .automatic: target = nil
        case .square: target = CGSize(width: 1080, height: 1080)
        case .portrait: target = CGSize(width: 1080, height: 1350)
        case .story: target = CGSize(width: 1080, height: 1920)
        }
        // Fit captions first. If the requested aspect is tight, scale the whole
        // composition uniformly instead of clipping text or cropping scans.
        if let target {
            let available = (width * target.height / target.width - gridTop - footerSpace) / rows - nonPhotoHeight
            photoHeight = min(photoHeight * 1.4, max(photoHeight * 0.62, available))
        }
        let cardHeight = nonPhotoHeight + photoHeight
        let height = gridTop + rows * cardHeight + footerSpace
        guard height <= 14_000 else { throw InfographicError.oversized }
        let size = target ?? CGSize(width: width, height: height)
        let fit = min(size.width / width, size.height / height)
        let scale = preview ? min(1, 1280 / max(size.width, size.height)) : 1
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        var missing = 0, fallbacks = 0
        try Task.checkCancellation()
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let cg = renderer.cgContext
            cg.setFillColor(colors.paper.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.translateBy(x: (size.width - width * fit) / 2, y: (size.height - height * fit) / 2)
            cg.scaleBy(x: fit, y: fit)
            cg.interpolationQuality = .high
            title.draw(x: margin, y: margin)
            footer.draw(x: margin, y: height - margin - footer.height)
            for (i, card) in cards.enumerated() {
                if Task.isCancelled { return }
                let lastOdd = i == stamps.count - 1 && i % columns == 0
                let x = lastOdd ? (width - 1080) / 2 : CGFloat(i % columns) * 1080
                let y = gridTop + CGFloat(i / columns) * cardHeight
                cg.setFillColor(colors.rule.cgColor)
                if i % columns != 0 {
                    cg.fill(CGRect(x: x - 1, y: y + margin, width: 2, height: cardHeight - 2 * margin))
                } else if i > 0 {
                    cg.fill(CGRect(x: margin, y: y - 1, width: width - 2 * margin, height: 2))
                }
                card.above.draw(x: x + margin, y: y + margin + (above - card.above.height) / 2)
                card.below.draw(x: x + margin, y: y + cardHeight - margin - below)
                autoreleasepool {
                    let stamp = stamps[i]
                    let pixels = Int(ceil(max(slotWidth, photoHeight) * fit * scale))
                    var photos: [UIImage] = []
                    if options.photos != .catalog, let front = photo(stamp.frontPath, pixels: pixels) { photos.append(front) }
                    if options.photos == .both, let back = photo(stamp.backPath, pixels: pixels) { photos.append(back) }
                    if photos.isEmpty, let data = stamp.catalogImage, let catalog = UIImage(data: data) {
                        photos.append(catalog)
                        if options.photos != .catalog { fallbacks += 1 }
                    }
                    if photos.isEmpty {
                        missing += 1
                        if !options.hideText {
                            var placeholder = TextBlock(width: content)
                            placeholder.append(String(localized: "Image unavailable"), font: face.font(43), color: colors.secondary)
                            placeholder.draw(x: x + margin, y: y + photoTop + (photoHeight - placeholder.height) / 2)
                        }
                    }
                    for (index, photo) in photos.enumerated() {
                        let factor = min(slotWidth / photo.size.width, photoHeight / photo.size.height)
                        let w = photo.size.width * factor, h = photo.size.height * factor
                        let center = photos.count == 1 ? 540 : margin + slotWidth / 2 + CGFloat(index) * (slotWidth + gap)
                        photo.draw(in: CGRect(x: x + center - w / 2, y: y + photoTop + (photoHeight - h) / 2, width: w, height: h))
                    }
                }
            }
        }
        try Task.checkCancellation()
        return InfographicPreview(image: image, size: size, missingPhotos: missing, catalogFallbacks: fallbacks)
    }
}
