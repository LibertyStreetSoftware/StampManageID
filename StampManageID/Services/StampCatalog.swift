import Foundation
import SQLite3
import UIKit

/// The bundled catalog is independent of the writable collection in Documents.
/// Each scan opens its own read-only connection, including concurrent bulk scans.
enum StampCatalog {
    private static var bundledURL: URL? {
        Bundle.main.url(forResource: "cerveau", withExtension: "db")
    }

    private static func read<T>(_ url: URL?, _ body: (OpaquePointer) -> T?) -> T? {
        guard let url else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else { return nil }
        return body(db)
    }

    static func countryNames() -> [String]? {
        read(bundledURL) { db in
            let sql = """
                SELECT DISTINCT trim(CountryName) AS name FROM Countries
                WHERE trim(CountryName) != '' ORDER BY name COLLATE NOCASE
                """
            var query: OpaquePointer?
            defer { sqlite3_finalize(query) }
            guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return nil }
            var names = [String]()
            while true {
                let status = sqlite3_step(query)
                if status == SQLITE_DONE { return names.isEmpty ? nil : names }
                guard status == SQLITE_ROW else { return nil }
                names.append(String(cString: sqlite3_column_text(query, 0)))
            }
        }
    }

    /// Editing an existing stamp should never silently change the collector's number.
    static func suggestions(for stamp: StampIdentification, frontURL: URL? = nil,
                            frontImage: UIImage? = nil) async -> ScottMatch? {
        let front = frontURL.flatMap {
            try? ImageStorage.jpegData(from: $0, maxDimension: 1200, compressionQuality: 0.68)
        } ?? frontImage.flatMap {
            try? ImageStorage.jpegData(for: $0, maxDimension: 1200, compressionQuality: 0.68)
        }
        guard let match = resolve([stamp], front: front).first?.scottMatch else { return nil }
        return ScottMatch(originalNumber: stamp.scottMatch?.originalNumber,
                          recommendedNumber: match.recommendedNumber, candidates: match.candidates,
                          visualNumber: match.visualNumber)
    }

    static func resolve(
        _ stamps: [StampIdentification],
        front: Data?,
        hasReverse: Bool = false,
        database: URL? = bundledURL,
        useVisual: Bool = true
    ) -> [StampIdentification] {
        guard !stamps.isEmpty else { return stamps }
        let singleFront = stamps.count == 1 ? front : nil
        // The visual index contains row IDs from the bundled, read-only catalog only.
        let canUsePhotos = useVisual && singleFront?.isEmpty == false && database == bundledURL
        return read(database) { db in
            stamps.map { stamp in
                guard !stamp.isPostalStationery,
                      let country = issuer(stamp, db: db) else { return stamp }
                var photos: [StampVisualMatcher.Entry]? = canUsePhotos ? [] : nil
                let text = lookup(stamp, country: country, db: db, front: singleFront,
                                  hasReverse: hasReverse && stamps.count == 1, photos: &photos)
                var resolved = text
                if let photos, !photos.isEmpty, let singleFront, !Task.isCancelled {
                    let face = observedFace(stamp, country: country)
                    resolved = StampVisualMatcher.resolve(photos, front: singleFront, stamp: stamp,
                                                          face: face, year: issueYear(stamp.year), text: text) { number in
                        catalogFace(number, country: country, db: db)
                    }
                }
                guard let match = resolved else { return stamp }
                var result = stamp
                result.scottMatch = match
                result.scottNumber = match.recommendedNumber ?? stamp.scottNumber
                return result
            }
        } ?? stamps
    }

    private struct Issuer {
        let id: Int32
        let name: String

        // StampManage uses both d and p for historical pence. In other catalogs
        // these letters can stand for entirely different currencies.
        func usesOldPence(year: String) -> Bool {
            switch name {
            case "Great Britain", "Ireland", "Falkland Islands":
                return Int(year.prefix(4)).map { $0 < 1971 } ?? false
            case "Australia", "New Zealand", "Canada", "Jamaica", "Bermuda", "Ceylon",
                 "South Africa", "Nigeria", "Rhodesia", "Southern Rhodesia", "Northern Rhodesia",
                 "Nyasaland Protectorate", "Gold Coast", "Sierra Leone", "Mauritius", "Fiji",
                 "Bahamas", "Barbados", "Grenada", "British Honduras", "Trinidad and Tobago": return true
            default: return name.hasPrefix("Canada - ") || name.hasPrefix("Australian States - ")
            }
        }
    }

    private static let northKorea = "Korea, Democratic People's Republic of (North Korea)"
    private static let mainlandChina = "China, Peoples Republic Of"
    private static let historicChina = "China (1878-1949) & ROC Taiwan"

    // Resolve whole names only. A partial match on "Canada", for example, would
    // send a colonial issue to a different numbering system.
    private static func catalogName(_ stamp: StampIdentification) -> String {
        let trimmed = stamp.country.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let key = trimmed.lowercased().replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "&", with: " and ")
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let year = issueYear(stamp.year)
        let legend = stamp.textOnStamp.filter { !$0.isWhitespace }
        switch key {
        case "nippon", "nihon", "empire of japan", "imperial japan", "japan empire", "japan nippon",
             "日本", "日本国", "日本郵便", "大日本帝國", "大日本帝国": return "Japan"
        case "north korea", "dprk", "dpr korea", "korea north", "democratic peoples republic of korea",
             "north korea dprk", "democratic peoples republic of korea north korea",
             "north korea democratic peoples republic of korea", "조선민주주의인민공화국", "조선우표":
            return northKorea
        case "south korea", "republic of korea", "korea south", "korea republic of", "rok",
             "south korea republic of korea", "republic of korea south korea", "대한민국", "대한제국",
             "korean empire", "empire of korea", "korea korean empire":
            return "Korea"
        case "korea":
            if legend.contains("조선민주주의인민공화국") || legend.contains("조선우표") || legend.contains("조선우편") {
                return northKorea
            }
            if legend.contains("대한민국") || (year ?? Int.max) < 1948 { return "Korea" }
            return ""
        case "prc", "pr china", "china prc", "peoples republic of china", "china peoples republic",
             "china peoples republic of china", "china prc peoples republic of china",
             "china peoples republic of", "china pr", "peoples republic of china prc",
             "中华人民共和国", "中国人民邮政", "中国邮政":
            return mainlandChina
        case "roc", "republic of china", "china republic of", "republic of china taiwan",
             "china republic of china", "china imperial china", "china qing dynasty imperial china",
             "taiwan republic of china", "taiwan roc", "china taiwan", "imperial china", "chinese empire",
             "qing dynasty", "china empire", "china qing dynasty", "中華民國", "中华民国", "大清": return historicChina
        case "taiwan", "臺灣", "台灣", "台湾":
            // The separate Formosa catalog covers transitional issues of 1945–50.
            if let year, year >= 1951 { return historicChina }
            if let year, (1945...1950).contains(year) { return "Taiwan (Formosa)" }
            return ""
        case "china", "中国", "中國":
            let prc = ["中国人民邮政", "中國人民郵政", "中国邮政", "中华人民共和国"].contains(where: legend.contains)
            let roc = ["中華民國", "中华民国", "大清郵政", "大清邮政", "IMPERIALCHINESEPOST",
                       "CHINESEIMPERIALPOST"].contains(where: legend.uppercased().contains)
            guard prc != roc else { return "" }
            return prc ? mainlandChina : historicChina
        case "usa", "us", "united states of america": return "United States"
        // StampManage files Soviet issues under Russia. Match the whole issuer
        // name so a Soviet republic or an occupation is not folded into it.
        case "ussr", "ссср", "soviet union", "union of soviet socialist republics",
             "soviet union ussr", "ussr soviet union": return "Russia"
        case "uk", "gb", "united kingdom", "united kingdom of great britain and northern ireland":
            return "Great Britain"
        case "dominion of newfoundland", "colony of newfoundland": return "Canada - Newfoundland"
        case "pei": return "Canada - Prince Edward Island"
        default: break
        }
        var province = key
        if key.hasPrefix("canada ") { province.removeFirst("canada ".count) }
        if key.hasSuffix(" canada") { province = String(key.dropLast(" canada".count)) }
        switch province {
        case "newfoundland", "new brunswick", "nova scotia", "prince edward island":
            return "Canada - " + province
        case "british columbia", "vancouver island", "british columbia and vancouver island",
             "vancouver island and british columbia", "colony of vancouver island",
             "british columbia vancouver island", "vancouver island british columbia":
            return "Canada - British Columbia and Vancouver Island"
        default: break
        }
        switch key {
        case "new south wales", "queensland", "tasmania", "south australia", "western australia":
            return "Australian States - " + key
        case "victoria australia", "australia victoria": return "Australian States - Victoria"
        default: return postalIssuer(key) ?? trimmed
        }
    }

    private static func issuer(_ stamp: StampIdentification, db: OpaquePointer) -> Issuer? {
        let key = catalogName(stamp)
        guard !key.isEmpty else { return nil }
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        let sql = "SELECT CountryID, trim(CountryName) FROM Countries WHERE trim(CountryName) = ? COLLATE NOCASE"
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return nil }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(query, 1, key, -1, transient) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW else { return nil }
        let result = Issuer(id: sqlite3_column_int(query, 0), name: String(cString: sqlite3_column_text(query, 1)))
        return sqlite3_step(query) == SQLITE_DONE ? result : nil
    }

    private struct Ranked {
        let candidate: ScottMatch.Candidate
        let score: Int
        let strong: Bool
    }

    // Only use a contradictory face value when the printed amount is visible
    // and the proposed number has one unambiguous value in the same currency.
    private static func contradictsFace(_ number: String, face: String, inscription: String,
                                        country: Issuer, db: OpaquePointer) -> Bool {
        let amount = face.prefix(while: \.isNumber)
        let unit = face.dropFirst(amount.count)
        guard !number.isEmpty, !amount.isEmpty, unit.count == 1, unit.allSatisfy(\.isLetter),
              inscription.split(whereSeparator: { !$0.isNumber }).contains(amount) else { return false }
        guard let other = catalogFace(number, country: country, db: db), other.hasSuffix(unit),
              let otherValue = Int(other.dropLast()), let observed = Int(amount) else { return false }
        return otherValue != observed
    }

    private static func catalogFace(_ number: String, country: Issuer, db: OpaquePointer) -> String? {
        let sql = "SELECT VarietyDenomination, YearIssued FROM Varieties WHERE CountryID = ? AND ScottNum = ? COLLATE NOCASE"
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int(query, 1, country.id) == SQLITE_OK,
              sqlite3_bind_text(query, 2, number, -1, transient) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW,
              let raw = sqlite3_column_text(query, 0) else { return nil }
        let year = sqlite3_column_text(query, 1).map { String(cString: $0) } ?? ""
        let other = denomination(String(cString: raw), issuer: country.name, oldPence: country.usesOldPence(year: year))
        return sqlite3_step(query) == SQLITE_DONE ? other : nil
    }

    static func colors(_ text: String) -> Set<String> {
        let aliases = ["blk": "black", "grn": "green", "brn": "brown", "bl": "blue",
                       "vio": "violet", "dk": "dark", "lt": "light", "yel": "yellow"]
        return Set(text.lowercased().split { !$0.isLetter }.compactMap { part in
            guard !["and", "on", "multi", "multicolor", "unknown"].contains(part) else { return nil }
            return aliases[String(part)] ?? String(part)
        })
    }

    // Keep the number attached to a named subject. "Sputnik 2" and
    // "Sputnik 3" otherwise collapse to the same set of words.
    private static func numberedSubjects(_ text: String) -> Set<String> {
        let parts = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return Set(zip(parts, parts.dropFirst()).compactMap { word, number in
            guard word.count >= 4, word.allSatisfy(\.isLetter), !ignored.contains(String(word)),
                  number.count <= 3, number.allSatisfy(\.isNumber) else { return nil }
            return String(word) + " " + number
        })
    }

    // A PRC set position is useful only alongside a matching subject, value and
    // issue year. Exclude dates, loose hyphenated numbers and multi-stamp input.
    private static let positionPattern = try? NSRegularExpression(
        pattern: #"\(\s*([0-9]{1,2})\s*[-–—]\s*([0-9]{1,2})\s*\)"#
    )

    private static func setPosition(_ text: String) -> String? {
        let s = text.folding(options: .widthInsensitive, locale: nil) as NSString
        guard let hits = positionPattern?.matches(in: s as String, range: NSRange(location: 0, length: s.length)),
              hits.count == 1, let hit = hits.first,
              let count = Int(s.substring(with: hit.range(at: 1))),
              let index = Int(s.substring(with: hit.range(at: 2))),
              count > 1, index > 0, index <= count else { return nil }
        return "\(count)-\(index)"
    }

    private static func issueYear(_ text: String) -> Int? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let year = Int(s.prefix(4)), (1840...2099).contains(year) { return year }
        // Some StampManage dates are stored as month/day/year.
        if s.contains("/"), let year = Int(s.suffix(4)), (1840...2099).contains(year) { return year }
        return nil
    }

    // Include later years for review or to veto an ambiguous match, e.g.
    // 1900-1901 or 1954-56. The start year still anchors automatic ranking.
    static func inIssueRange(_ year: Int?, start: Int?, issued: String) -> Bool {
        guard let year, let start, year > start else { return false }
        let parts = issued.split { $0 == "-" || $0 == "–" }.map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0] == String(start), [2, 4].contains(parts[1].count),
              let last = Int(parts[1]) else { return false }
        let end = parts[1].count == 2 ? start / 100 * 100 + last : last
        return year <= end
    }

    // An issue name or year alone cannot establish a suffix for a shade,
    // paper or printing variety. Keep those alternatives available for review.
    private static func sameIssue(_ a: String, _ b: String) -> Bool {
        let root = a.prefix(while: \.isNumber)
        return !root.isEmpty && root == b.prefix(while: \.isNumber)
            && a.dropFirst(root.count).allSatisfy(\.isLetter) && b.dropFirst(root.count).allSatisfy(\.isLetter)
    }

    /// Only compare specific, positive observations. A clear-looking back is
    /// insufficient to prove a stamp is unwatermarked or lacks a grill.
    private struct ReverseFeatures {
        let watermark: String?
        let grill: String?
        let paper: String?
        let printedBothSides: Bool

        init?(_ evidence: ReverseEvidence?) {
            guard let evidence else { return nil }
            watermark = evidence.watermark?.confirmed.flatMap(Self.watermarkKey)
            grill = evidence.grill?.confirmed.flatMap(Self.grillKey)
            paper = evidence.paper?.confirmed.flatMap(Self.paperKey)
            printedBothSides = evidence.printing?.confirmed?.lowercased() == "printed on both sides"
            if watermark == nil, grill == nil, paper == nil, !printedBothSides { return nil }
        }

        private static func key(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber }
        }

        private static func watermarkKey(_ text: String) -> String? {
            let value = key(text).replacingOccurrences(of: "watermark", with: "")
                .replacingOccurrences(of: "wmk", with: "")
            switch value {
            case "singleline", "singlelineusps", "uspssingleline", "singlelinedusps": return "singleline"
            case "doubleline", "doublelineusps", "uspsdoubleline", "doublelinedusps": return "doubleline"
            case "crownandca", "crownca": return "crownca"
            case "crownandcc", "crowncc": return "crowncc"
            case "multiplecrownca", "multiplecrownandca": return "multiplecrownca"
            case "multiplecrowns", "smallcrown", "largecrown", "imperialcrown", "usir",
                 "multiplestar", "singlestar", "multiplecrownscriptca": return value
            default:
                // Many StampManage watermarks consist solely of a catalog design ID.
                guard let id = Int(value), id > 0 else { return nil }
                return String(id)
            }
        }

        private static func grillKey(_ text: String) -> String? {
            let value = key(text).replacingOccurrences(of: "grill", with: "")
            return value.count == 1 && "abcdefghijz".contains(value) ? value : nil
        }

        private static func paperKey(_ text: String) -> String? {
            let value = key(text).replacingOccurrences(of: "paper", with: "")
            switch value {
            case "laid", "horizontallylaid", "verticallylaid", "granite", "silk",
                 "quadrille", "softporous", "ribbed", "batonne", "chalksurfaced": return value
            default: return nil
            }
        }

        func matches(watermark catalogMark: String, variety: String, paper catalogPaper: String) -> Bool {
            if let watermark, Self.watermarkKey(catalogMark) != watermark { return false }
            if let paper, Self.paperKey(catalogPaper) != paper { return false }
            if let grill {
                // E.g. '"E" Grill, Grill Size: 11 x 13mm..No Watermark'.
                let label = variety.lowercased().split { !$0.isLetter }
                guard label.count >= 2, label[0] == grill, label[1] == "grill" else { return false }
            }
            return !printedBothSides || variety.lowercased().contains("printed on both sides")
        }
    }

    // Presentation only. Matching the wording on a single stamp can identify
    // a class or a language without proving which printing the collector has.
    private static func reviewPreference(_ stamp: StampIdentification) -> String? {
        let variety = stamp.variety.lowercased()
        let label = words(variety)
        let legend = stamp.textOnStamp.lowercased().split { !$0.isLetter }
        guard !variety.contains("?"), !stamp.textOnStamp.contains("?"),
              label.isDisjoint(with: ["not", "without", "possibly", "possible", "uncertain", "missing",
                                      "forged", "fake", "inverted", "double", "unclear"]),
              !variety.split(whereSeparator: { !$0.isLetter }).contains("no") else { return nil }
        if stamp.isBackOfBook == true, stamp.stampCategory.lowercased() == "official",
           legend.contains("service"), label.contains("service"), label.contains("overprint") {
            return "official"
        }
        guard stamp.isBackOfBook == false, label.contains("inscription"),
              label.contains("english") != label.contains("afrikaans"),
              legend.contains("postage") != legend.contains("posseel") else { return nil }
        if label.contains("english"), legend.contains("postage") { return "(english)" }
        if label.contains("afrikaans"), legend.contains("posseel") { return "(afrikaans)" }
        return nil
    }

    // Search all years for this issuer. The year is often inferred incorrectly,
    // while the denomination and words on the stamp can be read directly.
    private static func lookup(_ stamp: StampIdentification, country: Issuer, db: OpaquePointer,
                               front: Data?, hasReverse: Bool,
                               photos: inout [StampVisualMatcher.Entry]?) -> ScottMatch? {
        let year = issueYear(stamp.year)
        let face = observedFace(stamp, country: country)
        let excluded = words(stamp.country).union(words(country.name))
        let design = words(stamp.designSubject).subtracting(excluded)
        let inscription = words(stamp.textOnStamp).subtracting(excluded)
        let evidence = design.union(inscription).union(words(stamp.shortDesc)).subtracting(excluded)
        let single = ["single", "single stamp"].contains(stamp.format.lowercased().trimmingCharacters(in: .whitespaces))
        let reverse = hasReverse && single ? ReverseFeatures(stamp.reverseEvidence) : nil
        if !single || stamp.isBackOfBook == true || reverse != nil { photos = nil }
        guard !face.isEmpty || (photos != nil && year != nil) else { return nil }
        let leadingSubject = stamp.designSubject.lowercased().split(separator: " ")
            .prefix { !["and", "with", "beside", "loading", "against", "near"].contains($0) }
        let primary = words(leadingSubject.joined(separator: " "))
            .subtracting(excluded)
        let printedYears = Set(stamp.textOnStamp.split { !$0.isNumber }.filter { $0.count == 4 }.compactMap { Int($0) })
        let punched = front.map(hasPunchedEdges) ?? false
        let observed = punched ? Edge.perforated : edge(stamp.perforation)
        let observedGauge = gauge(stamp.perforation)
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "#" || $0.isWhitespace }).uppercased()
        let position = single && country.name == mainlandChina ? setPosition(stamp.textOnStamp) : nil
        let canReview = single && year != nil && stamp.isBackOfBook != true
            && (original.isEmpty || original.first?.isNumber == true)
            && face.first?.isNumber == true && !face.contains("on") && !face.contains("+")
            && !stamp.variety.lowercased().contains("overprint") && !stamp.variety.lowercased().contains("surcharg")
        let canMatchText = !face.isEmpty && (canReview || !design.union(inscription).isEmpty)
        guard canMatchText || photos != nil else { return nil }
        let official = stamp.isBackOfBook == true && stamp.stampCategory.lowercased() == "official"
            && inscription.contains("official") && original.hasPrefix("O") && original.count > 1
            && original.dropFirst().allSatisfy(\.isNumber)
        let numbered = numberedSubjects(stamp.designSubject)
        let observedColors = colors(stamp.color)
        lazy var wrongFace = contradictsFace(original, face: face, inscription: stamp.textOnStamp, country: country, db: db)

        // A missing or inferred date can mislead the ranking. Accept a
        // numbered subject or a full multiword design (including plurals),
        // but only with corroborating colors and a contradictory face value.
        func corroborated(_ named: Set<String>, subject: Set<String>, color: String) -> Bool {
            if named.isEmpty {
                guard subject.count >= 3,
                      subject.contains(where: { primary.contains($0) || primary.contains($0 + "s") }),
                      subject.allSatisfy({ design.contains($0) || design.contains($0 + "s") }) else { return false }
            } else {
                guard !named.isDisjoint(with: numbered) else { return false }
            }
            let palette = colors(color)
            return palette.count >= 2 && palette.isSubset(of: observedColors) && wrongFace
        }

        // Use the variety's own CountryID. Some Access types span more than one issuer.
        let sql = """
            SELECT VarietyDenomination, DescriptiveName, Series, ScottNum, YearIssued,
                   Perforation, OtherTextOnStamp, Color, Watermark, Variety, Paper, rowid
            FROM Varieties WHERE CountryID = ?
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int(query, 1, country.id) == SQLITE_OK else { return nil }
        func field(_ i: Int32) -> String {
            sqlite3_column_text(query, i).map { String(cString: $0) } ?? ""
        }
        var matches = [Ranked]()
        var review = [String: ScottMatch.Candidate]()
        let preference = single && reverse == nil ? reviewPreference(stamp) : nil
        var preferred = Set<String>()
        var hasSparseChoice = false
        // Thousands of rows share the same denomination. Parse each spelling
        // only once per scan and keep the original text for display.
        var matchingValues = [String: Bool]()
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, !Task.isCancelled else { return nil }
            let value = field(0)
            let issued = field(4)
            let noSubject = sqlite3_column_type(query, 1) == SQLITE_NULL && sqlite3_column_type(query, 2) == SQLITE_NULL
            if noSubject && !canReview && photos == nil { continue }
            let oldPence = country.usesOldPence(year: issued)
            let cacheKey = (oldPence ? "d:" : "p:") + value
            let matchesFace = matchingValues[cacheKey] ?? (denomination(value, issuer: country.name, oldPence: oldPence) == face)
            matchingValues[cacheKey] = matchesFace
            guard matchesFace || face.isEmpty else { continue }
            let name = field(1).trimmingCharacters(in: .whitespacesAndNewlines)
            let series = field(2).trimmingCharacters(in: .whitespacesAndNewlines)
            let number = field(3).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty else { continue }
            // Sets can repeat an individual stamp's description and denomination.
            if single && (number.contains("-") || number.contains("–")) { continue }
            let sparse = name.isEmpty && series.isEmpty
            let catalogYear = issueYear(issued)
            let perf = field(5)
            let catalogEdge = edge(perf)
            let conflict = observed != nil && catalogEdge != nil && observed != catalogEdge
                && observed != .rouletted && catalogEdge != .rouletted
            // A missing subject or an inferred issue date must not hide a matching design.
            // Preserve other varieties as competitors, even if they cannot be auto-selected.
            if photos != nil, number.first?.isNumber == true,
               number.allSatisfy({ $0.isNumber || $0.isLetter }),
               let key = UInt32(exactly: sqlite3_column_int64(query, 11)) {
                let candidate = ScottMatch.Candidate(number: number, description: name.isEmpty ? series : name,
                                                     year: issued, denomination: value, perforation: perf)
                photos?.append(.init(key: key, candidate: candidate, year: catalogYear,
                                     edgeConflict: conflict, color: field(7), variety: face.contains(" on ") ? field(9) : ""))
            }
            guard canMatchText, matchesFace, !noSubject || canReview else { continue }
            let subject = words(name).subtracting(excluded)
            let terms = subject.union(words(series)).subtracting(excluded)
            let common = evidence.intersection(terms)
            let distinctive = common.intersection(design.union(inscription))
            let sameYear = year != nil && year == catalogYear
            let reviewYear = canReview && (sameYear || inIssueRange(year, start: catalogYear, issued: issued))
            guard reviewYear || !distinctive.isEmpty else { continue }
            let printed = catalogYear.map(printedYears.contains) ?? false
            let gaugeConflict: Bool
            if let observedGauge, let catalogGauge = gauge(perf) {
                // Estimates and compound gauges vary. Only penalize clearly separate ranges.
                gaugeConflict = observedGauge.lowerBound > catalogGauge.upperBound + 1
                    || catalogGauge.lowerBound > observedGauge.upperBound + 1
            } else {
                gaugeConflict = false
            }
            if reviewYear && !conflict && !gaugeConflict && number.first?.isNumber == true
                && number.allSatisfy({ $0.isLetter || $0.isNumber }) && review.count <= 5 {
                // When a blank row qualifies, include comparable named rows too.
                // Otherwise a missing design could look like the only choice.
                let color = field(7)
                let modifiers: Set<String> = ["deep", "light", "dark", "pale", "bright", "dp", "multi", "multicolored"]
                let palette = colors(color).subtracting(modifiers)
                let observedPalette = observedColors.subtracting(modifiers)
                if palette.isEmpty || observedPalette.isEmpty || !palette.isDisjoint(with: observedPalette) {
                    hasSparseChoice = hasSparseChoice || sparse
                    let description = sparse ? color : (name.isEmpty ? series : name)
                    review[number] = ScottMatch.Candidate(number: number, description: description,
                                                          year: issued, denomination: value, perforation: perf)
                }
            }
            guard !distinctive.isEmpty else { continue }
            let main = primary.intersection(subject)
            let title = common.intersection(inscription)
            let quotation = inscription.intersection(words(field(6))).subtracting(terms)
            // Give the main design more weight than background objects or a series title.
            var score = 3 * min(common.count, 5) + 4 * min(main.count, 3)
            score += 2 * min(title.count, 3) + min(quotation.count, 4)
            score -= min(subject.subtracting(evidence).count, 3)
            if sameYear { score += 5 }
            if printed { score += 3 }
            if conflict { score -= 6 }
            else if observed != nil && catalogEdge == observed { score += 2 }
            if gaugeConflict { score -= 4 }

            let nearYear = year.map { y in catalogYear.map { abs(y - $0) <= 5 } ?? false } ?? false
            let strongDesign = distinctive.count >= 2 || distinctive.contains {
                $0.count >= 7 && !["president", "general", "princess", "emperor", "anniversary"].contains($0)
            }
            let strongDate = sameYear || printed || (nearYear && title.count >= 2 && distinctive.count >= 3)
            // A prefix may indicate a completely different class of postal item.
            let ordinary = stamp.isBackOfBook != true && number.first?.isNumber == true
                && number.allSatisfy { $0.isLetter || $0.isNumber }
            let named = numberedSubjects(name)
            let numberConflict = !named.isEmpty && !numbered.isEmpty && named.isDisjoint(with: numbered)
            let catalogPosition = position == nil ? nil : setPosition(name + " " + series)
            let positionConflict = catalogPosition != nil && position != catalogPosition
            let positionMatch = position != nil && position == catalogPosition && sameYear
                && !main.isEmpty && ordinary && (printedYears.isEmpty || printed)
            let compatible = !conflict && !gaugeConflict && !numberConflict && !positionConflict
            if positionMatch && compatible { score += 8 }
            if positionConflict { score -= 8 }
            let sameClass = ordinary || (single && official && number.hasPrefix("O") && number.count > 1
                && number.dropFirst().allSatisfy(\.isNumber) && wrongFace)
            let dateMatch = sameClass && compatible && !main.isEmpty && strongDesign && strongDate
            let designMatch = single && ordinary && compatible && !strongDate
                && (catalogYear == nil || printedYears.isEmpty) && !original.isEmpty
                && original.allSatisfy(\.isNumber) && number.allSatisfy(\.isNumber)
                && corroborated(named, subject: subject, color: field(7))
            // Weight the precise design like a primary hit plus two matching terms.
            if designMatch { score += 10 }
            // A clearly observed feature can distinguish look-alikes across nearby
            // issues even when Gemini inferred the year from the wrong design twin.
            // Keep the face, issuer, class, subject, edge and suffix safeguards.
            let reverseMatch = reverse?.matches(watermark: field(8), variety: field(9), paper: field(10)) == true
            let closeIssue = year.map { y in catalogYear.map { abs(y - $0) <= 10 } ?? false } ?? false
            let physicalMatch = reverseMatch && ordinary && compatible && strongDesign && !main.isEmpty
                && (closeIssue || printed) && (printedYears.isEmpty || printed)
            if physicalMatch { score += 11 } // Outweigh an inferred year, retaining the four-point margin.
            guard score >= 7 else { continue }
            let item = ScottMatch.Candidate(number: number, description: name.isEmpty ? series : name,
                                            year: issued, denomination: value, perforation: perf)
            // If a confirmed detail is missing or conflicts, leave the decision to the collector.
            let strong = reverse == nil ? (dateMatch || designMatch || (positionMatch && compatible)) : physicalMatch
            if let preference, compatible && !main.isEmpty {
                if preference == "official" {
                    if number.hasPrefix("O"), number.dropFirst().first?.isNumber == true {
                        preferred.insert(number)
                    }
                } else if sameYear && field(9).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == preference {
                    preferred.insert(number)
                }
            }
            matches.append(Ranked(candidate: item, score: score, strong: strong))
        }
        matches.sort { $0.score != $1.score ? $0.score > $1.score : $0.candidate.number < $1.candidate.number }
        let choices = hasSparseChoice && review.count <= 5 ? review.values.sorted {
            $0.number.localizedStandardCompare($1.number) == .orderedAscending
        } : []
        guard let best = matches.first else {
            guard !choices.isEmpty else { return nil }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil, candidates: choices)
        }
        let variantChange = original != best.candidate.number.uppercased() && sameIssue(original, best.candidate.number)
        var seen = Set<String>()
        let distinct = matches.filter {
            (best.score - $0.score <= 9 || (variantChange && $0.candidate.number.uppercased() == original))
                && seen.insert($0.candidate.number).inserted
        }
        let clear = distinct.count == 1 || best.score - distinct[1].score >= 4
        let recommended = best.strong && clear && !variantChange ? best.candidate.number : nil
        var candidates = distinct.prefix(5).map(\.candidate)
        if recommended == nil {
            candidates += choices.filter { !seen.contains($0.number) }.prefix(5 - candidates.count)
            if !preferred.isEmpty {
                candidates = candidates.filter { preferred.contains($0.number) }
                    + candidates.filter { !preferred.contains($0.number) }
            }
        }
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: recommended, candidates: candidates)
    }

    private static let ignored: Set<String> = [
        "and", "the", "for", "from", "with", "this", "that", "are", "its", "his", "her",
        "stamp", "stamps", "issue", "issues", "postage", "postes", "postal", "republic",
        "series", "commemorative", "definitive", "portrait", "featuring", "depicting", "showing",
        "self", "adhesive", "booklet", "sheet", "souvenir", "perforated", "permanent", "cents"
    ]

    static func words(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return Set(folded.split { !$0.isLetter }.compactMap { part in
            guard part.count >= 3 else { return nil }
            let word = String(part)
            if ignored.contains(word) { return nil }
            switch word {
            case "shovel", "digger": return "excavator"
            case "automobile": return "car"
            case "locomotive": return "train"
            case "aeroplane", "airplane": return "aircraft"
            default: return word
            }
        })
    }

    private static let numberWords = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
        "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12"
    ]

    private static func denomination(_ text: String, issuer: String, oldPence: Bool) -> String {
        let folded = text.folding(options: .widthInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let words = folded.lowercased().split(whereSeparator: \.isWhitespace)
        var value = words.joined()
        if ["unknown", "n/a", "none", "unspecified", "?"].contains(value) { return "" }
        if value.hasPrefix("permanent") || value.hasPrefix("p(") { return "p" }
        if value.hasPrefix("forever") { return "forever" }
        // Normalize both amounts separately before moving currency symbols or
        // simplifying trailing decimals. A surcharge never equals the base value.
        if value.contains("on") {
            // "5 cents (on 15 cents)" is a surcharge, not a repeated amount.
            // Require a numeric base so "(One Penny)" remains a repeated amount.
            if value.hasSuffix(")"), let open = value.firstIndex(of: "("),
               value[open...].hasPrefix("(on"), value[open...].dropFirst(3).first?.isNumber == true,
               !value[open...].dropFirst().contains("("),
               value.firstIndex(of: ")") == value.index(before: value.endIndex) {
                value = String(value[..<open]) + value[open...].dropFirst().dropLast()
            }
            let parts = value.replacingOccurrences(of: "(surchargedon", with: "on")
                .replacingOccurrences(of: "(surchargeon", with: "on")
                .replacingOccurrences(of: "surchargedon", with: "on")
                .replacingOccurrences(of: "surchargeon", with: "on")
                .trimmingCharacters(in: CharacterSet(charactersIn: ")"))
                .components(separatedBy: "on")
            if parts.count == 2, parts.allSatisfy({ $0.contains(where: \.isNumber) }) {
                let newValue = denomination(parts[0], issuer: issuer, oldPence: oldPence)
                let base = denomination(parts[1], issuer: issuer, oldPence: oldPence)
                return newValue + " on " + base
            }
        }
        if issuer == "Switzerland", value.count > 3, value.hasSuffix("(c)"), value.dropLast(3).allSatisfy(\.isNumber) {
            return String(value.dropLast(3)) + "c"
        }
        // Gemini sometimes repeats the amount in words, e.g. "25¢ (25 cents)".
        if value.last == ")", let open = text.firstIndex(of: "("), !text[open...].dropFirst().contains("(") {
            let amount = denomination(String(text[..<open]), issuer: issuer, oldPence: oldPence)
            let repeated = denomination(String(text[open...].dropFirst().dropLast()), issuer: issuer, oldPence: oldPence)
            return amount == repeated ? amount : value
        }
        // Italian issues often put the unit before the numeral, e.g. L. 100
        // or CENT. VENTICINQUE. Only accept a single unit and amount.
        if italianIssuers.contains(issuer), let first = value.first, first.isLetter || first == "€" {
            if words.count == 2, let number = printedNumber(words[1], issuer: issuer),
               let unit = postalUnit(words[0].last == "." ? words[0].dropLast() : words[0], issuer: issuer) {
                return number + unit
            }
            let prefix = value.prefix { $0.isLetter || $0 == "€" }
            if let unit = postalUnit(prefix, issuer: issuer) {
                var amount = value.dropFirst(prefix.count)
                if amount.first == ".", prefix != "€" { amount = amount.dropFirst() }
                if amount.first?.isNumber == true, amount.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) {
                    value = String(amount) + unit
                }
            }
        }
        if let first = words.first, first.first?.isLetter == true {
            if let number = numberWords[String(first)] {
                value = number + words.dropFirst().joined()
            } else if words.count == 2, let number = printedNumber(first, issuer: issuer),
                      let unit = postalUnit(words[1], issuer: issuer) {
                return number + unit
            }
        }
        if value == "halfpenny" { value = "½penny" }
        // Move only recognized local currency prefixes. Reject compound amounts,
        // including an additional trailing currency or service charge.
        if let first = value.first, first.isLetter || first == "₹" {
            let prefix = value.prefix { $0.isLetter || $0 == "₹" }
            var amount = value.dropFirst(prefix.count)
            if amount.first == "." && prefix.count > 1 { amount = amount.dropFirst() }
            if amount.first?.isNumber == true,
               amount.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) {
                switch issuer {
                case "Indonesia" where prefix == "rp", "South Africa" where prefix == "r":
                    value = String(amount) + "r"
                case "India", "Pakistan", "Ceylon", "Sri Lanka", "Nepal":
                    if prefix == "rs" || prefix == "re" || (issuer == "India" && prefix == "₹") {
                        value = String(amount) + "r"
                    }
                default: break
                }
            }
        }
        if issuer == "Brazil" {
            if value.hasPrefix("cr$"), value.dropFirst(3).first?.isNumber == true {
                value = String(value.dropFirst(3)) + "cr"
            } else if value.hasPrefix("r$"), value.dropFirst(2).first?.isNumber == true {
                value = String(value.dropFirst(2)) + "real"
            }
        }
        // Portuguese escudos use a cifrão between the whole and fractional parts.
        // Require both a whole amount and exactly two fractional digits.
        if ["Portugal", "Mozambique", "Angola"].contains(issuer),
           let separator = value.firstIndex(of: "$"), separator != value.startIndex,
           value[..<separator].allSatisfy(\.isNumber), value[separator...].count == 3,
           value[separator...].dropFirst().allSatisfy(\.isNumber) {
            value = value.replacingOccurrences(of: "$", with: ".") + "e"
        }
        // Preserve the whole part in "1 1/2d". Don't interpret "11/2" as "1 1/2".
        if value.contains("/") {
            let mixed = words.count > 1 && words[0].allSatisfy(\.isNumber)
            let fraction = mixed ? words.dropFirst().joined() : value
            guard let glyph = ["1/2": "½", "1/4": "¼", "3/4": "¾"][String(fraction.prefix(3))],
                  fraction.dropFirst(3).first?.isNumber != true else { return value }
            value = (mixed ? String(words[0]) : "") + glyph + fraction.dropFirst(3)
        }
        if issuer == historicChina && value.hasPrefix("nt$") { value.removeFirst(2) }
        if let symbol = value.first, "$£¢¥₩".contains(symbol) {
            value = String(value.dropFirst()) + String(symbol)
        }
        // The source uses decimal commas (3,5a) and thousands separators
        // (1,000r). Keep ambiguous groups of three digits intact.
        if let comma = value.firstIndex(of: ",") {
            let fraction = value[value.index(after: comma)...].prefix(while: \.isNumber)
            guard comma != value.startIndex, value[..<comma].allSatisfy(\.isNumber),
                  (1...2).contains(fraction.count), value.lastIndex(of: ",") == comma,
                  !value.contains(".") || value.last == "." else { return value }
            value.replaceSubrange(comma...comma, with: ".")
        }
        value = value.replacingOccurrences(of: "½", with: ".5")
            .replacingOccurrences(of: "¼", with: ".25")
            .replacingOccurrences(of: "¾", with: ".75")
        let digits = value.prefix { $0.isNumber || $0 == "." }
        guard !digits.isEmpty, digits.contains(where: \.isNumber),
              digits.filter({ $0 == "." }).count <= 1 else { return value }
        // Treat a three-place group as ambiguous (e.g. L. 1.000 is not one lira).
        if let dot = digits.firstIndex(of: "."), digits[dot...].count == 4,
           italianIssuers.contains(issuer) || [
               "Romania", "Hungary", "Indonesia", "India", "Pakistan", "Ceylon",
               "Sri Lanka", "Nepal", "Mauritius", "Burma (Myanmar)", "South Africa"
           ].contains(issuer) { return value }
        var amount = String(digits)
        if amount.first == "." { amount = "0" + amount }
        if amount.contains(".") {
            while amount.last == "0" { amount.removeLast() }
            if amount.last == "." { amount.removeLast() }
        }
        // Only translate a complete unit. Composite values and overprints
        // must never turn into a match for a single unsurcharged stamp.
        var unit = value.dropFirst(digits.count)
        if unit.last == "." { unit = unit.dropLast() }
        // Catalog sub-real prices are in centavos. Never convert the historical réis.
        if issuer == "Brazil", ["real", "reais", "brazilianreal", "brazilianreais", "brl"].contains(unit),
           amount.hasPrefix("0."), amount.count <= 4, let fraction = Int(amount.dropFirst(2)) {
            return String(amount.count == 3 ? fraction * 10 : fraction) + "c"
        }
        if let abbreviation = postalUnit(unit, issuer: issuer) { return amount + abbreviation }
        switch issuer {
        case "Japan":
            switch unit {
            case "円", "圓", "jpy": return amount + "y"
            case "sen", "銭", "錢": return amount + "s"
            case "mon", "文": return amount + "m"
            case "rin", "厘": return amount + "r"
            default: break
            }
        case "Korea", northKorea:
            switch unit {
            case "w", "wn", "won", "원", "₩", "圓", "krw", "kpw": return amount + "w"
            case "chon", "chŏn", "jeon", "cheon", "전", "錢", "銭": return amount + "ch"
            case "hwan", "환", "圜": return amount + "h"
            case "poon", "pun", "푼": return amount + "p"
            case "mun", "mon", "문", "文": return amount + "m"
            default: break
            }
        case mainlandChina:
            switch unit {
            case "f", "fen", "分": return amount + "f"
            case "y", "¥", "元", "圆", "圓", "yuan", "cny", "rmb", "$":
                // StampManage records many modern yuan values with a dollar sign.
                // Match fractional yuan below one to their exact whole-fen equivalent.
                if amount.hasPrefix("0."), amount.count <= 4,
                   let fen = Int(amount.dropFirst(2)) {
                    return String(amount.count == 3 ? fen * 10 : fen) + "f"
                }
                return amount + "$"
            default: break
            }
        case historicChina:
            switch unit {
            case "元", "圓", "圆", "yuan", "twd", "ntd", "nt$", "newtaiwandollars",
                 "newtaiwandollar", "taiwandollars", "taiwandollar": return amount + "$"
            case "分", "fen": return amount + "c"
            default: break
            }
        case "India" where unit == "as": return amount + "a"
        case "Austria" where ["g", "groschen", "grosch"].contains(unit): return amount + "g"
        case "Russia" where ["k", "kopek", "kopeks", "kopeck", "kopecks", "kopeyka", "kop", "к"].contains(unit):
            return amount + "k"
        default: break
        }
        switch unit {
        case "c", "¢", "cent", "cents", "centime", "centimes": return amount + "c"
        case "$", "dollar", "dollars", "usd": return amount + "$"
        case "p", "penny", "pence": return amount + (oldPence ? "d" : "p")
        case "newpenny", "newpence": return amount + "p"
        case "d": return amount + "d"
        case "s" where oldPence, "sh", "shilling", "shillings": return amount + "sh"
        case "£", "pound", "pounds", "gbp": return amount + "£"
        case "fr", "franc", "francs": return amount + "fr"
        case "pf", "pfennig", "pfennigs": return amount + "pf"
        case "y", "¥", "yen": return amount + "y"
        default: return value
        }
    }

    enum Edge { case dieCut, perforated, imperforate, rouletted }

    static func gauge(_ text: String) -> ClosedRange<Double>? {
        let values = text.replacingOccurrences(of: " 1/2", with: ".5")
            .replacingOccurrences(of: "½", with: ".5")
            .replacingOccurrences(of: "¼", with: ".25")
            .replacingOccurrences(of: "¾", with: ".75")
            .split { !$0.isNumber && $0 != "." }
            .compactMap { Double($0) }
            .filter { (5...20).contains($0) }
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }

    static func edge(_ text: String) -> Edge? {
        let key = text.lowercased().filter { $0.isLetter || $0.isNumber }
        if key.contains("imperf") { return .imperforate }
        // A compound roulette description and a measured pitch are not
        // interchangeable. Leave mixed types uncertain.
        if key.contains("roul") { return key.first?.isNumber == true ? nil : .rouletted }
        if key == "dc" || key.contains("diecut") || key.contains("sdc") || key.contains("serpentine") { return .dieCut }
        if key.hasPrefix("perf") || key.first?.isNumber == true { return .perforated }
        return nil
    }
}

private extension StampCatalog {
    // A tightly cropped scan on a dark backing can show actual punched holes.
    // Require regular dark notches separated by white teeth on all four sides.
    // A missing border, a page of stamps or an uncertain pattern supplies no evidence.
    static func hasPunchedEdges(_ jpeg: Data) -> Bool {
        guard let image = UIImage(data: jpeg)?.cgImage else { return false }
        let scale = min(1, 768 / Double(max(image.width, image.height)))
        let width = Int(Double(image.width) * scale)
        let height = Int(Double(image.height) * scale)
        guard min(width, height) >= 160,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        func border(start: Int, step: Int, inward: Int, length: Int) -> Bool {
            func pixel(_ x: Int, _ y: Int) -> UInt8 { pixels[start + x * step + y * inward] }
            var holes: [Range<Int>] = []
            var x = 0
            while x < length {
                guard pixel(x, 0) < 85 else { x += 1; continue }
                let begin = x
                while x < length && pixel(x, 0) < 85 { x += 1 }
                if x - begin >= 3 && begin > 0 && x < length { holes.append(begin..<x) }
            }
            guard holes.count >= 10 else { return false }
            let distances = zip(holes, holes.dropFirst()).map { $1.lowerBound - $0.lowerBound }.sorted()
            let pitch = distances[distances.count / 2]
            guard pitch >= 8, pitch <= min(width, height) / 6 else { return false }
            let regular = zip(holes, holes.dropFirst()).filter { a, b in
                let spacing = b.lowerBound - a.lowerBound
                let mid = a.lowerBound + a.count / 2
                let gap = (a.upperBound + b.lowerBound) / 2
                // A round punch extends well into the margin, then gives way to paper.
                return abs(spacing - pitch) <= max(1, pitch / 8)
                    && (40...68).contains(100 * a.count / pitch)
                    && pixel(gap, 0) > 175 && pixel(mid, pitch / 4) < 85
                    && pixel(mid, pitch / 2) > 175
            }.count
            return regular * pitch * 10 >= length * 7
        }
        return withExtendedLifetime(context) {
            border(start: 0, step: 1, inward: width, length: width)
                && border(start: (height - 1) * width, step: 1, inward: -width, length: width)
                && border(start: 0, step: width, inward: 1, length: height)
                && border(start: width - 1, step: width, inward: -1, length: height)
        }
    }
}

// The catalog uses English issuer names and abbreviated currency units.
// Resolve whole issuer names only. Languages alone cannot identify an issuer.
private extension StampCatalog {
    static func postalIssuer(_ key: String) -> String? {
        if key == "ísland" { return "Iceland" } // Plain “island” is ambiguous.
        switch key.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")) {
        case "espana", "reino de espana", "spain espana", "spanish republic": return "Spain"
        case "brasil", "brazil brasil", "empire of brazil", "imperio do brasil",
             "estados unidos do brasil", "republica federativa do brasil": return "Brazil"
        case "portugal republica portuguesa", "republica portuguesa", "kingdom of portugal": return "Portugal"
        case "mexico", "estados unidos mexicanos", "republica mexicana": return "Mexico"
        case "republica de chile": return "Chile"
        case "republica de bolivia", "republica boliviana": return "Bolivia"
        case "republica argentina", "argentine republic", "argentine confederation": return "Argentina"
        case "republica de colombia", "estados unidos de colombia", "united states of colombia",
             "new granada", "nueva granada": return "Colombia"
        case "estados unidos de venezuela", "united states of venezuela": return "Venezuela"
        case "peru", "republica del peru": return "Peru"
        case "panama", "republica de panama": return "Panama"
        case "republica oriental del uruguay", "oriental republic of uruguay": return "Uruguay"
        case "republique francaise", "french republic", "empire francais", "french empire": return "France"
        case "belgique", "belgie", "belgique belgie", "belgie belgique", "kingdom of belgium": return "Belgium"
        case "luxemburg", "grand duche de luxembourg", "grand duchy of luxembourg": return "Luxembourg"
        case "principaute de monaco", "principality of monaco": return "Monaco"
        case "suisse", "schweiz", "svizzera", "helvetia", "switzerland helvetia",
             "swiss confederation", "confederation suisse": return "Switzerland"
        case "furstentum liechtenstein", "principality of liechtenstein": return "Liechtenstein"
        case "deutschland", "deutsches reich", "german empire", "german reich",
             "bundesrepublik deutschland", "federal republic of germany", "west germany": return "Germany"
        case "ddr", "east germany", "deutsche demokratische republik": return "German Democratic Republic"
        case "osterreich", "republik osterreich": return "Austria"
        case "italia", "regno ditalia", "kingdom of italy", "repubblica italiana",
             "poste italiane", "italian republic": return "Italy"
        case "repubblica sociale italiana": return "Italian Social Republic"
        case "citta del vaticano", "poste vaticane", "vatican city state": return "Vatican City"
        case "repubblica di san marino": return "San Marino"
        case "magyarorszag", "magyar posta", "magyar kir posta", "magyar kiralyi posta", "magyar kiralysag",
             "magyar nepkoztarsasag", "magyar koztarsasag", "kingdom of hungary",
             "hungarian peoples republic": return "Hungary"
        case "romania", "rumania", "roumania", "posta romana", "postele romane", "regatul romaniei",
             "republica populara romana", "republica socialista romania", "kingdom of romania": return "Romania"
        case "polska", "poczta polska", "rzeczpospolita polska", "polska rzeczpospolita ludowa": return "Poland"
        // This catalog files modern Czech stamps with Czechoslovakia. The Czech Republic row is empty.
        case "ceskoslovensko", "ceska republika", "ceska posta", "cesko", "czech republic", "czechia":
            return "Czechoslovakia"
        case "slovensko", "slovenska republika", "slovak republic": return "Slovakia"
        case "българия", "нр българия", "република българия": return "Bulgaria"
        case "sverige", "kungariket sverige": return "Sweden"
        case "danmark": return "Denmark"
        case "norge", "noreg": return "Norway"
        case "lyðveldið island": return "Iceland"
        case "ελλασ", "ελλας", "ελλαδα", "hellas", "hellenic republic", "ελληνικη δημοκρατια": return "Greece"
        case "turkiye", "turkiye cumhuriyeti", "republic of turkiye": return "Turkey"
        case "ottoman empire", "turkey ottoman empire", "ottoman empire turkey": return "Turkey"
        case "siam", "thailand", "siam thailand": return "Thailand (Siam)"
        case "burma", "myanmar", "myanmar burma": return "Burma (Myanmar)"
        case "iran", "persia", "persia iran", "iran persia": return "Iran (Persia until 1935)"
        case "ceylon sri lanka", "british ceylon": return "Ceylon"
        case "union of south africa": return "South Africa"
        case "philippine islands": return "Philippines"
        case "italian somaliland", "somalia italiana": return "Somalia"
        case "россия", "россииская федерация", "russian federation": return "Russia"
        case "украіна", "ukraina": return "Ukraine"
        case "shqiperia", "shqiperi": return "Albania"
        case "jugoslavija", "југославија": return "Yugoslavia"
        case "srbija", "србија": return "Serbia"
        case "nederland", "the netherlands", "koninkrijk der nederlanden": return "Netherlands"
        case "suomi", "finland suomi", "grand duchy of finland": return "Finland"
        default: return nil
        }
    }

    // Use only a complete number next to a recognized unit. For example,
    // QUINCE CENTAVOS can confirm a bare 15, but cannot override a different value.
    private static let printedNumbers: [String: String] = [
        "un": "1", "une": "1", "uno": "1", "um": "1", "ein": "1", "eine": "1",
        "dos": "2", "dois": "2", "deux": "2", "zwei": "2",
        "tres": "3", "trois": "3", "drei": "3",
        "cuatro": "4", "quatro": "4", "quatre": "4", "vier": "4",
        "cinco": "5", "cinq": "5", "funf": "5", "seis": "6", "six": "6", "sechs": "6",
        "ocho": "8", "oito": "8", "huit": "8", "acht": "8",
        "diez": "10", "dez": "10", "dix": "10", "zehn": "10",
        "quince": "15", "quinze": "15", "funfzehn": "15",
        "veinte": "20", "vinte": "20", "vingt": "20", "zwanzig": "20",
        "veinticinco": "25", "cincuenta": "50", "cinquenta": "50", "cinquante": "50", "funfzig": "50",
        "doscientos": "200", "duzentos": "200", "zweihundert": "200",
        "cien": "100", "cem": "100", "hundert": "100", "quinientos": "500", "quinhentos": "500"
    ]

    private static let italianIssuers: Set<String> = ["Italy", "Italian Social Republic", "Vatican City", "San Marino"]
    private static let additionalNumbers: [String: [String: String]] = [
        "Italy": ["una": "1", "due": "2", "tre": "3", "quattro": "4", "cinque": "5", "sei": "6",
                  "otto": "8", "dieci": "10", "quindici": "15", "venti": "20", "venticinque": "25",
                  "trenta": "30", "quaranta": "40", "cinquanta": "50", "cento": "100", "mille": "1000"],
        "Romania": ["unu": "1", "doi": "2", "doua": "2", "trei": "3", "patru": "4", "cinci": "5",
                    "sase": "6", "opt": "8", "zece": "10", "douazeci": "20", "cincizeci": "50"],
        "Hungary": ["egy": "1", "ket": "2", "ketto": "2", "harom": "3", "negy": "4", "ot": "5",
                    "hat": "6", "nyolc": "8", "tiz": "10", "husz": "20", "otven": "50", "szaz": "100"]
    ]

    private static func printedNumber(_ word: Substring, issuer: String) -> String? {
        let key = word.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return additionalNumbers[italianIssuers.contains(issuer) ? "Italy" : issuer]?[key] ?? printedNumbers[key]
    }

    private static func observedFace(_ stamp: StampIdentification, country: Issuer) -> String {
        let face = denomination(stamp.denomination, issuer: country.name, oldPence: country.usesOldPence(year: stamp.year))
        guard !face.isEmpty, face.count <= 4, face.allSatisfy(\.isNumber),
              !stamp.textOnStamp.contains(where: { "+/%".contains($0) }) else { return face }
        let tokens = stamp.textOnStamp.lowercased().split { !$0.isLetter && !$0.isNumber }
        guard !tokens.contains(where: { ["on", "sobre", "sur", "auf", "sopra", "su", "pe"].contains($0) }) else { return face }
        var resolved = Set<String>()
        for i in tokens.indices {
            if italianIssuers.contains(country.name), i + 1 < tokens.count, tokens[i].count >= 2,
               let unit = postalUnit(tokens[i], issuer: country.name) {
                let next = tokens[i + 1]
                if next == face || printedNumber(next, issuer: country.name) == face {
                    resolved.insert(face + unit)
                } else if next.first?.isNumber == true || printedNumber(next, issuer: country.name) != nil {
                    return face
                }
            }
            let digits = tokens[i].prefix(while: \.isNumber)
            if !digits.isEmpty && digits != face { return face }
            var unit = tokens[i].dropFirst(digits.count)
            if digits.isEmpty || unit.isEmpty {
                guard i + 1 < tokens.count else { continue }
                unit = tokens[i + 1]
            }
            guard unit.count >= 2, let abbreviation = postalUnit(unit, issuer: country.name) else { continue }
            if digits.isEmpty {
                guard let number = printedNumber(tokens[i], issuer: country.name) else { continue }
                if i > 0, ["y", "et", "und", "e", "și", "şi", "si"].contains(tokens[i - 1])
                    || printedNumber(tokens[i - 1], issuer: country.name) != nil {
                    return face
                }
                guard number == face else { return face }
            }
            resolved.insert(face + abbreviation)
        }
        return resolved.count == 1 ? (resolved.first ?? face) : face
    }

    static let latinIssuers: Set<String> = [
        "Argentina", "Bolivia", "Brazil", "Chile", "Colombia", "Costa Rica", "Cuba", "Dominican Republic",
        "Ecuador", "El Salvador", "Guatemala", "Honduras", "Mexico", "Nicaragua", "Panama", "Paraguay",
        "Peru", "Portugal", "Spain", "Uruguay", "Venezuela"
    ]

    // Return a catalog abbreviation only for a complete unit appropriate to this issuer.
    // Keep composite values and surcharges distinct from the plain base stamp.
    static func postalUnit(_ raw: Substring, issuer: String) -> String? {
        guard !raw.isEmpty else { return nil }
        let unit = raw.utf8.allSatisfy { $0 < 128 } ? String(raw)
            : raw.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        if latinIssuers.contains(issuer) {
            switch unit {
            // Apply the same decimal normalization to the catalog abbreviations.
            case "r", "e", "s", "b", "m", "cr": return unit
            case "centavo", "centavos", "centimo", "centimos", "ctvo", "ctvos", "ctv", "ctvs",
                 "cts", "ct", "cent", "cents": return "c"
            case "real", "reales": return "r"
            case "reis", "rs", "reais": return issuer == "Brazil" || issuer == "Portugal" ? "r" : nil
            case "peso", "pesos": return "p"
            case "escudo", "escudos", "esc": return "e"
            case "milesima", "milesimas", "milesimo", "milesimos": return "m"
            default: break
            }
        }
        switch issuer {
        case "Indonesia":
            if ["r", "rp", "idr", "rupiah", "rupiahs"].contains(unit) { return "r" }
            if ["s", "sen"].contains(unit) { return "s" }
        case "Nepal", "India", "Pakistan", "Ceylon", "Sri Lanka", "Burma (Myanmar)":
            if ["r", "rs", "re", "rupee", "rupees"].contains(unit) { return "r" }
            if issuer == "India" {
                if ["inr", "₹"].contains(unit) { return "r" }
                if ["np", "nayapaisa", "nayepaise", "nayapaise"].contains(unit) { return "np" }
            }
            if issuer == "Nepal" && ["npr", "nepaleserupee", "nepaleserupees"].contains(unit) { return "r" }
            if issuer == "Pakistan" && unit == "pkr" { return "r" }
            if issuer == "Sri Lanka" && unit == "lkr" { return "r" }
            if issuer == "Ceylon" || issuer == "Sri Lanka" { break }
            if ["a", "anna", "annas"].contains(unit) { return "a" }
            if issuer == "Burma (Myanmar)" {
                if ["kyat", "kyats"].contains(unit) { return "k" }
                if ["pya", "pyas"].contains(unit) { return "p" }
            } else if ["paisa", "paise", "paisas"].contains(unit) { return "p" }
        case "Bangladesh":
            if ["t", "tk", "taka", "takas"].contains(unit) { return "t" }
            if ["poisha", "paisa"].contains(unit) { return "p" }
        case "Thailand (Siam)":
            if ["b", "baht", "bahts", "บาท"].contains(unit) { return "b" }
            if ["s", "satang", "satangs", "สตางค์"].contains(unit) { return "s" }
            if ["att", "atts"].contains(unit) { return "a" }
        case "Philippines":
            if ["peso", "pesos", "piso", "pisos"].contains(unit) { return "p" }
            if ["centavo", "centavos", "ctvs"].contains(unit) { return "c" }
            if ["sentimo", "sentimos"].contains(unit) { return "s" }
        case "Sudan", "Egypt", "Jordan":
            if ["m", "millieme", "milliemes", "milliem", "milliems"].contains(unit) { return "m" }
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) {
                return issuer == "Jordan" ? "pi" : "p"
            }
            if issuer == "Jordan" && ["fils", "fil"].contains(unit) { return "f" }
            if issuer != "Egypt" && ["dinar", "dinars"].contains(unit) { return "d" }
        case "Iraq":
            if unit == "fils" || unit == "fil" { return "f" }
            if ["dinar", "dinars"].contains(unit) { return "d" }
        case "Iran (Persia until 1935)":
            if ["r", "rial", "rials"].contains(unit) { return "r" }
            if ["k", "kran", "krans", "qiran", "qirans"].contains(unit) { return "k" }
            if ["dinar", "dinars"].contains(unit) { return "d" }
        case "South Africa":
            if ["r", "rand", "rands", "zar"].contains(unit) { return "r" }
        case "Mauritius":
            if ["r", "rs", "rupee", "rupees"].contains(unit) { return "r" }
        case "Mozambique", "Angola":
            if ["e", "esc", "escudo", "escudos"].contains(unit) { return "e" }
            if ["r", "reis"].contains(unit) { return "r" }
            if ["centavo", "centavos"].contains(unit) { return "c" }
        case "Somalia":
            if ["centesimo", "centesimi"].contains(unit) { return "c" }
            if ["anna", "annas"].contains(unit) { return "a" }
        case "Tunisia":
            if ["m", "millime", "millimes"].contains(unit) { return "m" }
            if ["dinar", "dinars"].contains(unit) { return "d" }
        case "Nigeria":
            if ["naira", "nairas"].contains(unit) { return "n" }
            if ["kobo", "kobos"].contains(unit) { return "k" }
        case "Austria":
            if ["s", "sh", "schilling", "schillings"].contains(unit) { return "s" }
            if ["kreuzer", "kreuzers"].contains(unit) { return "kr" }
        case "Cuba":
            if ["centavodepeso", "centavosdepeso"].contains(unit) { return "c" }
        case "Spain":
            if ["peseta", "pesetas", "pta", "ptas"].contains(unit) { return "p" }
            if ["cuarto", "cuartos", "cuart", "cuartº", "cto", "ctos", "cos"].contains(unit) { return "c" }
        case "Brazil":
            if ["brazilianreal", "brazilianreais", "brl"].contains(unit) { return "r" }
            if ["cruzeiro", "cruzeiros", "cr$"].contains(unit) { return "cr" }
        case "Peru":
            if ["sol", "soles"].contains(unit) { return "s" }
            if ["dinero", "dineros"].contains(unit) { return "d" }
        case "Ecuador":
            if ["sucre", "sucres"].contains(unit) { return "s" }
        case "Bolivia":
            if ["boliviano", "bolivianos", "bs"].contains(unit) { return "b" }
        case "Venezuela":
            if ["bolivar", "bolivares", "bs"].contains(unit) { return "b" }
        case "Uruguay":
            if ["centesimo", "centesimos"].contains(unit) { return "c" }
        case "Switzerland", "Liechtenstein", "France", "Monaco", "Luxembourg", "Belgium":
            if ["f", "frs", "frank", "franken", "franc", "francs"].contains(unit) { return "fr" }
            if issuer == "Switzerland" && ["r", "rp", "rappen", "cts", "ct", "(c)", "centesimi"].contains(unit) { return "c" }
            if issuer == "Liechtenstein" && ["r", "rp", "rappen", "ct", "centimes"].contains(unit) { return "rp" }
            if ["ct", "cts", "centime", "centimes"].contains(unit) { return "c" }
        case "Finland":
            if ["m", "mk", "mark", "marks", "markka", "markkaa"].contains(unit) { return "m" }
            if ["penni", "pennia"].contains(unit) { return "p" }
        case "Germany", "German Democratic Republic":
            if ["m", "mark", "marks", "reichsmark", "rm", "dm", "deutschemark"].contains(unit) { return "m" }
            if ["pfennig", "pfennige", "reichspfennig", "reichspfennige", "rpf", "pfg", "pf"].contains(unit) { return "pf" }
        case "Italy", "Italian Social Republic", "Vatican City", "San Marino":
            if ["centesimo", "centesimi", "cent", "centmi", "cts"].contains(unit) { return "c" }
            if ["l", "lira", "lire", "lit", "itl", "italianlira", "italianlire"].contains(unit) { return "l" }
            if ["€", "euro", "euros", "eur", "e"].contains(unit) { return "€" }
        case "Hungary":
            // In StampManage fo denotes forint, while f denotes fillér.
            if ["fo", "ft", "huf", "forint", "forints"].contains(unit) { return "fo" }
            if ["f", "filler", "fillers"].contains(unit) { return "f" }
            if ["k", "korona", "koronas", "krajcar", "krajczar", "krajcars", "kr"].contains(unit) { return "k" }
            if ["p", "pengo", "pengos"].contains(unit) { return "p" }
        case "Romania":
            if ["l", "leu", "lei", "ron"].contains(unit) { return "l" }
            if ["b", "ban", "bani"].contains(unit) { return "b" }
            if ["pa", "para", "parale"].contains(unit) { return "pa" }
        case "Poland":
            if ["z", "zl", "zł", "zloty", "zlotych", "złoty", "złote", "złotych", "pln"].contains(unit) { return "z" }
            if ["g", "gr", "grosz", "grosze", "groszy"].contains(unit) { return "g" }
        case "Czechoslovakia", "Slovakia":
            if ["k", "kc", "kcs", "sk", "koruna", "koruny", "korun", "korunas"].contains(unit) { return "k" }
            if ["h", "haler", "halere", "haleru", "halier", "halierov", "heller"].contains(unit) { return "h" }
        case "Bulgaria":
            if ["s", "st", "ст", "stotinka", "stotinki", "стотинка", "стотинки"].contains(unit) { return "s" }
            if ["l", "lv", "лв", "lev", "leva", "лев", "лева"].contains(unit) { return "l" }
        case "Norway", "Denmark", "Sweden":
            if ["k", "kr", "krona", "kronor", "krone", "kroner"].contains(unit) { return "k" }
            if ["o", "ø", "ore", "øre"].contains(unit) { return "o" }
        case "Iceland":
            if ["k", "kr", "krona", "kronur"].contains(unit) { return "k" }
            if ["a", "eyrir", "aur", "aurar"].contains(unit) { return "a" }
        case "Greece":
            if ["d", "dr", "drachma", "drachmas", "drachmai", "δραχμη", "δραχμαι", "δραχμες"].contains(unit) { return "d" }
            if ["l", "lepton", "lepta", "λεπτον", "λεπτα"].contains(unit) { return "l" }
        case "Turkey":
            if ["k", "ku", "kurus", "kurush"].contains(unit) { return "k" }
            if ["l", "tl", "lira", "liras", "lirası", "turkishlira"].contains(unit) { return "l" }
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) { return "pi" }
            if ["para", "paras"].contains(unit) { return "pa" }
        case "Russia":
            if ["r", "rub", "ruble", "rubles", "rouble", "roubles", "р", "руб", "рубль", "рубля", "рублеи"].contains(unit) { return "r" }
            if ["коп", "копеика", "копеики", "копеек"].contains(unit) { return "k" }
        case "Ukraine":
            if ["h", "uah", "грн", "hryvnia", "hryvnias", "гривня", "гривні", "гривень"].contains(unit) { return "h" }
            if ["k", "коп", "kopiyka", "копіика", "копіики", "копіиок"].contains(unit) { return "k" }
        case "Albania":
            if ["l", "lek", "leke"].contains(unit) { return "l" }
            if ["q", "qindar", "qindarka"].contains(unit) { return "q" }
        case "Serbia", "Yugoslavia":
            if ["d", "din", "dinar", "dinara", "dinars", "дин", "динар", "динара"].contains(unit) { return "d" }
            if ["p", "para", "пара"].contains(unit) { return "p" }
        case "Netherlands":
            if ["g", "gulden", "guilder", "guilders", "florin", "fl"].contains(unit) { return "g" }
        default: break
        }
        if ["Liechtenstein", "Austria"].contains(issuer) {
            if unit == "heller" { return "h" }
            if ["krone", "kronen"].contains(unit) { return "k" }
        }
        return nil
    }
}
