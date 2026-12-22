import Foundation
import PDFKit
import UIKit

@main
struct VerifyWorldMapReport {
    static func main() async throws {
        let codes = WorldMapCatalog.unRecognizedCountryCodes
        precondition(codes.count == 195 && WorldMapCatalog.shapes.count > 150)

        let sample = snapshot(["United States", "USA", "Germany", "Canada", "Australia",
                               "Ghana", "France", "Hong Kong", "Bavaria", "USSR"])
        precondition(sample.modernCountries["US"]?.stampCount == 2)
        precondition(sample.modernCountries.count == 7 && sample.collectedUNCountryCount == 6)
        precondition(sample.historicalEntities.count == 2 && sample.coveredContinentsCount == 4)
        // A historical pin in Russia and a stamp from Hong Kong do not cover Russia or China.
        let missing = Set(sample.missingCountries.map(\.code))
        precondition(missing == codes.subtracting(["US", "CA", "DE", "FR", "AU", "GH"]))
        try await verify(sample, expected: 189, selection: .modernCountry("US"))
        try await verify(snapshot([]), expected: 195)

        let timeline = snapshot(
            ["Yugoslavia", "Yugoslavia", "Yugoslavia", "Yugoslavia", "DDR", "DDR", "USSR", "USSR", "USSR"],
            years: ["1975", "1938", "1997", "1979", "1952", "1972", "1929", "1940", "1960"]
        )
        let expectedFlags = [
            "Yugoslavia": ["yugoslavia-kingdom", "yugoslavia-socialist", "yugoslavia-federal"],
            "DDR": ["germany", "east-germany"],
            "USSR": ["ussr-1924", "ussr-1936", "ussr-1955"]
        ]
        precondition(timeline.historicalEntities.count == expectedFlags.count)
        for issuer in timeline.historicalEntities {
            let expected = expectedFlags[issuer.rawCountryName]!
            precondition(HistoricalFlags.names(for: issuer) == expected)
            let images = HistoricalFlags.images(for: issuer)
            precondition(images.count == expected.count)
            precondition(HistoricalFlags.mapImage(for: issuer)?.pngData() == images.last?.pngData())
        }
        try await verify(timeline, expected: 195, selection: .historical("Yugoslavia"))

        // Match catalog aliases without inheriting flags from modern map regions.
        let undated = snapshot(["German States - Bavaria", "Canada - Newfoundland", "French Colonies",
                                "Soviet Union", "Yugoslavia", "Canada - Unknown issuer", "Saar"])
        let designs = Dictionary(uniqueKeysWithValues: undated.historicalEntities.map {
            ($0.rawCountryName, HistoricalFlags.names(for: $0))
        })
        precondition(designs["German States - Bavaria"] == ["bavaria"])
        precondition(designs["Canada - Newfoundland"] == ["union-jack"])
        precondition(designs["French Colonies"] == ["french-tricolour"])
        precondition(designs["Soviet Union"] == ["ussr-1955"])
        precondition(designs["Yugoslavia"] == ["yugoslavia-socialist"])
        precondition(designs["Canada - Unknown issuer"] == [] && designs["Saar"] == [])
        // Overlapping European issuers, including two with the same coordinates,
        // must stay separate from each other and from collected microstates.
        let cluster = snapshot(["Liechtenstein", "Bavaria", "German States - Bavaria", "Saar",
                                "DDR", "French Colonies", "Yugoslavia", "Unmapped issuer"])
        let markers = cluster.historicalMarkers
        precondition(markers.count == 6 && markers.filter { $0.flag == nil }.map(\.issuer) == ["Saar"])
        let rect = CGRect(x: 10, y: 10, width: 300, height: 160)
        let microstate = WorldMapCatalog.microstatePins.first { $0.code == "LI" }!
        let point = cluster.projectedPoint(for: microstate.coordinate, in: rect)
        for zoom: CGFloat in [1, 2.5, 6] {
            let radius = 4.5 / sqrt(zoom)
            let disk = CGRect(origin: point, size: .zero).insetBy(dx: -radius, dy: -radius)
            let pins = cluster.placedHistoricalPins(markers, in: rect, flagWidth: (16 + 2 * zoom) / zoom,
                                                    microstateRadius: radius)
            precondition(pins.count == markers.count)
            for (index, pin) in pins.enumerated() {
                precondition(rect.contains(pin.frame) && !disk.intersects(pin.frame))
                precondition(!pins.prefix(index).contains { $0.frame.intersects(pin.frame) })
            }
        }
        // Keep a visible issuer near the edge of the zoomed viewport clear of the controls.
        let anchor = cluster.projectedPoint(for: markers[0].coordinate, in: rect)
        let viewport = CGRect(x: anchor.x - 1, y: anchor.y - 1, width: 60, height: 55)
        let controls = CGRect(x: anchor.x, y: anchor.y, width: 16, height: 25)
        let edge = cluster.placedHistoricalPins([markers[0]], in: rect, flagWidth: 10, microstateRadius: 3,
                                                visibleRect: viewport, avoiding: controls)
        precondition(edge.count == 1 && viewport.contains(edge[0].frame) && !edge[0].frame.intersects(controls))
        let hidden = cluster.placedHistoricalPins(markers, in: rect, flagWidth: 10, microstateRadius: 3,
                                                  visibleRect: CGRect(x: 10, y: 10, width: 20, height: 20))
        precondition(hidden.isEmpty)

        let tooEarly = snapshot(["Tanganyika"], years: ["1925"])
        precondition(HistoricalFlags.names(for: tooEarly.historicalEntities[0]).isEmpty)

        let countries = codes.sorted().map { WorldMapCatalog.localizedCountryName(for: $0) }
        try await verify(snapshot(countries), expected: 0)
        let issuers = (1...96).map { "Historical issuer with an unusually long name \($0)" }
        try await verify(snapshot(Array(countries.prefix(170)) + issuers), expected: 25)
        print("World map report checks passed.")
    }

    private static func snapshot(_ countries: [String], years: [String] = []) -> WorldMapSnapshot {
        let records = countries.enumerated().map { index, name in
            StampRecord(
                id: index, recordGUID: "", albumID: "", albumPage: 1, xColumn: 1, yRow: 1,
                createdAt: "", updatedAt: "", obverseImagePath: "", reverseImagePath: "",
                identification: StampIdentification(country: name, year: years.isEmpty ? "" : years[index],
                                                     estimatedValue: "8.25 \(CurrencyValueService.deviceCurrencyCode)"),
                rawAIResponse: ""
            )
        }
        return WorldMapSnapshot.build(from: records)
    }

    private static func verify(_ snapshot: WorldMapSnapshot, expected: Int, selection: WorldMapSelection? = nil) async throws {
        let report = try await WorldMapReport.export(snapshot: snapshot, selection: selection, showHistoricalPins: true)
        defer { try? FileManager.default.removeItem(at: report.url.deletingLastPathComponent()) }
        let pdf = PDFDocument(url: report.url)!
        let lastPage = pdf.page(at: pdf.pageCount - 1)!
        let fields = lastPage.annotations
        precondition(fields.count == expected)
        precondition(Set(fields.compactMap(\.fieldName)) == Set(snapshot.missingCountries.map { "country_" + $0.code }))
        for index in 0..<(pdf.pageCount - 1) {
            precondition(pdf.page(at: index)!.annotations.isEmpty)
        }
        guard let first = fields.first else { return }

        // Check both the document-wide form and the independently printable page widgets.
        var form: CGPDFDictionaryRef?
        var references: CGPDFArrayRef?
        precondition(CGPDFDictionaryGetDictionary(pdf.documentRef!.catalog!, "AcroForm", &form))
        precondition(CGPDFDictionaryGetArray(form!, "Fields", &references))
        precondition(CGPDFArrayGetCount(references!) == expected)
        let content = lastPage.bounds(for: .mediaBox).insetBy(dx: 30, dy: 40)
        for (index, field) in fields.enumerated() {
            precondition(field.widgetControlType == .checkBoxControl && field.buttonWidgetState == .offState)
            precondition(field.shouldPrint && content.contains(field.bounds))
            precondition(!fields.prefix(index).contains { $0.bounds.intersects(field.bounds) })
        }
        first.buttonWidgetState = .onState
        let saved = PDFDocument(data: pdf.dataRepresentation()!)!
        let reopened = saved.page(at: saved.pageCount - 1)!.annotations
        precondition(reopened.count == expected)
        precondition(reopened.filter { $0.buttonWidgetState == .onState }.map(\.fieldName) == [first.fieldName])
    }
}
