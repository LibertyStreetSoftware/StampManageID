import UIKit

@main
enum VerifyStampInfographic {
    static func main() async throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let renderer = InfographicRenderer()
        let assets = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("StampManageID/Resources/Assets.xcassets")
        func photo(_ name: String) -> String {
            assets.appendingPathComponent("introStamp\(name).imageset/introStamp\(name).png").path
        }
        func fixture(_ id: Int, _ country: String, _ subject: String, _ front: String, _ back: String = "") -> StampRecord {
            StampRecord(id: id, recordGUID: "test-\(id)", albumID: "", albumPage: 0, xColumn: 0, yRow: 0,
                        createdAt: "", updatedAt: "", obverseImagePath: front, reverseImagePath: back,
                        identification: StampIdentification(country: country, designSubject: subject,
                                                            personalNotes: "Private notes"), rawAIResponse: "")
        }
        let canada = fixture(1, "Canada", "Canada Goose", photo("Canada"))
        let britain = fixture(2, "Great Britain", "Windsor Castle", photo("GB"))
        let usa = fixture(3, "United States", "American Credo", photo("Credo"))
        let australia = fixture(4, "Australia", "Heavy Haulers", photo("Australia"))
        let all = [canada, britain, usa, australia]
        let selection = InfographicStamp.selection([1, 3, 4], displayed: [usa, britain, canada], all: all)
        precondition(selection.map(\.id) == [3, 1, 4])
        var sheet = InfographicSheet(stamps: all.map(InfographicStamp.init), options: InfographicOptions())
        sheet.options.title = "Around the World"
        sheet.options.footer = "Four stamps from my collection"
        sheet.options.theme = .ivory
        sheet.options.face = .georgia
        sheet.options.size = .portrait
        let preview = try await renderer.preview(sheet)
        precondition(preview.missingPhotos == 0)
        precondition(!sheet.caption.contains("Private notes"))
        let portrait = try await renderer.png(sheet)
        precondition(UIImage(data: portrait)?.size == CGSize(width: 1080, height: 1350))
        try portrait.write(to: out.appendingPathComponent("portrait.png"))
        sheet.options.size = .automatic
        sheet.stamps.append(InfographicStamp(fixture(5, "Mauritania", "Portrait", photo("Mauritania"))))
        let grid = try await renderer.png(sheet)
        precondition(UIImage(data: grid)?.size.width == 2160)
        try grid.write(to: out.appendingPathComponent("grid.png"))
        sheet.stamps[0].fields[.price] = "$25"
        sheet.stamps[1].fields[.price] = "$12"
        sheet.stamps[0].fields[.scott] = "Scott #1033"
        precondition(canada.identification.askingPrice.isEmpty && sheet.caption.contains("Scott #1033"))
        sheet.options.individual = true
        let first = sheet.page(at: 0)
        precondition(first.caption.contains("$25") && !first.caption.contains("$12") && sheet.page(at: 1).caption.contains("$12"))
        let visible = try await renderer.png(first)
        precondition(UIImage(data: visible)?.size.width == 1080)
        try visible.write(to: out.appendingPathComponent("single.png"))
        sheet.options.hidden = [.price, .grade, .perforation]
        let hidden = try await renderer.png(sheet.page(at: 0))
        precondition(visible != hidden && !sheet.caption.contains("$25"))
        sheet.stamps[0].fields[.price] = "secret"
        sheet.stamps[0].fields[.perforation] = "secret"
        sheet.stamps[0].fields[.grade] = "secret"
        let changed = try await renderer.png(sheet.page(at: 0))
        precondition(changed == hidden && !sheet.caption.contains("secret"))
        sheet.options.hideText = true
        precondition(sheet.caption == "Around the World\n\nFour stamps from my collection")
        let key = "StampInfographicTest.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: key)!
        defer { preferences.removePersistentDomain(forName: key) }
        // The title prompt is UI only. Upgrading a remembered sample must
        // produce the same caption, preview and PNG as an untouched title.
        let untouched = InfographicOptions.load(from: preferences)
        precondition(untouched.title.isEmpty && untouched.footer.isEmpty)
        var expected = InfographicOptions()
        expected.face = .georgia
        expected.footer = "Collector's footer"
        expected.hidden = [.price]
        var old = expected
        old.title = "  Title goes here\n"
        preferences.set(try JSONEncoder().encode(old), forKey: "stampInfographic.options.v1")
        let upgraded = InfographicOptions.load(from: preferences)
        precondition(upgraded == expected && InfographicOptions.load(from: preferences) == expected)
        let sample = InfographicSheet(stamps: [InfographicStamp(canada)], options: upgraded)
        var control = InfographicSheet(stamps: sample.stamps, options: expected)
        precondition(sample.caption == control.caption && sample.caption.hasSuffix(expected.footer))
        let samplePreview = try await renderer.preview(sample)
        let controlPreview = try await renderer.preview(control)
        let samplePNG = try await renderer.png(sample)
        let controlPNG = try await renderer.png(control)
        precondition(samplePreview.size == controlPreview.size && samplePNG == controlPNG)
        try samplePNG.write(to: out.appendingPathComponent("optional-title.png"))
        control.options.title = "Canadian Wildlife"
        let titledPreview = try await renderer.preview(control)
        precondition(titledPreview.size.height > samplePreview.size.height && control.caption.hasPrefix("Canadian Wildlife"))
        control.options.title = ""
        control.options.save(to: preferences)
        precondition(InfographicOptions.load(from: preferences) == expected)
        preferences.removePersistentDomain(forName: key)
        old.title = "My title goes here"
        preferences.set(try JSONEncoder().encode(old), forKey: "stampInfographic.options.v1")
        precondition(InfographicOptions.load(from: preferences) == old)
        sheet.options.save(to: preferences)
        precondition(InfographicOptions.load(from: preferences) == sheet.options)
        sheet.options.hideText = false
        precondition(sheet.options.hidden.contains(.grade))
        sheet.options.theme = .white
        sheet.options.size = .square
        sheet.options.placement = .above
        let above = try await renderer.png(sheet.page(at: 1))
        sheet.options.placement = .below
        let below = try await renderer.png(sheet.page(at: 1))
        precondition(above != below && UIImage(data: below)?.size == CGSize(width: 1080, height: 1080))
        sheet.options.size = .story
        sheet.options.title = String(repeating: "Émission spéciale 日本 ", count: 5)
        let story = try await renderer.png(sheet.page(at: 1))
        precondition(UIImage(data: story)?.size == CGSize(width: 1080, height: 1920))
        try story.write(to: out.appendingPathComponent("wrapped.png"))

        var pair = InfographicSheet(stamps: [InfographicStamp(fixture(7, "Test", "", photo("Canada"), photo("GB")))],
                                    options: InfographicOptions())
        let both = try await renderer.png(pair)
        pair.options.photos = .front
        let front = try await renderer.png(pair)
        precondition(both != front)
        pair.options.photos = .catalog
        let missing = try await renderer.preview(pair)
        precondition(missing.missingPhotos == 1)
        let data = try Data(contentsOf: URL(fileURLWithPath: photo("Credo")))
        pair.stamps[0].catalogImage = try await renderer.catalogPhoto(data)
        let catalog = try await renderer.png(pair)
        precondition(catalog != front)
        let badFile = out.appendingPathComponent("bad.jpg")
        try Data("invalid".utf8).write(to: badFile)
        pair.stamps[0] = InfographicStamp(fixture(8, "Test", "", badFile.path, photo("GB")))
        pair.options.photos = .both
        let backOnly = try await renderer.preview(pair)
        precondition(backOnly.missingPhotos == 0)
        pair.options.photos = .front
        pair.stamps[0].catalogImage = try await renderer.catalogPhoto(data)
        let fallback = try await renderer.preview(pair)
        precondition(fallback.catalogFallbacks == 1 && fallback.missingPhotos == 0)
        let fallbackPNG = try await renderer.png(pair)
        precondition(fallbackPNG == catalog)

        sheet.stamps = Array(repeating: InfographicStamp(canada), count: 13)
        sheet.options = InfographicOptions()
        sheet.options.individual = true
        sheet.options.title = "Shared heading"
        sheet.options.footer = "Shared footer"
        let files = try await renderer.export(sheet)
        precondition(files.urls.count == 13 && Set(files.urls).count == 13)
        let individual = try await renderer.png(sheet.page(at: 0))
        for file in files.urls {
            let bytes = try Data(contentsOf: file)
            precondition(bytes == individual && file.pathExtension == "png")
        }
        sheet.options.individual = false
        sheet.stamps = Array(repeating: InfographicStamp(canada), count: 47)
        do {
            _ = try await renderer.preview(sheet)
            preconditionFailure("Oversized selection unexpectedly rendered")
        } catch InfographicError.oversized {}
        print("Passed. PNG samples in \(out.path)")
    }
}
