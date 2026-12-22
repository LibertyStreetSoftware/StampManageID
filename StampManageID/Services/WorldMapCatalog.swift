import CoreGraphics
import Foundation
import UIKit

struct WorldMapGeoCoordinate: Hashable, Codable {
    let lon: Double
    let lat: Double
}

struct WorldCountryShape: Identifiable, Hashable {
    let code: String
    let name: String
    let continent: String
    let center: WorldMapGeoCoordinate
    let polygons: [[WorldMapGeoCoordinate]]

    var id: String { code }
}

struct WorldMicrostatePin: Identifiable, Hashable {
    let code: String
    let name: String
    let coordinate: WorldMapGeoCoordinate

    var id: String { code }
}

enum WorldContinent: String, CaseIterable, Identifiable {
    case europe = "Europe"
    case northAmerica = "North America"
    case southAmerica = "South America"
    case asia = "Asia"
    case africa = "Africa"
    case oceania = "Oceania"

    var id: String { rawValue }

    var localizedName: String {
        switch self {
        case .europe: return String(localized: "Europe")
        case .northAmerica: return String(localized: "North America")
        case .southAmerica: return String(localized: "South America")
        case .asia: return String(localized: "Asia")
        case .africa: return String(localized: "Africa")
        case .oceania: return String(localized: "Oceania")
        }
    }
}

struct CountryCollectionSummary: Identifiable, Hashable {
    let code: String
    let localizedName: String
    let flag: String
    let stampCount: Int
    let totalValue: Decimal
    let rawCountryNames: [String]

    var id: String { code }
    var primaryCountryName: String { rawCountryNames.first ?? localizedName }
}

struct HistoricalEntitySummary: Identifiable, Hashable {
    let rawCountryName: String
    let displayName: String
    let issueYears: Set<Int>
    let modernRegionCode: String?
    let modernRegionName: String?
    let coordinate: WorldMapGeoCoordinate?
    let stampCount: Int
    let totalValue: Decimal

    var id: String { rawCountryName }
}

// Match the original issuing authority, never the modern map pin. An undated
// group uses the first (representative) design, when one is identified.
enum HistoricalFlags {
    private struct Issuer: Decodable {
        let names: [String]
        let designs: [Design]
        let requiresYear: Bool?
    }

    private struct Design: Decodable {
        let image: String
        let from: Int
        let through: Int
    }

    private static let issuers: [String: Issuer] = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "HistoricalFlags"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Issuer].self, from: data) else { return [:] }
        var lookup: [String: Issuer] = [:]
        for entry in entries {
            for name in entry.names { lookup[WorldMapCatalog.normalizedName(name)] = entry }
        }
        return lookup
    }()

    private static func designs(for entity: HistoricalEntitySummary) -> [String] {
        guard let issuer = issuers[WorldMapCatalog.normalizedName(entity.rawCountryName)] else { return [] }
        if entity.issueYears.isEmpty {
            return issuer.requiresYear == true ? [] : issuer.designs.prefix(1).map(\.image)
        }
        var names: [String] = []
        for year in entity.issueYears.sorted() {
            if let design = issuer.designs.first(where: { $0.from <= year && year <= $0.through }) {
                names.append(design.image)
            }
        }
        return names
    }

    static func names(for entity: HistoricalEntitySummary) -> [String] {
        var seen = Set<String>()
        return designs(for: entity).filter { seen.insert($0).inserted }
    }

    private static func image(named name: String) -> UIImage? {
        UIImage(named: "HistoricalFlags/\(name).png")
    }

    static func mapImage(for entity: HistoricalEntitySummary) -> UIImage? {
        designs(for: entity).last.flatMap(image(named:))
    }

    static func images(for entity: HistoricalEntitySummary) -> [UIImage] {
        names(for: entity).compactMap(image(named:))
    }
}

struct ContinentProgress: Identifiable, Hashable {
    let continent: WorldContinent
    let collectedCount: Int
    let totalCount: Int
    let stampCount: Int

    var id: WorldContinent { continent }

    var completionRatio: Double {
        guard totalCount > 0 else { return 0 }
        return Double(collectedCount) / Double(totalCount)
    }
}

enum WorldMapSelection: Equatable {
    case modernCountry(String)
    case historical(String)
}

struct WorldMapSnapshot {
    let modernCountries: [String: CountryCollectionSummary]
    let sortedModernCountries: [CountryCollectionSummary]
    let historicalEntities: [HistoricalEntitySummary]
    let continentStats: [ContinentProgress]
    let collectedUNCountryCount: Int
    let totalUNCountries: Int
    let totalStamps: Int
    let totalValue: Decimal

    var completionRatio: Double {
        guard totalUNCountries > 0 else { return 0 }
        return Double(collectedUNCountryCount) / Double(totalUNCountries)
    }

    var coveredContinentsCount: Int {
        continentStats.filter { $0.collectedCount > 0 }.count
    }

    // Use the same sovereign-country denominator as the progress bar. A
    // historical issuer's pin is not evidence of a stamp from its modern region.
    var missingCountries: [(code: String, name: String)] {
        WorldMapCatalog.unRecognizedCountryCodes.subtracting(modernCountries.keys)
            .map { (code: $0, name: WorldMapCatalog.localizedCountryName(for: $0)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func build(from records: [StampRecord]) -> WorldMapSnapshot {
        var modernCounts: [String: Int] = [:]
        var modernValues: [String: Decimal] = [:]
        var modernRawNameCounts: [String: [String: Int]] = [:]

        var historicalCounts: [String: Int] = [:]
        var historicalYears: [String: Set<Int>] = [:]
        var historicalValues: [String: Decimal] = [:]
        var historicalDisplayNames: [String: String] = [:]

        var totalValue = Decimal.zero

        for record in records {
            let rawCountry = record.identification.country.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
            totalValue += value

            guard !rawCountry.isEmpty else { continue }
            let normalized = WorldMapCatalog.normalizedName(rawCountry)
            guard normalized != WorldMapCatalog.normalizedName("Unknown Country"),
                  normalized != WorldMapCatalog.normalizedName("Unknown") else {
                continue
            }

            switch WorldMapCatalog.classify(countryName: rawCountry) {
            case .modern(let isoCode):
                modernCounts[isoCode, default: 0] += 1
                modernValues[isoCode, default: .zero] += value
                modernRawNameCounts[isoCode, default: [:]][rawCountry, default: 0] += 1

            case .historical:
                historicalCounts[rawCountry, default: 0] += 1
                let year = record.identification.year.trimmingCharacters(in: .whitespacesAndNewlines)
                if let issued = Int(year.prefix(4)), issued >= 1840 {
                    historicalYears[rawCountry, default: []].insert(issued)
                }
                historicalValues[rawCountry, default: .zero] += value
                if historicalDisplayNames[rawCountry] == nil {
                    historicalDisplayNames[rawCountry] = record.identification.displayCountry
                }
            }
        }

        var modernCountries: [String: CountryCollectionSummary] = [:]
        for (code, count) in modernCounts {
            let rawCounts = modernRawNameCounts[code] ?? [:]
            let orderedRawNames = rawCounts.keys.sorted { lhs, rhs in
                let lc = rawCounts[lhs, default: 0]
                let rc = rawCounts[rhs, default: 0]
                if lc != rc { return lc > rc }
                return lhs < rhs
            }
            let summary = CountryCollectionSummary(
                code: code,
                localizedName: WorldMapCatalog.localizedCountryName(for: code),
                flag: WorldMapCatalog.flagEmoji(for: code),
                stampCount: count,
                totalValue: modernValues[code, default: .zero],
                rawCountryNames: orderedRawNames
            )
            modernCountries[code] = summary
        }

        let sortedModernCountries = modernCountries.values.sorted { lhs, rhs in
            if lhs.stampCount != rhs.stampCount { return lhs.stampCount > rhs.stampCount }
            return lhs.localizedName.localizedCaseInsensitiveCompare(rhs.localizedName) == .orderedAscending
        }

        let historicalEntities: [HistoricalEntitySummary] = historicalCounts.map { rawName, count in
            let meta = WorldMapCatalog.historicalMetadata(for: rawName)
            let regionCode = meta?.modernRegionCode
            let coordinate = meta?.coordinate ?? regionCode.flatMap { WorldMapCatalog.centerCoordinate(for: $0) }
            let regionName = regionCode.map { WorldMapCatalog.localizedCountryName(for: $0) }
            return HistoricalEntitySummary(
                rawCountryName: rawName,
                displayName: historicalDisplayNames[rawName] ?? rawName,
                issueYears: historicalYears[rawName] ?? [],
                modernRegionCode: regionCode,
                modernRegionName: regionName,
                coordinate: coordinate,
                stampCount: count,
                totalValue: historicalValues[rawName, default: .zero]
            )
        }
        .sorted { lhs, rhs in
            if lhs.stampCount != rhs.stampCount { return lhs.stampCount > rhs.stampCount }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        let collectedUNSet = Set(modernCountries.keys).intersection(WorldMapCatalog.unRecognizedCountryCodes)

        let continentStats: [ContinentProgress] = WorldContinent.allCases.map { continent in
            let codesInContinent = WorldMapCatalog.unCountryCodes(in: continent)
            let collectedInContinent = codesInContinent.intersection(collectedUNSet)
            let stampsInContinent = modernCountries.reduce(0) { partial, entry in
                guard WorldMapCatalog.continent(for: entry.key) == continent else { return partial }
                return partial + entry.value.stampCount
            }
            return ContinentProgress(
                continent: continent,
                collectedCount: collectedInContinent.count,
                totalCount: codesInContinent.count,
                stampCount: stampsInContinent
            )
        }

        return WorldMapSnapshot(
            modernCountries: modernCountries,
            sortedModernCountries: sortedModernCountries,
            historicalEntities: historicalEntities,
            continentStats: continentStats,
            collectedUNCountryCount: collectedUNSet.count,
            totalUNCountries: WorldMapCatalog.unRecognizedCountryCodes.count,
            totalStamps: records.count,
            totalValue: totalValue
        )
    }
}

enum WorldMapCatalog {
    enum Classification: Equatable {
        case modern(isoCode: String)
        case historical
    }

    struct HistoricalEntityMetadata {
        let modernRegionCode: String?
        let coordinate: WorldMapGeoCoordinate?
    }

    // Natural Earth projection bounds (radians)
    private static let maxProjectedX: Double = 2.73538
    private static let maxProjectedY: Double = 1.42239
    static let mapAspectRatio: CGFloat = CGFloat(maxProjectedX / maxProjectedY)

    static func project(_ coord: WorldMapGeoCoordinate, in size: CGSize) -> CGPoint {
        let clampedLat = min(max(coord.lat, -84.0), 84.0)
        let lam = coord.lon * .pi / 180.0
        let phi = clampedLat * .pi / 180.0
        let p2 = phi * phi
        let p4 = p2 * p2
        let px = lam * (0.8707 - 0.131979 * p2 - 0.013791 * p4 + 0.003971 * p4 * p2 - 0.001529 * p4 * p4)
        let py = phi * (1.007226 + 0.015085 * p2 - 0.044475 * p4 + 0.028874 * p4 * p2 - 0.005916 * p4 * p4)
        let nx = (px + maxProjectedX) / (2.0 * maxProjectedX)
        let ny = (maxProjectedY - py) / (2.0 * maxProjectedY)
        return CGPoint(x: CGFloat(nx) * size.width, y: CGFloat(ny) * size.height)
    }

    static let shapes: [WorldCountryShape] = loadShapes()

    static let shapesByCode: [String: WorldCountryShape] = {
        Dictionary(uniqueKeysWithValues: shapes.map { ($0.code, $0) })
    }()

    /// Small sovereign nations & major philatelic territories too small for 110m polygons.
    static let microstatePins: [WorldMicrostatePin] = [
        WorldMicrostatePin(code: "VA", name: "Vatican City", coordinate: .init(lon: 12.45, lat: 41.90)),
        WorldMicrostatePin(code: "MC", name: "Monaco", coordinate: .init(lon: 7.42, lat: 43.73)),
        WorldMicrostatePin(code: "SM", name: "San Marino", coordinate: .init(lon: 12.45, lat: 43.94)),
        WorldMicrostatePin(code: "LI", name: "Liechtenstein", coordinate: .init(lon: 9.55, lat: 47.16)),
        WorldMicrostatePin(code: "AD", name: "Andorra", coordinate: .init(lon: 1.52, lat: 42.50)),
        WorldMicrostatePin(code: "MT", name: "Malta", coordinate: .init(lon: 14.37, lat: 35.93)),
        WorldMicrostatePin(code: "SG", name: "Singapore", coordinate: .init(lon: 103.82, lat: 1.35)),
        WorldMicrostatePin(code: "HK", name: "Hong Kong", coordinate: .init(lon: 114.17, lat: 22.32)),
        WorldMicrostatePin(code: "MO", name: "Macao", coordinate: .init(lon: 113.54, lat: 22.20)),
        WorldMicrostatePin(code: "BH", name: "Bahrain", coordinate: .init(lon: 50.55, lat: 26.07)),
        WorldMicrostatePin(code: "MV", name: "Maldives", coordinate: .init(lon: 73.22, lat: 3.20)),
        WorldMicrostatePin(code: "MU", name: "Mauritius", coordinate: .init(lon: 57.55, lat: -20.35)),
        WorldMicrostatePin(code: "SC", name: "Seychelles", coordinate: .init(lon: 55.49, lat: -4.68)),
        WorldMicrostatePin(code: "KM", name: "Comoros", coordinate: .init(lon: 43.33, lat: -11.65)),
        WorldMicrostatePin(code: "CV", name: "Cabo Verde", coordinate: .init(lon: -23.60, lat: 15.12)),
        WorldMicrostatePin(code: "ST", name: "São Tomé & Príncipe", coordinate: .init(lon: 6.61, lat: 0.19)),
        WorldMicrostatePin(code: "BB", name: "Barbados", coordinate: .init(lon: -59.54, lat: 13.19)),
        WorldMicrostatePin(code: "AG", name: "Antigua & Barbuda", coordinate: .init(lon: -61.80, lat: 17.06)),
        WorldMicrostatePin(code: "DM", name: "Dominica", coordinate: .init(lon: -61.37, lat: 15.41)),
        WorldMicrostatePin(code: "GD", name: "Grenada", coordinate: .init(lon: -61.68, lat: 12.12)),
        WorldMicrostatePin(code: "KN", name: "St. Kitts & Nevis", coordinate: .init(lon: -62.78, lat: 17.36)),
        WorldMicrostatePin(code: "LC", name: "St. Lucia", coordinate: .init(lon: -60.98, lat: 13.91)),
        WorldMicrostatePin(code: "VC", name: "St. Vincent & Grenadines", coordinate: .init(lon: -61.20, lat: 13.25)),
        WorldMicrostatePin(code: "WS", name: "Samoa", coordinate: .init(lon: -172.10, lat: -13.76)),
        WorldMicrostatePin(code: "TO", name: "Tonga", coordinate: .init(lon: -175.20, lat: -21.18)),
        WorldMicrostatePin(code: "TV", name: "Tuvalu", coordinate: .init(lon: 177.65, lat: -7.11)),
        WorldMicrostatePin(code: "NR", name: "Nauru", coordinate: .init(lon: 166.93, lat: -0.52)),
        WorldMicrostatePin(code: "KI", name: "Kiribati", coordinate: .init(lon: -168.73, lat: -3.37)),
        WorldMicrostatePin(code: "MH", name: "Marshall Islands", coordinate: .init(lon: 171.18, lat: 7.13)),
        WorldMicrostatePin(code: "FM", name: "Micronesia", coordinate: .init(lon: 150.55, lat: 7.42)),
        WorldMicrostatePin(code: "PW", name: "Palau", coordinate: .init(lon: 134.58, lat: 7.51)),
        WorldMicrostatePin(code: "BM", name: "Bermuda", coordinate: .init(lon: -64.75, lat: 32.30)),
        WorldMicrostatePin(code: "GI", name: "Gibraltar", coordinate: .init(lon: -5.35, lat: 36.14)),
        WorldMicrostatePin(code: "JE", name: "Jersey", coordinate: .init(lon: -2.13, lat: 49.21)),
        WorldMicrostatePin(code: "GG", name: "Guernsey", coordinate: .init(lon: -2.58, lat: 49.46)),
        WorldMicrostatePin(code: "IM", name: "Isle of Man", coordinate: .init(lon: -4.55, lat: 54.24)),
        WorldMicrostatePin(code: "FO", name: "Faroe Islands", coordinate: .init(lon: -6.91, lat: 61.89)),
        WorldMicrostatePin(code: "KY", name: "Cayman Islands", coordinate: .init(lon: -81.25, lat: 19.31)),
        WorldMicrostatePin(code: "AW", name: "Aruba", coordinate: .init(lon: -70.00, lat: 12.52)),
        WorldMicrostatePin(code: "CW", name: "Curaçao", coordinate: .init(lon: -68.99, lat: 12.17))
    ]

    static let microstatePinsByCode: [String: WorldMicrostatePin] = {
        Dictionary(uniqueKeysWithValues: microstatePins.map { ($0.code, $0) })
    }()

    /// Exact 195 UN-recognized sovereign countries (193 UN members + Vatican City + Palestine) grouped by continent.
    static let unCountriesByContinent: [WorldContinent: Set<String>] = [
        .europe: [
            "AD", "AL", "AT", "BA", "BE", "BG", "BY", "CH", "CZ", "DE",
            "DK", "EE", "ES", "FI", "FR", "GB", "GR", "HR", "HU", "IE",
            "IS", "IT", "LI", "LT", "LU", "LV", "MC", "MD", "ME", "MK",
            "MT", "NL", "NO", "PL", "PT", "RO", "RS", "RU", "SE", "SI",
            "SK", "SM", "UA", "VA"
        ],
        .asia: [
            "AE", "AF", "AM", "AZ", "BD", "BH", "BN", "BT", "CN", "CY",
            "GE", "ID", "IL", "IN", "IQ", "IR", "JO", "JP", "KG", "KH",
            "KP", "KR", "KW", "KZ", "LA", "LB", "LK", "MM", "MN", "MV",
            "MY", "NP", "OM", "PH", "PK", "PS", "QA", "SA", "SG", "SY",
            "TH", "TJ", "TL", "TM", "TR", "UZ", "VN", "YE"
        ],
        .africa: [
            "AO", "BF", "BI", "BJ", "BW", "CD", "CF", "CG", "CI", "CM",
            "CV", "DJ", "DZ", "EG", "ER", "ET", "GA", "GH", "GM", "GN",
            "GQ", "GW", "KE", "KM", "LR", "LS", "LY", "MA", "MG", "ML",
            "MR", "MU", "MW", "MZ", "NA", "NE", "NG", "RW", "SC", "SD",
            "SL", "SN", "SO", "SS", "ST", "SZ", "TD", "TG", "TN", "TZ",
            "UG", "ZA", "ZM", "ZW"
        ],
        .northAmerica: [
            "AG", "BB", "BS", "BZ", "CA", "CR", "CU", "DM", "DO", "GD",
            "GT", "HN", "HT", "JM", "KN", "LC", "MX", "NI", "PA", "SV",
            "TT", "US", "VC"
        ],
        .southAmerica: [
            "AR", "BO", "BR", "CL", "CO", "EC", "GY", "PE", "PY", "SR",
            "UY", "VE"
        ],
        .oceania: [
            "AU", "FJ", "FM", "KI", "MH", "NR", "NZ", "PG", "PW", "SB",
            "TO", "TV", "VU", "WS"
        ]
    ]

    static let unRecognizedCountryCodes: Set<String> = {
        unCountriesByContinent.values.reduce(into: Set<String>()) { $0.formUnion($1) }
    }()

    static func unCountryCodes(in continent: WorldContinent) -> Set<String> {
        unCountriesByContinent[continent] ?? []
    }

    static func continent(for isoCode: String) -> WorldContinent? {
        for (continent, codes) in unCountriesByContinent where codes.contains(isoCode) {
            return continent
        }
        if let raw = shapesByCode[isoCode]?.continent {
            return WorldContinent(rawValue: raw)
        }
        return nil
    }

    static func centerCoordinate(for isoCode: String) -> WorldMapGeoCoordinate? {
        if let shape = shapesByCode[isoCode] {
            return shape.center
        }
        return microstatePinsByCode[isoCode]?.coordinate
    }

    static func localizedCountryName(for isoCode: String) -> String {
        if let localized = Locale.autoupdatingCurrent.localizedString(forRegionCode: isoCode),
           !localized.isEmpty {
            return localized
        }
        return shapesByCode[isoCode]?.name ?? microstatePinsByCode[isoCode]?.name ?? isoCode
    }

    static func flagEmoji(for isoCode: String) -> String {
        let uppercased = isoCode.uppercased()
        guard uppercased.count == 2 else { return "" }
        let scalars = uppercased.unicodeScalars.compactMap { scalar -> UnicodeScalar? in
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            return UnicodeScalar(127397 + Int(scalar.value))
        }
        guard scalars.count == 2 else { return "" }
        return String(String.UnicodeScalarView(scalars))
    }

    static func normalizedName(_ name: String) -> String {
        name
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: "and")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func classify(countryName: String) -> Classification {
        let normalized = normalizedName(countryName)
        guard !normalized.isEmpty else { return .historical }

        // Check explicit historical/dead entities BEFORE modern lookups so entries like
        // "Canada - Newfoundland", "German States - Bavaria", "USSR", "French Colonies"
        // are tracked accurately as historical/dead philatelic entities.
        if isKnownHistoricalEntity(normalizedName: normalized) {
            return .historical
        }

        if let isoCode = resolveModernISOCode(normalizedName: normalized) {
            return .modern(isoCode: isoCode)
        }

        return .historical
    }

    static func historicalMetadata(for rawCountryName: String) -> HistoricalEntityMetadata? {
        let normalized = normalizedName(rawCountryName)

        if let exact = historicalEntitiesCatalog[normalized] {
            return exact
        }

        for (keyword, meta) in historicalKeywordRules {
            if normalized.contains(keyword) {
                return meta
            }
        }

        // Handle "Parent Country - Sub-entity" format used in stampdata.db (e.g. "Canada - Newfoundland",
        // "India - Feudatory States - Hyderabad", "German States - Oldenburg")
        let dashParts = rawCountryName.components(separatedBy: " - ")
        if let firstPart = dashParts.first {
            let parentNorm = normalizedName(firstPart)
            if let isoCode = resolveModernISOCode(normalizedName: parentNorm) {
                return HistoricalEntityMetadata(modernRegionCode: isoCode, coordinate: centerCoordinate(for: isoCode))
            }
            if parentNorm.contains("german") {
                return HistoricalEntityMetadata(modernRegionCode: "DE", coordinate: centerCoordinate(for: "DE"))
            }
            if parentNorm.contains("italian") {
                return HistoricalEntityMetadata(modernRegionCode: "IT", coordinate: centerCoordinate(for: "IT"))
            }
            if parentNorm.contains("french") {
                return HistoricalEntityMetadata(modernRegionCode: "FR", coordinate: centerCoordinate(for: "FR"))
            }
            if parentNorm.contains("british") {
                return HistoricalEntityMetadata(modernRegionCode: "GB", coordinate: centerCoordinate(for: "GB"))
            }
        }

        return nil
    }

    private static func isKnownHistoricalEntity(normalizedName normalized: String) -> Bool {
        if historicalEntitiesCatalog[normalized] != nil {
            return true
        }
        for marker in historicalPhraseMarkers where normalized.contains(marker) {
            return true
        }
        return false
    }

    private static let historicalPhraseMarkers: [String] = [
        "colonies", "colony", "protectorate", "feudatory", "convention states",
        "german states", "italian states", "offices abroad", "expeditionary",
        "soviet", "ussr", "third reich", "german empire", "russian empire",
        "ottoman", "austria hungary", "austro hungarian", "czechoslovakia",
        "yugoslavia", "bohemia and moravia", "newfoundland", "bavaria",
        "prussia", "wurttemberg", "hanover", "heligoland", "danzig", "saar",
        "rhodesia", "biafra", "katanga", "ceylon", "indochina", "manchukuo",
        "ryukyu", "canal zone", "confederate", "gold coast", "nyasaland",
        "tanganyika", "zanzibar", "bechuanaland", "basutoland", "straits settlements",
        "sarawak", "north borneo", "labuan", "british guiana", "british honduras",
        "tannu tuva", "fiume", "trieste", "danish west indies", "netherlands indies",
        "dutch east indies", "portuguese india", "spanish sahara", "spanish guinea",
        "east germany", "west germany", "ddr", "south vietnam", "north vietnam",
        "south yemen", "north yemen", "united arab republic", "south west africa",
        "transvaal", "orange free state", "cape of good hope", "bophuthatswana",
        "transkei", "ciskei", "belgian congo", "french equatorial", "french west africa",
        "italian east africa", "papal states", "two sicilies", "sardinia", "tuscany",
        "new brunswick", "nova scotia", "prince edward island", "tasmania",
        "new south wales", "queensland", "western australia", "south australia",
        "new hebrides", "gilbert and ellice", "palestine mandate", "siam", "abyssinia"
    ]

    private static let historicalEntitiesCatalog: [String: HistoricalEntityMetadata] = [
        normalizedName("Bavaria"): .init(modernRegionCode: "DE", coordinate: .init(lon: 11.58, lat: 48.14)),
        normalizedName("German States - Bavaria"): .init(modernRegionCode: "DE", coordinate: .init(lon: 11.58, lat: 48.14)),
        normalizedName("Prussia"): .init(modernRegionCode: "DE", coordinate: .init(lon: 13.40, lat: 52.52)),
        normalizedName("German States - Prussia"): .init(modernRegionCode: "DE", coordinate: .init(lon: 13.40, lat: 52.52)),
        normalizedName("Saxony"): .init(modernRegionCode: "DE", coordinate: .init(lon: 13.74, lat: 51.05)),
        normalizedName("Wurttemberg"): .init(modernRegionCode: "DE", coordinate: .init(lon: 9.18, lat: 48.78)),
        normalizedName("Hanover"): .init(modernRegionCode: "DE", coordinate: .init(lon: 9.73, lat: 52.37)),
        normalizedName("Baden"): .init(modernRegionCode: "DE", coordinate: .init(lon: 8.40, lat: 49.01)),
        normalizedName("Heligoland"): .init(modernRegionCode: "DE", coordinate: .init(lon: 7.89, lat: 54.18)),
        normalizedName("Saar"): .init(modernRegionCode: "DE", coordinate: .init(lon: 6.99, lat: 49.24)),
        normalizedName("Danzig"): .init(modernRegionCode: "PL", coordinate: .init(lon: 18.65, lat: 54.35)),
        normalizedName("East Germany"): .init(modernRegionCode: "DE", coordinate: .init(lon: 13.40, lat: 52.52)),
        normalizedName("DDR"): .init(modernRegionCode: "DE", coordinate: .init(lon: 13.40, lat: 52.52)),
        normalizedName("West Germany"): .init(modernRegionCode: "DE", coordinate: .init(lon: 7.10, lat: 50.73)),
        normalizedName("German Empire"): .init(modernRegionCode: "DE", coordinate: .init(lon: 10.50, lat: 51.14)),
        normalizedName("Third Reich"): .init(modernRegionCode: "DE", coordinate: .init(lon: 10.50, lat: 51.14)),
        normalizedName("Newfoundland"): .init(modernRegionCode: "CA", coordinate: .init(lon: -55.66, lat: 48.55)),
        normalizedName("Canada - Newfoundland"): .init(modernRegionCode: "CA", coordinate: .init(lon: -55.66, lat: 48.55)),
        normalizedName("New Brunswick"): .init(modernRegionCode: "CA", coordinate: .init(lon: -66.46, lat: 46.57)),
        normalizedName("Nova Scotia"): .init(modernRegionCode: "CA", coordinate: .init(lon: -63.58, lat: 44.65)),
        normalizedName("Prince Edward Island"): .init(modernRegionCode: "CA", coordinate: .init(lon: -63.13, lat: 46.24)),
        normalizedName("Confederate States"): .init(modernRegionCode: "US", coordinate: .init(lon: -84.39, lat: 33.75)),
        normalizedName("Confederate States of America"): .init(modernRegionCode: "US", coordinate: .init(lon: -84.39, lat: 33.75)),
        normalizedName("Canal Zone"): .init(modernRegionCode: "PA", coordinate: .init(lon: -79.55, lat: 9.08)),
        normalizedName("Hawaii"): .init(modernRegionCode: "US", coordinate: .init(lon: -157.86, lat: 21.31)),
        normalizedName("USSR"): .init(modernRegionCode: "RU", coordinate: .init(lon: 37.62, lat: 55.75)),
        normalizedName("Soviet Union"): .init(modernRegionCode: "RU", coordinate: .init(lon: 37.62, lat: 55.75)),
        normalizedName("Russian Empire"): .init(modernRegionCode: "RU", coordinate: .init(lon: 30.36, lat: 59.93)),
        normalizedName("RSFSR"): .init(modernRegionCode: "RU", coordinate: .init(lon: 37.62, lat: 55.75)),
        normalizedName("Yugoslavia"): .init(modernRegionCode: "RS", coordinate: .init(lon: 20.46, lat: 44.81)),
        normalizedName("Czechoslovakia"): .init(modernRegionCode: "CZ", coordinate: .init(lon: 14.43, lat: 50.08)),
        normalizedName("Bohemia and Moravia"): .init(modernRegionCode: "CZ", coordinate: .init(lon: 14.43, lat: 50.08)),
        normalizedName("Austria Hungary"): .init(modernRegionCode: "AT", coordinate: .init(lon: 16.37, lat: 48.21)),
        normalizedName("Ottoman Empire"): .init(modernRegionCode: "TR", coordinate: .init(lon: 28.98, lat: 41.01)),
        normalizedName("French Colonies"): .init(modernRegionCode: "FR", coordinate: .init(lon: 2.35, lat: 48.86)),
        normalizedName("French Indochina"): .init(modernRegionCode: "VN", coordinate: .init(lon: 105.85, lat: 21.03)),
        normalizedName("Indochina"): .init(modernRegionCode: "VN", coordinate: .init(lon: 105.85, lat: 21.03)),
        normalizedName("Italian Colonies"): .init(modernRegionCode: "IT", coordinate: .init(lon: 12.50, lat: 41.90)),
        normalizedName("Rhodesia"): .init(modernRegionCode: "ZW", coordinate: .init(lon: 31.05, lat: -17.83)),
        normalizedName("Southern Rhodesia"): .init(modernRegionCode: "ZW", coordinate: .init(lon: 31.05, lat: -17.83)),
        normalizedName("Northern Rhodesia"): .init(modernRegionCode: "ZM", coordinate: .init(lon: 28.28, lat: -15.42)),
        normalizedName("Rhodesia and Nyasaland"): .init(modernRegionCode: "ZW", coordinate: .init(lon: 30.0, lat: -16.5)),
        normalizedName("Biafra"): .init(modernRegionCode: "NG", coordinate: .init(lon: 7.50, lat: 5.50)),
        normalizedName("Ceylon"): .init(modernRegionCode: "LK", coordinate: .init(lon: 80.77, lat: 7.87)),
        normalizedName("Gold Coast"): .init(modernRegionCode: "GH", coordinate: .init(lon: -0.19, lat: 5.56)),
        normalizedName("Tanganyika"): .init(modernRegionCode: "TZ", coordinate: .init(lon: 35.75, lat: -6.17)),
        normalizedName("Zanzibar"): .init(modernRegionCode: "TZ", coordinate: .init(lon: 39.20, lat: -6.16)),
        normalizedName("British Guiana"): .init(modernRegionCode: "GY", coordinate: .init(lon: -58.16, lat: 6.80)),
        normalizedName("British Honduras"): .init(modernRegionCode: "BZ", coordinate: .init(lon: -88.50, lat: 17.19)),
        normalizedName("Manchukuo"): .init(modernRegionCode: "CN", coordinate: .init(lon: 125.32, lat: 43.88)),
        normalizedName("Ryukyu Islands"): .init(modernRegionCode: "JP", coordinate: .init(lon: 127.68, lat: 26.21)),
        normalizedName("Straits Settlements"): .init(modernRegionCode: "SG", coordinate: .init(lon: 103.82, lat: 1.35)),
        normalizedName("Malaya"): .init(modernRegionCode: "MY", coordinate: .init(lon: 101.69, lat: 3.14)),
        normalizedName("Sarawak"): .init(modernRegionCode: "MY", coordinate: .init(lon: 110.36, lat: 1.55)),
        normalizedName("North Borneo"): .init(modernRegionCode: "MY", coordinate: .init(lon: 116.07, lat: 5.98)),
        normalizedName("Tannu Tuva"): .init(modernRegionCode: "RU", coordinate: .init(lon: 94.45, lat: 51.72)),
        normalizedName("Persia"): .init(modernRegionCode: "IR", coordinate: .init(lon: 51.39, lat: 35.69)),
        normalizedName("Siam"): .init(modernRegionCode: "TH", coordinate: .init(lon: 100.50, lat: 13.75)),
        normalizedName("Abyssinia"): .init(modernRegionCode: "ET", coordinate: .init(lon: 38.74, lat: 9.03)),
        normalizedName("Fiume"): .init(modernRegionCode: "HR", coordinate: .init(lon: 14.44, lat: 45.33)),
        normalizedName("Trieste"): .init(modernRegionCode: "IT", coordinate: .init(lon: 13.78, lat: 45.65)),
        normalizedName("South Vietnam"): .init(modernRegionCode: "VN", coordinate: .init(lon: 106.70, lat: 10.78)),
        normalizedName("North Vietnam"): .init(modernRegionCode: "VN", coordinate: .init(lon: 105.85, lat: 21.03)),
        normalizedName("South West Africa"): .init(modernRegionCode: "NA", coordinate: .init(lon: 17.08, lat: -22.56)),
        normalizedName("Belgian Congo"): .init(modernRegionCode: "CD", coordinate: .init(lon: 21.76, lat: -4.04)),
        normalizedName("Netherlands Indies"): .init(modernRegionCode: "ID", coordinate: .init(lon: 106.85, lat: -6.21)),
        normalizedName("Dutch East Indies"): .init(modernRegionCode: "ID", coordinate: .init(lon: 106.85, lat: -6.21)),
        normalizedName("Tasmania"): .init(modernRegionCode: "AU", coordinate: .init(lon: 146.81, lat: -42.04)),
        normalizedName("New South Wales"): .init(modernRegionCode: "AU", coordinate: .init(lon: 151.21, lat: -33.87)),
        normalizedName("Victoria"): .init(modernRegionCode: "AU", coordinate: .init(lon: 144.96, lat: -37.81)),
        normalizedName("Queensland"): .init(modernRegionCode: "AU", coordinate: .init(lon: 153.03, lat: -27.47))
    ]

    private static let historicalKeywordRules: [(String, HistoricalEntityMetadata)] = [
        ("bavaria", .init(modernRegionCode: "DE", coordinate: .init(lon: 11.58, lat: 48.14))),
        ("prussia", .init(modernRegionCode: "DE", coordinate: .init(lon: 13.40, lat: 52.52))),
        ("newfoundland", .init(modernRegionCode: "CA", coordinate: .init(lon: -55.66, lat: 48.55))),
        ("soviet", .init(modernRegionCode: "RU", coordinate: .init(lon: 37.62, lat: 55.75))),
        ("ussr", .init(modernRegionCode: "RU", coordinate: .init(lon: 37.62, lat: 55.75))),
        ("yugoslavia", .init(modernRegionCode: "RS", coordinate: .init(lon: 20.46, lat: 44.81))),
        ("czechoslovakia", .init(modernRegionCode: "CZ", coordinate: .init(lon: 14.43, lat: 50.08))),
        ("rhodesia", .init(modernRegionCode: "ZW", coordinate: .init(lon: 31.05, lat: -17.83))),
        ("french colonies", .init(modernRegionCode: "FR", coordinate: .init(lon: 2.35, lat: 48.86))),
        ("french equatorial", .init(modernRegionCode: "CG", coordinate: .init(lon: 15.27, lat: -4.27))),
        ("french west africa", .init(modernRegionCode: "SN", coordinate: .init(lon: -17.44, lat: 14.69))),
        ("indochina", .init(modernRegionCode: "VN", coordinate: .init(lon: 105.85, lat: 21.03))),
        ("italian colonies", .init(modernRegionCode: "IT", coordinate: .init(lon: 12.50, lat: 41.90))),
        ("italian east africa", .init(modernRegionCode: "ET", coordinate: .init(lon: 38.74, lat: 9.03))),
        ("german states", .init(modernRegionCode: "DE", coordinate: .init(lon: 10.50, lat: 51.14))),
        ("italian states", .init(modernRegionCode: "IT", coordinate: .init(lon: 12.50, lat: 42.50))),
        ("feudatory", .init(modernRegionCode: "IN", coordinate: .init(lon: 78.96, lat: 20.59))),
        ("convention states", .init(modernRegionCode: "IN", coordinate: .init(lon: 76.78, lat: 30.73))),
        ("confederate", .init(modernRegionCode: "US", coordinate: .init(lon: -84.39, lat: 33.75))),
        ("ottoman", .init(modernRegionCode: "TR", coordinate: .init(lon: 28.98, lat: 41.01))),
        ("austria hungary", .init(modernRegionCode: "AT", coordinate: .init(lon: 16.37, lat: 48.21))),
        ("canal zone", .init(modernRegionCode: "PA", coordinate: .init(lon: -79.55, lat: 9.08)))
    ]

    private static let isoLookupTable: [String: String] = {
        var table: [String: String] = [:]

        let locales = [Locale(identifier: "en_US"), Locale(identifier: "fr_FR"), Locale.autoupdatingCurrent]
        for region in Locale.Region.isoRegions {
            let code = region.identifier.uppercased()
            guard code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { continue }
            for locale in locales {
                if let localized = locale.localizedString(forRegionCode: code) {
                    let key = normalizedName(localized)
                    if !key.isEmpty && table[key] == nil {
                        table[key] = code
                    }
                }
            }
        }

        let overrides: [String: String] = [
            "Great Britain": "GB",
            "United Kingdom": "GB",
            "UK": "GB",
            "England": "GB",
            "Scotland": "GB",
            "Wales": "GB",
            "Northern Ireland": "GB",
            "United States": "US",
            "United States of America": "US",
            "USA": "US",
            "U.S.A.": "US",
            "U.S.": "US",
            "Etats Unis": "US",
            "Vatican City": "VA",
            "Vatican": "VA",
            "Holy See": "VA",
            "Russia": "RU",
            "Russian Federation": "RU",
            "South Korea": "KR",
            "Republic of Korea": "KR",
            "Korea South": "KR",
            "North Korea": "KP",
            "DPRK": "KP",
            "Korea North": "KP",
            "Czech Republic": "CZ",
            "Czechia": "CZ",
            "Iran": "IR",
            "Iran Persia until 1935": "IR",
            "Syria": "SY",
            "Vietnam": "VN",
            "Viet Nam": "VN",
            "Laos": "LA",
            "Moldova": "MD",
            "Tanzania": "TZ",
            "Venezuela": "VE",
            "Bolivia": "BO",
            "Brunei": "BN",
            "Burma": "MM",
            "Myanmar": "MM",
            "China": "CN",
            "Peoples Republic of China": "CN",
            "PRC": "CN",
            "Taiwan": "TW",
            "Republic of China": "TW",
            "Ivory Coast": "CI",
            "Cote d Ivoire": "CI",
            "Cape Verde": "CV",
            "Cabo Verde": "CV",
            "Swaziland": "SZ",
            "Eswatini": "SZ",
            "Macedonia": "MK",
            "North Macedonia": "MK",
            "East Timor": "TL",
            "Timor Leste": "TL",
            "Democratic Republic of the Congo": "CD",
            "DR Congo": "CD",
            "Congo Kinshasa": "CD",
            "Republic of the Congo": "CG",
            "Congo Brazzaville": "CG",
            "Congo": "CG",
            "Micronesia": "FM",
            "Palestine": "PS",
            "State of Palestine": "PS",
            "Turkey": "TR",
            "Turkiye": "TR",
            "Holland": "NL",
            "The Netherlands": "NL",
            "Eire": "IE",
            "Deutschland": "DE",
            "Bundesrepublik Deutschland": "DE",
            "Helvetia": "CH",
            "Suisse": "CH",
            "Osterreich": "AT",
            "Sverige": "SE",
            "Norge": "NO",
            "Danmark": "DK",
            "Suomi": "FI",
            "Espana": "ES",
            "Italia": "IT",
            "Belgique": "BE",
            "Belgie": "BE",
            "Polska": "PL",
            "Magyarorszag": "HU",
            "Nippon": "JP",
            "Bharat": "IN",
            "Brasil": "BR",
            "Republique Francaise": "FR",
            "French Republic": "FR",
            "Saint Kitts and Nevis": "KN",
            "St Kitts and Nevis": "KN",
            "Saint Lucia": "LC",
            "St Lucia": "LC",
            "Saint Vincent and the Grenadines": "VC",
            "St Vincent and the Grenadines": "VC",
            "Trinidad and Tobago": "TT",
            "Antigua and Barbuda": "AG",
            "Bosnia and Herzegovina": "BA",
            "Sao Tome and Principe": "ST",
            "Hong Kong": "HK",
            "Macau": "MO",
            "Macao": "MO",
            "Kosovo": "XK"
        ]

        for (alias, code) in overrides {
            table[normalizedName(alias)] = code
        }

        return table
    }()

    private static func resolveModernISOCode(normalizedName normalized: String) -> String? {
        if let exact = isoLookupTable[normalized] {
            return exact
        }
        return nil
    }

    private struct GeoJSONBundle: Decodable {
        struct CountryEntry: Decodable {
            let code: String
            let name: String
            let continent: String
            let center: [Double]
            let polygons: [[[Double]]]
        }
        let countries: [CountryEntry]
    }

    private static func loadShapes() -> [WorldCountryShape] {
        guard let url = Bundle.main.url(forResource: "world_countries", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(GeoJSONBundle.self, from: data) else {
            return []
        }

        return decoded.countries.compactMap { entry in
            guard entry.center.count == 2 else { return nil }
            let rings: [[WorldMapGeoCoordinate]] = entry.polygons.compactMap { ring in
                let coords: [WorldMapGeoCoordinate] = ring.compactMap { pair in
                    guard pair.count == 2 else { return nil }
                    return WorldMapGeoCoordinate(lon: pair[0], lat: pair[1])
                }
                return coords.count >= 3 ? coords : nil
            }
            guard !rings.isEmpty else { return nil }
            return WorldCountryShape(
                code: entry.code,
                name: entry.name,
                continent: entry.continent,
                center: WorldMapGeoCoordinate(lon: entry.center[0], lat: entry.center[1]),
                polygons: rings
            )
        }
    }
}

// The interactive map and the print layout use the same projection, outlines
// and offsets for historical issuers that share a location.
extension WorldMapSnapshot {
    func projectedPoint(for coordinate: WorldMapGeoCoordinate, in mapRect: CGRect) -> CGPoint {
        let relative = WorldMapCatalog.project(coordinate, in: mapRect.size)
        return CGPoint(x: mapRect.minX + relative.x, y: mapRect.minY + relative.y)
    }

    func projectedPath(for shape: WorldCountryShape, in mapRect: CGRect) -> CGPath {
        let path = CGMutablePath()
        for ring in shape.polygons {
            guard let first = ring.first else { continue }
            path.move(to: projectedPoint(for: first, in: mapRect))
            for coord in ring.dropFirst() {
                path.addLine(to: projectedPoint(for: coord, in: mapRect))
            }
            path.closeSubpath()
        }
        return path
    }

    func projectedGlobeOutline(in mapRect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let latSteps = stride(from: -84.0, through: 84.0, by: 4.0)
        var started = false
        for lat in latSteps {
            let pt = projectedPoint(for: .init(lon: -180, lat: lat), in: mapRect)
            if !started {
                path.move(to: pt)
                started = true
            } else {
                path.addLine(to: pt)
            }
        }
        for lat in latSteps.reversed() {
            path.addLine(to: projectedPoint(for: .init(lon: 180, lat: lat), in: mapRect))
        }
        path.closeSubpath()
        return path
    }

    func diamondPath(centeredAt center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x, y: center.y - radius))
        path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        path.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        path.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        path.closeSubpath()
        return path
    }

    struct HistoricalMarker {
        let issuer: String
        let coordinate: WorldMapGeoCoordinate
        let flag: CGImage?
    }

    // Limit each issuer to one marker. Its details still show every matched period.
    var historicalMarkers: [HistoricalMarker] {
        historicalEntities.compactMap { entity in
            guard let coordinate = entity.coordinate else { return nil }
            return HistoricalMarker(issuer: entity.rawCountryName, coordinate: coordinate,
                                    flag: HistoricalFlags.mapImage(for: entity)?.cgImage)
        }
    }

    struct PlacedHistoricalPin {
        let marker: HistoricalMarker
        let anchor: CGPoint
        let frame: CGRect

        var point: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    }

    // Search the closest free space first. Offsets are in flag widths, so the
    // same arrangement works on paper and separates naturally as the user zooms.
    private static let pinOffsets: [CGPoint] = {
        var points: [CGPoint] = []
        for y in -20...20 {
            for x in -20...20 {
                points.append(CGPoint(x: CGFloat(x) / 3, y: CGFloat(y) / 3))
            }
        }
        return points.sorted { hypot($0.x, $0.y) < hypot($1.x, $1.y) }
    }()

    func placedHistoricalPins(_ markers: [HistoricalMarker], in mapRect: CGRect,
                              flagWidth: CGFloat, microstateRadius: CGFloat,
                              visibleRect: CGRect? = nil, avoiding controls: CGRect? = nil) -> [PlacedHistoricalPin] {
        guard !markers.isEmpty, flagWidth > 0 else { return [] }
        let anchors = markers.map { projectedPoint(for: $0.coordinate, in: mapRect) }
        let gap = flagWidth * 0.16
        let bounds = visibleRect.map { mapRect.intersection($0.insetBy(dx: gap, dy: gap)) } ?? mapRect
        var occupied = WorldMapCatalog.microstatePins.compactMap { pin -> CGRect? in
            guard modernCountries[pin.code] != nil else { return nil }
            let point = projectedPoint(for: pin.coordinate, in: mapRect)
            return CGRect(origin: point, size: .zero).insetBy(dx: -microstateRadius, dy: -microstateRadius)
        }
        if let controls { occupied.append(controls) }
        var pins: [PlacedHistoricalPin] = []
        for (index, marker) in markers.enumerated() {
            let anchor = anchors[index]
            if let visibleRect, !visibleRect.contains(anchor) { continue }
            let width = flagWidth * (marker.flag == nil ? 0.55 : 1)
            let height = marker.flag.map { width * CGFloat($0.height) / CGFloat($0.width) } ?? width
            let centered = CGRect(x: anchor.x - width / 2, y: anchor.y - height / 2, width: width, height: height)
            var frame = centered
            for offset in Self.pinOffsets {
                let candidate = centered.offsetBy(dx: offset.x * flagWidth, dy: offset.y * flagWidth)
                let padded = candidate.insetBy(dx: -gap, dy: -gap)
                guard bounds.contains(candidate), !occupied.contains(where: { $0.intersects(padded) }) else { continue }
                // Keep the geographic points visible when a cluster fans out.
                if anchors.indices.contains(where: { ($0 != index || offset != .zero) && padded.contains(anchors[$0]) }) {
                    continue
                }
                // Prefer a clear line back to the location if another flag is in the way.
                if frame == centered { frame = candidate }
                let midpoint = CGPoint(x: (anchor.x + candidate.midX) / 2, y: (anchor.y + candidate.midY) / 2)
                if hypot(offset.x, offset.y) > 1, occupied.contains(where: { $0.contains(midpoint) }) {
                    if hypot(offset.x, offset.y) > 1.75 { break }
                    continue
                }
                frame = candidate
                break
            }
            occupied.append(frame)
            pins.append(PlacedHistoricalPin(marker: marker, anchor: anchor, frame: frame))
        }
        return pins
    }

    func drawHistoricalPins(_ pins: [PlacedHistoricalPin], in cg: CGContext, selection: WorldMapSelection?) {
        guard !pins.isEmpty else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        let ink = UIColor(white: 0.06, alpha: 0.78).cgColor
        let orange = UIColor(red: 1, green: 0.55, blue: 0.1, alpha: 1).cgColor
        let white = UIColor.white.cgColor
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        // Paint leaders first, underneath every marker.
        for pin in pins where !pin.frame.contains(pin.anchor) {
            let line = pin.frame.width / (pin.marker.flag == nil ? 10 : 18)
            cg.setStrokeColor(ink)
            cg.setLineWidth(line * 1.8)
            cg.strokeLineSegments(between: [pin.anchor, pin.point])
            cg.setStrokeColor(white)
            cg.setLineWidth(line * 0.8)
            cg.strokeLineSegments(between: [pin.anchor, pin.point])
            cg.setFillColor(orange)
            cg.fillEllipse(in: CGRect(origin: pin.anchor, size: .zero).insetBy(dx: -line * 1.35, dy: -line * 1.35))
        }
        for pin in pins {
            let selected = selection == .historical(pin.marker.issuer)
            let frame = pin.frame
            guard let flag = pin.marker.flag else {
                cg.setFillColor(orange)
                cg.setStrokeColor(white)
                cg.setLineWidth(frame.width * (selected ? 0.24 : 0.1))
                cg.addPath(diamondPath(centeredAt: pin.point, radius: frame.width / 2))
                cg.drawPath(using: .fillStroke)
                continue
            }
            let unit = frame.width / 18
            let outline = CGPath(roundedRect: frame, cornerWidth: unit, cornerHeight: unit, transform: nil)
            cg.setStrokeColor(ink)
            cg.setLineWidth(unit * (selected ? 5 : 3))
            cg.addPath(outline)
            cg.strokePath()
            cg.setStrokeColor(selected ? orange : white)
            cg.setLineWidth(unit * (selected ? 3.6 : 1.6))
            cg.addPath(outline)
            cg.strokePath()
            cg.saveGState()
            cg.addPath(outline)
            cg.clip()
            // The map's Y axis points down, while CGImage uses a lower-left origin.
            cg.translateBy(x: frame.minX, y: frame.maxY)
            cg.scaleBy(x: 1, y: -1)
            cg.draw(flag, in: CGRect(origin: .zero, size: frame.size))
            cg.restoreGState()
        }
    }
}
