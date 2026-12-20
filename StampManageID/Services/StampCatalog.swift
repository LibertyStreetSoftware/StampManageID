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
                if let format = FourStampFormat(stamp),
                   let block = resolveBlock(stamp, format: format, country: country, db: db,
                                            front: canUsePhotos ? singleFront : nil) {
                    return block
                }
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
            case "Cyprus":
                return Int(year.prefix(4)).map { (1880...1881).contains($0) } ?? false
            case "Cape of Good Hope", "Orange Free State",
                 "Australia", "New Zealand", "Canada", "Jamaica", "Bermuda", "Ceylon",
                 "South Africa", "Nigeria", "Rhodesia", "Southern Rhodesia", "Northern Rhodesia",
                 "Nyasaland Protectorate", "Gold Coast", "Sierra Leone", "Mauritius", "Fiji",
                 "Bahamas", "Barbados", "Grenada", "British Honduras", "Trinidad and Tobago": return true
            default: return name.hasPrefix("Canada - ") || name.hasPrefix("Australian States - ")
            }
        }
    }

    private static let malagasyRepublic = "Malagasy Republic - Republic of Madagascar"
    private static let oman = "Oman (Muscat and Oman)"
    private static let northKorea = "Korea, Democratic People's Republic of (North Korea)"
    private static let mainlandChina = "China, Peoples Republic Of"
    private static let historicChina = "China (1878-1949) & ROC Taiwan"

    // The Italian postage dues reused designs also valid in Italy. Only the
    // occupation heading and a visible crown-currency marking identify this series.
    static func italianOccupationDue(_ stamp: StampIdentification) -> Bool {
        guard stamp.isBackOfBook == true, stamp.stampCategory.lowercased() == "postage due",
              let year = issueYear(stamp.year), (1918...1919).contains(year) else { return false }
        let issuer = stamp.country.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let giulia = ["venezia giulia", "italy venezia giulia", "italy venezia giulia occupation",
                      "italian occupation of venezia giulia", "austria italian occupation venezia giulia",
                      "italian occupation of austria venezia giulia"].contains(issuer)
        guard giulia || ["austria", "austria italian occupation", "italian occupation of austria",
                         "italy occupation of austria", "austria italian occupation of austria"].contains(issuer)
            else { return false }
        // The catalog files these under Austria. Accept a missing occupation
        // prefix only for a named territory, never for ordinary Italian dues.
        let number = String((stamp.scottNumber ?? "").uppercased().drop(while: { $0 == "#" || $0.isWhitespace }))
        guard StampVisualMatcher.Service.occupationDue.acceptsBase(number)
                || (giulia && StampVisualMatcher.Service.postageDue.acceptsBase(number)) else { return false }
        let legend = stamp.textOnStamp.lowercased().split { !$0.isLetter }
        return legend.contains("segnatasse") && legend.joined(separator: " ").contains("centesimi di corona")
            && !legend.contains("venezia")
    }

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
        if italianOccupationDue(stamp) { return "Austria" }
        switch key {
        case "congo": return ""
        case "republic of the congo", "republic of congo", "congo republic", "congo republic of the",
             "congo republic of congo", "congo republic of the congo",
             "republique du congo", "république du congo", "congo brazzaville", "republic of congo brazzaville",
             "republic of the congo brazzaville", "republic of the congo congo brazzaville",
             "peoples republic of the congo", "république populaire du congo", "republique populaire du congo":
            // Both catalogs have “République du Congo” stamps in 1960–64.
            // A French Equatorial Africa base or a named capital can resolve
            // the overlap. Belgian or Kinshasa markings contradict this issuer.
            let marks = words(stamp.textOnStamp.replacingOccurrences(of: ".", with: ""))
            let brazzaville = key.contains("brazzaville") || marks.contains("brazzaville")
                || marks.contains("aef") || marks.isSuperset(of: ["afrique", "equatoriale", "francaise"])
            guard year.map({ $0 >= 1959 }) ?? true,
                  brazzaville || (year ?? 0) >= 1965 || key.contains("peoples") || key.contains("populaire"),
                  marks.isDisjoint(with: ["kinshasa", "leopoldville", "democratic", "democratique",
                                          "belge", "belgian", "zaire"]) else { return "" }
            return "Congo Republic"
        case "democratic republic of the congo", "democratic republic of congo", "congo democratic republic",
             "république démocratique du congo", "republique democratique du congo",
             "dr congo", "drc", "congo kinshasa", "congo leopoldville", "congo léopoldville":
            guard year.map({ $0 >= 1960 && !(1972...1996).contains($0) }) ?? true,
                  words(stamp.textOnStamp.replacingOccurrences(of: ".", with: ""))
                    .isDisjoint(with: ["brazzaville", "equatoriale", "aef"]) else { return "" }
            return "Congo Democratic Republic"
        case "oman", "sultanate of oman", "muscat and oman", "oman muscat and oman", "muscat",
             "british postal agencies in eastern arabia", "british post offices in eastern arabia",
             "british postal agencies in eastern arabia oman", "oman british postal agencies in eastern arabia":
            // StampManage includes the uninscribed British agency surcharges under
            // Muscat. Named Gulf overprints have their own numbering systems.
            if key.contains("eastern arabia"), let year, !(1948...1966).contains(year) { return "" }
            guard words(stamp.textOnStamp).isDisjoint(with: ["bahrain", "kuwait", "qatar", "dubai", "trucial"])
                else { return "" }
            return oman
        case "orange river colony", "orange free state orange river colony", "orange river colony british occupation":
            if let year, !(1900...1911).contains(year) { return "" }
            return "Orange Free State"
        case "berlin", "west berlin", "germany berlin", "berlin germany", "germany west berlin", "west berlin germany":
            // These are cataloged inside Germany. A place name alone cannot
            // distinguish an occupation issue from German or East German mail.
            return StampVisualMatcher.Service.recognized(stamp) == .berlin ? "Germany" : ""
        case "hungary baranya", "hungary baranya occupation", "baranya hungary":
            return StampVisualMatcher.Service.recognized(stamp) == .baranya ? "Hungary" : ""
        case "alsace german occupation", "german occupation of alsace", "france alsace german occupation",
             "lorraine german occupation", "german occupation of lorraine", "france lorraine german occupation":
            // France lists these two occupation issues together. The underlying
            // designs coincide. Require the territorial mark and keep the N prefix.
            let marks = words(stamp.textOnStamp)
            let alsace = marks.contains("elsass")
            let lorraine = marks.contains("lothringen")
            let number = (stamp.scottNumber ?? "").uppercased().drop(while: { $0.isWhitespace || $0 == "#" })
            guard stamp.isBackOfBook == true, let year, (1940...1944).contains(year),
                  alsace != lorraine, alsace == key.contains("alsace"),
                  number.isEmpty || (number.first == "N" && number.dropFirst().first?.isNumber == true)
                else { return "" }
            return "France"
        case "madagascar":
            // The plain catalog heading holds only the early consular issues.
            // The 1889–96 French offices have a separate, overlapping listing.
            let authority = stamp.issuerType.lowercased()
            if let year, (1884...1886).contains(year) { return "Madagascar" }
            if let year, (1889...1896).contains(year), authority.contains("french post office") {
                return "French Offices in Madagascar"
            }
            guard !authority.contains("consul"), !authority.contains("post office"),
                  !authority.contains("british") else { return "" }
            if let year, year > 1896 { return malagasyRepublic }
            if year == nil && legend.uppercased().contains("FRANCELIBRE") { return malagasyRepublic }
            return ""
        case "morocco", "maroc":
            // Several postal authorities operated concurrently. Never infer
            // the protectorate from a historical date or French currency alone.
            let authority = stamp.issuerType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mark = legend.folding(options: .diacriticInsensitive, locale: nil).uppercased()
            let french = authority == "french protectorate"
                || (["", "protectorate", "colony"].contains(authority)
                    && mark.contains("MAROC") && mark.contains("PROTECTORATFRANCAIS"))
            if french {
                if let year, !(1912...1955).contains(year) { return "" }
                return "French Morocco"
            }
            return trimmed
        case "benadir", "italian somaliland benadir", "benadir italian somaliland", "somalia benadir",
             "italian somaliland", "italian somalia", "somalia italiana":
            // Eritrea reused Benadir designs. A contradictory overprint
            // rules out an automatic lookup under the base stamp's issuer.
            return legend.uppercased().contains("ERITREA") ? "" : "Somalia"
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
        let sql = "SELECT CountryID, trim(CountryName) FROM Countries WHERE trim(CountryName) COLLATE NOCASE IN (?, ?)"
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return nil }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        // Some catalog versions omit the closing parenthesis. Accept either
        // complete spelling, but refuse a lookup if both entries exist.
        if key == oman, sqlite3_bind_text(query, 2, String(oman.dropLast()), -1, transient) != SQLITE_OK { return nil }
        guard sqlite3_bind_text(query, 1, key, -1, transient) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW else { return nil }
        let name = key == oman ? oman : String(cString: sqlite3_column_text(query, 1))
        let result = Issuer(id: sqlite3_column_int(query, 0), name: name)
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
        let other = catalogDenomination(String(cString: raw), issuer: country.name, oldPence: country.usesOldPence(year: year))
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

    // The general word index drops short Roman numerals. An overprint
    // can occur on the portraits of successive monarchs of the same name.
    private static func overprintedPortrait(_ description: String) -> String? {
        let words = description.lowercased().split { !$0.isLetter }
        for (name, numeral) in zip(words, words.dropFirst()) {
            if ["george", "edward", "elizabeth", "william", "charles", "christian"].contains(name),
               ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x"].contains(numeral) {
                return String(name) + " " + numeral
            }
        }
        return nil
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
        let restricted = StampVisualMatcher.Service.requiresRestriction(stamp)
        let service = single ? StampVisualMatcher.Service.recognized(stamp) : nil
        if !single || reverse != nil || (restricted && (service == nil || face.isEmpty)) {
            photos = nil
        }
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
        let canReview = single && year != nil && !restricted
            && (original.isEmpty || original.first?.isNumber == true)
            && face.first?.isNumber == true && !face.contains("on") && !face.contains("+")
            && !stamp.variety.lowercased().contains("overprint") && !stamp.variety.lowercased().contains("surcharg")
        let canMatchText = !face.isEmpty && (canReview || !design.union(inscription).isEmpty)
        guard canMatchText || photos != nil else { return nil }
        let official = stamp.isBackOfBook == true && stamp.stampCategory.lowercased() == "official"
            && inscription.contains("official") && original.hasPrefix("O") && original.count > 1
            && original.dropFirst().allSatisfy(\.isNumber)
        let monarch = overprintedPortrait(stamp.designSubject)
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
        // Multiple overprints can share the underlying design and year.
        // Include even sparse or unpictured listings in the ambiguity check.
        let overprint = stamp.variety.lowercased().contains("overprint")
        let addedPrint = overprint || face.contains(" on ")
        var hasCatalogOverprint = false
        var nearbyPrints = Set<String>()
        var matches = [Ranked]()
        var review = [String: ScottMatch.Candidate]()
        let preference = single && reverse == nil ? reviewPreference(stamp) : nil
        var preferred = Set<String>()
        var hasSparseChoice = false
        // Thousands of rows share the same denomination. Parse each spelling
        // only once per scan and keep the original text for display.
        var originalPriceFits = false
        var normalizedValues = [String: String]()
        // Some surcharge rows list only the new price. Keep them distinct
        // from exact pairs, even if a dated event can identify the issue.
        let parts = face.components(separatedBy: " on ")
        let newPrice = parts.count == 2 ? parts[0] : nil
        // A charity overprint can be read as "donation on postage".
        // Keep the corresponding additive price as a review-only competitor.
        let donation = service == .semiPostal && parts.count == 2 ? parts[1] + "+" + parts[0] : nil
        let repeatedMark = overprint || (stamp.stampCategory.lowercased() == "occupation"
            && stamp.shortDesc.lowercased().contains("overprint"))
        let repeatedPrice = repeatedMark && parts.count == 1 && !face.isEmpty ? face + " on " + face : nil
        let fallback = photos != nil && year != nil ? SurchargeReview(parts) : nil
        let markWords = photos != nil && !restricted && overprint && year != nil
            ? words(stamp.variety).subtracting(["overprint", "overprinted", "surcharge", "surcharged",
                                                "black", "red", "blue", "green", "violet", "dated"]) : []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, !Task.isCancelled else { return nil }
            let value = field(0)
            let issued = field(4)
            let noSubject = sqlite3_column_type(query, 1) == SQLITE_NULL && sqlite3_column_type(query, 2) == SQLITE_NULL
            if noSubject && !canReview && photos == nil && !addedPrint { continue }
            let oldPence = country.usesOldPence(year: issued)
            let cacheKey = (oldPence ? "d:" : "p:") + value
            let normalized = normalizedValues[cacheKey] ?? catalogDenomination(value, issuer: country.name, oldPence: oldPence)
            normalizedValues[cacheKey] = normalized
            let matchesFace = normalized == face
            var reviewOnly = false
            if !matchesFace && !face.isEmpty {
                if normalized != donation && normalized != repeatedPrice && !(normalized == newPrice
                        && ((service == .airPost && year != nil && issueYear(issued) == year)
                            || (field(1) + " " + field(9)).lowercased().contains("surcharg"))) {
                    guard let fallback, let year, let date = issueYear(issued), abs(date - year) <= 2,
                          fallback.allows(normalized, sameYear: date == year,
                                          marked: field(1) + " " + field(9)) else { continue }
                    reviewOnly = true
                }
            }
            // Keep a same-price overprint when a guessed date is the main
            // distinction. Also protect a row that omits its base amount.
            if !reviewOnly && addedPrint && !original.isEmpty && field(3).trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == original {
                originalPriceFits = true
            }
            if !matchesFace && photos == nil { continue }
            let name = field(1).trimmingCharacters(in: .whitespacesAndNewlines)
            let series = field(2).trimmingCharacters(in: .whitespacesAndNewlines)
            let number = field(3).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty else { continue }
            // Sets can repeat an individual stamp's description and denomination.
            if single && (number.contains("-") || number.contains("–")) { continue }
            if let service, !service.accepts(number) { continue }
            if reviewOnly, service == nil, number.first?.isNumber != true { continue }
            let sparse = name.isEmpty && series.isEmpty
            let catalogYear = issueYear(issued)
            // A general-issue guess can hide a marked semi-postal or service
            // stamp. Demand two words of the marking, exact price and a date.
            if service == nil, matchesFace, markWords.count >= 2, number.first?.isLetter == true,
               let year, let catalogYear, abs(year - catalogYear) <= 2,
               markWords.intersection(words(name + " " + field(9))).count >= 2 {
                reviewOnly = true
            }
            if matchesFace, let year, let catalogYear, abs(catalogYear - year) <= 1,
               number.allSatisfy(\.isNumber) {
                nearbyPrints.insert(number)
                if !hasCatalogOverprint {
                    hasCatalogOverprint = field(9).lowercased().contains("ovpt")
                }
            }
            let perf = field(5)
            let catalogEdge = edge(perf)
            let conflict = observed != nil && catalogEdge != nil && observed != catalogEdge
                && observed != .rouletted && catalogEdge != .rouletted
            // A missing subject or an inferred issue date must not hide a matching design.
            // Preserve other varieties as competitors, even if they cannot be auto-selected.
            if photos != nil, service != nil || number.first?.isNumber == true || reviewOnly,
               number.allSatisfy({ $0.isNumber || $0.isLetter }),
               let key = UInt32(exactly: sqlite3_column_int64(query, 11)) {
                let candidate = ScottMatch.Candidate(number: number, description: name.isEmpty ? series : name,
                                                     year: issued, denomination: value, perforation: perf)
                photos?.append(.init(key: key, candidate: candidate, year: catalogYear,
                                     edgeConflict: conflict, incompletePrice: !matchesFace && !face.isEmpty,
                                     reviewOnly: reviewOnly,
                                     color: field(7), variety: field(9)))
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
            let ordinary = !restricted && number.first?.isNumber == true
                && number.allSatisfy { $0.isLetter || $0.isNumber }
            let named = numberedSubjects(name)
            let numberConflict = !named.isEmpty && !numbered.isEmpty && named.isDisjoint(with: numbered)
            let portraitConflict = overprint && monarch.map { observed in
                overprintedPortrait(name).map { $0 != observed } ?? false
            } == true
            let catalogPosition = position == nil ? nil : setPosition(name + " " + series)
            let positionConflict = catalogPosition != nil && position != catalogPosition
            let positionMatch = position != nil && position == catalogPosition && sameYear
                && !main.isEmpty && ordinary && (printedYears.isEmpty || printed)
            let compatible = !conflict && !gaugeConflict && !numberConflict && !portraitConflict && !positionConflict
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
            let unconfirmedError = addedPrint && number.last?.isLetter == true
                && !words(name + " " + field(9)).isDisjoint(with: ["inverted", "double", "doubled", "triple", "omitted", "missing"])
            let supported = reverse == nil ? (dateMatch || designMatch || (positionMatch && compatible)) : physicalMatch
            let strong = supported && !unconfirmedError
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
        let label = best.candidate.description.lowercased()
        // A matching base design alone cannot distinguish a later overprint.
        // Explicit bars on a competing surcharge also require corroboration.
        let ambiguousPrint = reverse == nil && nearbyPrints.count > 1 && (
            ((overprint || hasCatalogOverprint) && !label.contains("overprint")
             && !label.contains("ovpt") && !label.contains("surcharg"))
            || (face.contains(" on ") && matches.contains {
                $0.candidate.number != best.candidate.number && words($0.candidate.description).contains("bars")
                    && !words(label).contains("bars")
            }))
        let protectPrint = reverse == nil && originalPriceFits && original != best.candidate.number.uppercased()
        let recommended = best.strong && clear && !variantChange && !ambiguousPrint && !protectPrint
            ? best.candidate.number : nil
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

    private static let gulfAgencies: Set<String> = ["Bahrain", "Kuwait", oman]

    private static let francIssuers: Set<String> = [
        "France", "Monaco", "Luxembourg", "Belgium", "Somali Coast", "Chad", "Reunion", "Belgian Congo",
        "French Equatorial Africa", "French West Africa", "French Congo", "French Colonies", "French Guinea",
        "French Guiana", "French Sudan", "French Polynesia", "French Southern and Antarctic Territories",
        "Middle Congo", "Martinique", "Central African Republic", "Congo Republic",
        "Congo Democratic Republic", "Gabon"
    ]

    // Preserve both parts of a compound amount. In particular, the catalog's
    // 1a3p and 1a6p are different values, even when surcharged with the same price.
    private static func compoundAmount(_ amount: String, _ rest: Substring, issuer: String, oldPence: Bool) -> String? {
        let unit = rest.prefix(while: \.isLetter)
        let change = rest.dropFirst(unit.count)
        let digits = change.prefix(while: \.isNumber)
        let subunit = change.dropFirst(digits.count)
        guard !unit.isEmpty, amount.allSatisfy(\.isNumber), digits.count <= 2, let minor = Int(digits) else { return nil }
        if francIssuers.contains(issuer), postalUnit(unit, issuer: issuer) == "fr",
           ["c", "ct", "cts", "centime", "centimes"].contains(subunit), (0...99).contains(minor) {
            if amount == "0" { return String(minor) + "c" }
            if minor == 0 { return amount + "fr" }
            let fraction = minor.isMultiple(of: 10) ? String(minor / 10) : String(format: "%02d", minor)
            return amount + "." + fraction + "fr"
        }
        guard amount.first != "0", amount.count <= 2, digits.first != "0", (1...11).contains(minor) else { return nil }
        if oldPence, ["s", "sh", "shilling", "shillings"].contains(unit),
           ["d", "p", "penny", "pence"].contains(subunit) {
            return amount + "sh" + String(digits) + "p"
        }
        if ["India", "Pakistan"].contains(issuer), ["a", "as", "anna", "annas"].contains(unit),
           ["p", "pie", "pies"].contains(subunit) {
            return amount + "a" + String(digits) + "p"
        }
        return nil
    }

    // A semi-postal value has a separate charity component. Accept a shared
    // trailing unit ("20 + 50 kopeks") but never add or swap the two numbers.
    private static func surtax(_ value: String, issuer: String) -> String? {
        guard ["Russia", "Poland", "Iran (Persia until 1935)", "Austria"].contains(issuer) else { return nil }
        let pair = value.split(separator: "+", omittingEmptySubsequences: false)
        guard pair.count == 2 else { return nil }
        let first = pair[0].prefix(while: \.isNumber), second = pair[1].prefix(while: \.isNumber)
        // Fraction glyphs also satisfy isNumber. Let the ordinary fraction
        // parser handle them, so "2½r + 1¼r" still equals "2.5r + 1.25r".
        guard Int(first) != nil, Int(second) != nil,
              let lastUnit = postalUnit(pair[1].dropFirst(second.count), issuer: issuer) else { return nil }
        let prefix = pair[0].dropFirst(first.count)
        guard let firstUnit = prefix.isEmpty ? lastUnit : postalUnit(prefix, issuer: issuer) else { return nil }
        return String(first) + firstUnit + "+" + String(second) + lastUnit
    }

    // Keep word boundaries until after splitting a surcharge. Otherwise a mixed
    // fraction such as "2 1/2 piastres" can be misread as "21/2 piastres".
    private static func surcharge(_ text: String, issuer: String, oldPence: Bool) -> String? {
        guard text.count <= 120 else { return nil }
        let tokens = text.split(whereSeparator: \.isWhitespace)
        var spaced = tokens.joined(separator: " ")
        for phrase in ["surcharged on", "surcharge on", "surchargedon", "surchargeon"] {
            if spaced.contains(phrase) { spaced = spaced.replacingOccurrences(of: phrase, with: "on") }
        }
        // Find the separator before a numeric base. "Kroner", "kronor"
        // and similar unit names contain a later "on".
        let separator = spaced.range(of: " on ") ?? spaced.range(of: "(on ")
        guard let split = separator.map({ spaced.index(after: $0.lowerBound)..<spaced.index(before: $0.upperBound) })
                ?? spaced.range(of: "on", options: .backwards) else { return nil }
        var left = spaced[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
        var right = spaced[split.upperBound...].trimmingCharacters(in: .whitespaces)
        guard right.first?.isNumber == true || (right.first == "." && right.dropFirst().first?.isNumber == true),
              left.contains(where: \.isNumber),
              !left.contains(" on "), !left.contains("+") || !right.contains("+") else { return nil }
        if left.last == "(", right.last == ")" {
            left.removeLast()
            right.removeLast()
        } else if issuer == "Germany", let open = left.firstIndex(of: "("), right.last == ")" {
            // Accept a repeated value in German only if the two amounts agree.
            let label = left[left.index(after: open)...].filter { !$0.isWhitespace }
            guard label.hasSuffix("tausend"),
                  let repeated = germanMarks(label + "mark"),
                  germanMarks(left[..<open].filter { !$0.isWhitespace }) == repeated else { return nil }
            left = repeated
            right.removeLast()
        }
        guard !right.contains(")"), !left.hasSuffix("(") else { return nil }
        func price(_ part: String, oldPence: Bool) -> String? {
            if part.contains("+") { return surtax(part.filter { !$0.isWhitespace }, issuer: issuer) }
            return denomination(part, issuer: issuer, oldPence: oldPence)
        }
        guard var amount = price(left, oldPence: oldPence) else { return nil }
        let sterling = gulfAgencies.contains(issuer)
            && ["a", "r", "np"].contains(amount.drop(while: { $0.isNumber || $0 == "." }))
        guard var base = price(right, oldPence: oldPence || sterling),
              !amount.isEmpty, !base.isEmpty, !amount.contains(" on "), !base.contains(" on ") else { return nil }
        // Some Ceylon entries omit the repeated cents unit. Keep every sibling.
        if issuer == "Ceylon", amount.allSatisfy(\.isNumber), base.hasSuffix("c"),
           base.dropLast().allSatisfy(\.isNumber) { amount += "c" }
        if issuer == "Lebanon", amount.hasSuffix("p"), base.hasSuffix("p"), base.hasPrefix("0."),
           let cents = Int(base.dropLast().dropFirst(2)), (4...5).contains(base.count) {
            // Historical surcharge bases were listed in centimes.
            base = String(base.count == 4 ? cents * 10 : cents) + "c"
        }
        return amount + " on " + base
    }

    // The inflation issues abbreviate thousands of marks as "th m".
    private static func germanMarks(_ value: String) -> String? {
        let digits = value.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 6, digits.first != "0" else { return nil }
        let rest = value.dropFirst(digits.count)
        switch rest {
        case "thm", "tausendmark", "tausendmarks", "thousandmark", "thousandmarks":
            return digits + "000m"
        case ",000mark", ",000marks", ",000m":
            guard digits.count <= 3 else { return nil }
            return digits + "000m"
        default: return nil
        }
    }

    // In the catalog, "on" is occasionally typed as "of", "om", "ib" or "0n".
    // Require exactly two complete prices. Never reinterpret free text such
    // as "half of 5sh", a sheet quantity, or the collector's transcription.
    static func catalogDenomination(_ text: String, issuer: String, oldPence: Bool) -> String {
        if text.utf8.contains(32) {
            let fields = text.lowercased().split(whereSeparator: \.isWhitespace)
            if fields.count == 3, ["of", "om", "ib", "0n", "in"].contains(fields[1]),
               priceNumber(fields[0]) != nil, priceNumber(fields[2]) != nil {
                return denomination("\(fields[0]) on \(fields[2])", issuer: issuer, oldPence: oldPence)
            }
        }
        return denomination(text, issuer: issuer, oldPence: oldPence)
    }

    private static func priceNumber(_ price: Substring) -> Substring? {
        let amount = price.prefix { $0.isNumber || $0 == "." }
        let unit = price.dropFirst(amount.count)
        guard amount.first?.isNumber == true, amount.last?.isNumber == true,
              amount.filter({ $0 == "." }).count <= 1,
              (1...3).contains(unit.count), unit.allSatisfy(\.isLetter) else { return nil }
        return amount
    }

    // These comparisons admit photographs for review only. Keep the new and
    // old amounts separate, including any fractional part of the old price.
    struct SurchargeReview {
        private let price: String
        private let alternateBase: String
        private let earlierSurcharge: String

        init?(_ parts: [String]) {
            guard parts.count == 2, priceNumber(parts[0][...]) != nil,
                  let base = priceNumber(parts[1][...]) else { return nil }
            price = parts[0]
            alternateBase = price + " on " + base
            // The ordinary parser leaves a triple surcharge compact and
            // unmatched. Require both observed prices in the original order.
            earlierSurcharge = price + "on" + parts[1] + "on"
        }

        func allows(_ value: String, sameYear: Bool, marked: @autoclosure () -> String) -> Bool {
            if value.hasPrefix(alternateBase) {
                let unit = value.dropFirst(alternateBase.count)
                return (1...3).contains(unit.count) && unit.allSatisfy(\.isLetter)
            }
            guard sameYear else { return false }
            if value == price { return true }
            if value.hasPrefix(earlierSurcharge) {
                return priceNumber(value.dropFirst(earlierSurcharge.count)) != nil
            }
            // A single wrong digit on a row that omits the base is plausible
            // only for a cataloged overprint in the same currency and year.
            guard let digits = priceNumber(price[...]), digits.count >= 3, digits.allSatisfy(\.isNumber),
                  let other = priceNumber(value[...]), digits.count == other.count, other.allSatisfy(\.isNumber),
                  value.dropFirst(other.count) == price.dropFirst(digits.count),
                  zip(digits, other).filter({ $0 != $1 }).count == 1 else { return false }
            let description = marked().lowercased()
            return ["overprint", "overpt", "ovpt", "surcharg"].contains(where: description.contains)
        }
    }

    static func denomination(_ text: String, issuer: String, oldPence: Bool) -> String {
        let folded = text.folding(options: .widthInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let words = folded.lowercased().split(whereSeparator: \.isWhitespace)
        var value = words.joined()
        if ["unknown", "n/a", "none", "unspecified", "?"].contains(value) { return "" }
        if value.hasPrefix("permanent") || value.hasPrefix("p(") { return "p" }
        if value.hasPrefix("forever") { return "forever" }
        if value.contains("on"), let combined = surcharge(folded.lowercased(), issuer: issuer, oldPence: oldPence) {
            return combined
        }
        if value.contains("+"), let pair = surtax(value, issuer: issuer) { return pair }
        if oldPence, ["halfcrown", "half-crown", "halfacrown"].contains(value) { return "2sh6p" }
        if issuer == "Germany", let marks = germanMarks(value) { return marks }
        if issuer == "Switzerland", value.count > 3, value.hasSuffix("(c)"), value.dropLast(3).allSatisfy(\.isNumber) {
            return String(value.dropLast(3)) + "c"
        }
        // Gemini sometimes repeats the amount in words, e.g. "25¢ (25 cents)".
        if value.last == ")", let open = text.firstIndex(of: "("), !text[open...].dropFirst().contains("(") {
            let amount = denomination(String(text[..<open]), issuer: issuer, oldPence: oldPence)
            let repeated = denomination(String(text[open...].dropFirst().dropLast()), issuer: issuer, oldPence: oldPence)
            // A slash alone may be a fraction. Require a second reading in
            // shillings and pence before treating it as sterling notation.
            if oldPence, repeated.hasSuffix("p"), repeated.contains("sh"),
               repeated.dropLast().replacingOccurrences(of: "sh", with: "/") == amount { return repeated }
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
                if oldPence, ["pencehalfpenny", "pennyhalfpenny"].contains(words.dropFirst().joined()) {
                    return number + ".5d"
                }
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
                case "India", "Pakistan", "Ceylon", "Sri Lanka", "Nepal", "Kuwait", "Bahrain", oman:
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
        // Historical Portuguese prices use a three-place réis group ("1$000").
        // A comma requires an explicit réis unit. Keep two-place escudos separate.
        if issuer == "Portugal", let separator = value.firstIndex(where: { $0 == "$" || $0 == "," }) {
            let whole = value[..<separator], rest = value[value.index(after: separator)...]
            let group = rest.prefix(while: \.isNumber)
            let unit = rest.dropFirst(group.count)
            if (1...3).contains(whole.count), whole.first != "0", whole.allSatisfy(\.isNumber), group.count == 3,
               (value[separator] == "$" && unit.isEmpty) || postalUnit(unit, issuer: issuer) == "r" {
                return String(whole) + group + "r"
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
           italianIssuers.contains(issuer) || gulfAgencies.contains(issuer) || [
               "Germany", "Romania", "Hungary", "Indonesia", "India", "Pakistan", "Ceylon",
               "Sri Lanka", "Nepal", "Mauritius", "Burma (Myanmar)", "South Africa",
               "Somalia", "Eritrea", "Haiti", "Portuguese Guinea"
           ].contains(issuer) || francIssuers.contains(issuer) { return value }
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
        if unit.contains(where: \.isNumber), let pair = compoundAmount(amount, unit, issuer: issuer, oldPence: oldPence) {
            return pair
        }
        if amount.hasPrefix("0."), amount.count <= 4, francIssuers.contains(issuer),
           postalUnit(unit, issuer: issuer) == "fr", let cents = Int(amount.dropFirst(2)) {
            return String(amount.count == 3 ? cents * 10 : cents) + "c"
        }
        // Catalog sub-real prices are in centavos. Never convert the historical réis.
        if issuer == "Brazil", ["real", "reais", "brazilianreal", "brazilianreais", "brl"].contains(unit),
           amount.hasPrefix("0."), amount.count <= 4, let fraction = Int(amount.dropFirst(2)) {
            return String(amount.count == 3 ? fraction * 10 : fraction) + "c"
        }
        if issuer == "Bermuda", amount == "0.25", oldPence, ["d", "p", "penny", "pence"].contains(unit) {
            return "1f"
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
        case "republique centrafricaine", "centrafrique": return "Central African Republic"
        case "republique gabonaise", "gabonese republic": return "Gabon"
        case "congo belge", "belgian congo congo belge": return "Belgian Congo"
        case "moyen congo": return "Middle Congo"
        case "congo francais": return "French Congo"
        case "afrique equatoriale francaise": return "French Equatorial Africa"
        case "guine portuguesa": return "Portuguese Guinea"
        case "british central africa protectorate": return "British Central Africa"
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
        case "macao", "macau macao", "macao macau", "portuguese macau", "portuguese macao": return "Macau"
        case "burma", "myanmar", "myanmar burma": return "Burma (Myanmar)"
        case "iran", "persia", "persia iran", "iran persia": return "Iran (Persia until 1935)"
        case "ceylon sri lanka", "british ceylon": return "Ceylon"
        case "reunion", "la reunion", "reunion island", "ile de la reunion", "reunion french colony": return "Reunion"
        case "oranje vrij staat", "oranje vrijstaat", "orange free state british occupation": return "Orange Free State"
        case "union of south africa": return "South Africa"
        case "philippine islands": return "Philippines"
        case "malagasy republic", "republic of madagascar", "french madagascar", "madagascar french colony":
            return malagasyRepublic
        case "french post offices in madagascar": return "French Offices in Madagascar"
        case "french somali coast", "french somaliland", "cote francaise des somalis",
             "somali coast french somaliland", "french somaliland somali coast": return "Somali Coast"
        case "british somaliland", "british somaliland protectorate": return "Somaliland Protectorate"
        case "italian eritrea", "eritrea italian colony": return "Eritrea"
        case "morocco french protectorate", "morocco french morocco", "french offices in morocco",
             "french post offices in morocco": return "French Morocco"
        case "morocco spanish protectorate", "spanish protectorate in morocco": return "Spanish Morocco"
        case "british post offices in morocco", "morocco agencies": return "British Offices in Morocco"
        case "german post offices in morocco": return "German Offices in Morocco"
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
        // The original centesimi and the overprinted centesimi di corona
        // are separate prices. Require both in the legend before repeating one.
        if country.name == "Austria", italianOccupationDue(stamp), !face.contains(" on ") {
            let price = face.dropLast()
            let tokens = stamp.textOnStamp.lowercased().split { !$0.isNumber && !$0.isLetter }
            let amounts = tokens.filter { $0.contains(where: \.isNumber) || $0 == "centesimi" }
            guard face.hasSuffix("c"), amounts == [price, "centesimi", price, "centesimi"],
                  !stamp.textOnStamp.contains(where: { "+%".contains($0) }) else { return "" }
            return face + " on " + face
        }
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
        if francIssuers.contains(issuer) {
            if ["f", "fr", "frs", "franc", "francs"].contains(unit) { return "fr" }
            if ["ct", "cts", "centime", "centimes"].contains(unit) { return "c" }
        }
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
        case "Bermuda":
            if ["farthing", "farthings"].contains(unit) { return "f" }
        case "Bahrain", "Kuwait", oman:
            if ["a", "anna", "annas", "as"].contains(unit) { return "a" }
            if ["r", "rs", "re", "rupee", "rupees"].contains(unit) { return "r" }
            if ["np", "nayapaisa", "nayepaise", "nayapaise"].contains(unit) { return "np" }
            if ["pie", "pies"].contains(unit) { return "p" }
            if issuer != oman && ["fil", "fils"].contains(unit) { return "f" }
        case "Cyprus":
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) { return "pi" }
            if ["para", "paras"].contains(unit) { return "pa" }
            if ["mil", "mils"].contains(unit) { return "m" }
        case "Haiti":
            if ["g", "gourde", "gourdes"].contains(unit) { return "g" }
        case "Macau":
            if ["avo", "avos"].contains(unit) { return "a" }
            if ["r", "reis"].contains(unit) { return "r" }
        case "Straits Settlements":
            if ["anna", "annas"].contains(unit) { return "a" }
        case "Cilicia":
            if ["para", "paras"].contains(unit) { return "pa" }
        case "Lebanon":
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) { return "p" }
        case "Somaliland Protectorate":
            if ["rupee", "rupees", "rs"].contains(unit) { return "r" }
            if ["anna", "annas"].contains(unit) { return "a" }
        case "French Morocco":
            if ["peseta", "pesetas", "pta", "ptas"].contains(unit) { return "p" }
            if ["centimo", "centimos"].contains(unit) { return "c" }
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
            if issuer == "Pakistan" && ["pie", "pies"].contains(unit) { return "p" }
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
            if issuer == "Egypt" {
                if ["para", "paras"].contains(unit) { return "pa" }
                if unit == "pi" { return "p" }
            }
            if ["m", "millieme", "milliemes", "milliem", "milliems"].contains(unit) { return "m" }
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) {
                return issuer == "Jordan" ? "pi" : "p"
            }
            if issuer == "Jordan" && ["mil", "mils"].contains(unit) { return "m" }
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
        case "Mozambique", "Angola", "Portuguese Guinea", "Portuguese Congo (Cabinda)",
             "Portuguese Africa", "Portugal - Azores", "Portugal - Madeira":
            if ["e", "esc", "escudo", "escudos"].contains(unit) { return "e" }
            if ["r", "reis"].contains(unit) { return "r" }
            if ["centavo", "centavos"].contains(unit) { return "c" }
        case "Somalia", "Eritrea":
            if ["l", "lira", "lire"].contains(unit) { return "l" }
            if ["centesimo", "centesimi"].contains(unit) { return "c" }
            if ["anna", "annas"].contains(unit) { return "a" }
            if ["b", "besa", "besas", "bese"].contains(unit) { return "b" }
        case "Tunisia":
            if ["m", "millime", "millimes"].contains(unit) { return "m" }
            if ["dinar", "dinars"].contains(unit) { return "d" }
        case "Nigeria":
            if ["naira", "nairas"].contains(unit) { return "n" }
            if ["kobo", "kobos"].contains(unit) { return "k" }
        case "Austria":
            if ["centesimo", "centesimi", "centesimodicorona", "centesimidicorona"].contains(unit) { return "c" }
            if ["s", "sh", "schilling", "schillings"].contains(unit) { return "s" }
            if ["kreuzer", "kreuzers"].contains(unit) { return "kr" }
            if ["m", "mark", "marks", "reichsmark", "reichsmarks", "rm"].contains(unit) { return "m" }
            if ["pf", "pfennig", "pfennige", "reichspfennig", "reichspfennige", "rpf", "pfg"].contains(unit) { return "pf" }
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
            if ["heller", "hellers"].contains(unit) { return "h" }
            if ["m", "mk", "mark", "marks", "marka", "marki", "marek"].contains(unit) { return "m" }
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
            if ["k", "kopek", "kopeks", "kopeck", "kopecks", "kopeyka", "kop",
                "к", "коп", "копеика", "копеики", "копеек"].contains(unit) { return "k" }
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

// MARK: - Joined blocks of four

private extension StampCatalog {
    enum FourStampFormat {
        case block, sheet

        init?(_ stamp: StampIdentification) {
            let label = stamp.format.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if ["souvenir sheet", "miniature sheet", "souvenir sheet of 4"].contains(label) {
                self = .sheet
            } else if ["single", "single stamp", ""].contains(label) {
                // A model can label the whole item "Single" but describe its layout correctly.
                guard stamp.shortDesc.lowercased().contains("block"),
                      stamp.shortDesc.range(of: #"\b(?:plate block|block of (?:4|four))\b"#,
                                            options: [.caseInsensitive, .regularExpression]) != nil else { return nil }
                self = .block
            } else {
                guard label.contains("block"),
                      label.range(of: #"\b(?:strip|pair|sheet|cover|booklet|six|eight|ten|twelve)\b"#,
                                  options: .regularExpression) == nil,
                      label.split(whereSeparator: { !$0.isNumber }).allSatisfy({ $0 == "4" || $0 == "2" })
                else { return nil }
                self = .block
            }
        }
    }

    struct BlockListing {
        let item: ScottMatch.Candidate
        let form: FourStampFormat
        let members: [String]
        let type: Int32
    }

    struct BlockMember {
        let number: String
        let type: Int32
        let year: String
        let key: UInt32
    }

    // Only a catalog range is evidence that four winners belong together. Neither
    // a numeric suffix nor neighboring SQLite rows establish the composition.
    static func blockMembers(_ variety: String) -> [String]? {
        let text = variety.lowercased()
        if let span = text.range(of: #"\b[0-9]{1,7}a\s*(?:to|-|–)\s*#?[0-9]{0,7}d\b"#,
                                 options: .regularExpression) {
            let bases = text[span].split { !$0.isNumber }
            guard let first = bases.first, bases.last == first else { return nil }
            return ["a", "b", "c", "d"].map { String(first) + $0 }
        }
        guard let span = text.range(of: #"\b[0-9]{1,7}\s*(?:to|-|–)\s*#?[0-9]{1,7}\b"#,
                                    options: .regularExpression) else { return nil }
        let ends = text[span].split { !$0.isNumber }.compactMap { Int($0) }
        guard ends.count == 2, ends[1] == ends[0] + 3 else { return nil }
        return (ends[0]...ends[1]).map(String.init)
    }

    static func blockAmount(_ raw: String, issuer: String, oldPence: Bool) -> String {
        var price = raw.lowercased().replacingOccurrences(of: "×", with: "x")
        price = price.replacingOccurrences(of: #"^\s*4\s*x\s*|\s*(?:x\s*4|\(each\)|each)\s*$"#,
                                           with: "", options: .regularExpression)
        return denomination(price, issuer: issuer, oldPence: oldPence)
    }

    private static func resolveBlock(_ stamp: StampIdentification, format: FourStampFormat, country: Issuer,
                                     db: OpaquePointer, front: Data?) -> StampIdentification? {
        let oldPence = country.usesOldPence(year: stamp.year)
        let face = blockAmount(stamp.denomination, issuer: country.name, oldPence: oldPence)
        guard face.range(of: #"^[0-9]+[a-z]{1,4}$"#, options: .regularExpression) != nil else { return nil }
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " #?"))
        let sql = """
            SELECT ScottNum, VarietyDenomination, YearIssued, Variety, DescriptiveName,
                   Perforation, TypeID, rowid FROM Varieties WHERE CountryID = ?
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int(query, 1, country.id) == SQLITE_OK else { return nil }
        func field(_ i: Int32) -> String {
            sqlite3_column_text(query, i).map { String(cString: $0).trimmingCharacters(in: .whitespaces) } ?? ""
        }
        var prices = [String: String]()
        var singles = [BlockMember]()
        var listings = [BlockListing]()
        var conflicts = [Bool]()
        while !Task.isCancelled {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { return nil }
            let raw = field(1)
            let price = prices[raw] ?? blockAmount(raw, issuer: country.name, oldPence: oldPence)
            prices[raw] = price
            let number = field(0)
            if !original.isEmpty, number.caseInsensitiveCompare(original) == .orderedSame {
                // Do not present a demonstrably different pane as the selected number.
                let otherUnit = price.drop(while: \.isNumber)
                let otherForm = field(3).lowercased()
                let wrongCount = otherForm.range(of: #"\b(?:pane|block|strip|sheet) of (?!4\b)[0-9]+\b"#,
                                                 options: .regularExpression) != nil
                let printed = stamp.textOnStamp.split { !$0.isNumber }.contains(face.prefix(while: \.isNumber))
                conflicts.append(price != face && otherUnit == face.drop(while: \.isNumber)
                                 && (wrongCount || printed))
            }
            guard !number.isEmpty, price == face, !field(2).isEmpty else { continue }
            let variety = field(3)
            let detail = variety.lowercased()
            let type = sqlite3_column_int(query, 6)
            if detail.contains("of 4"),
               detail.range(of: #"\b(?:block|souvenir sheet) of 4\b"#, options: .regularExpression) != nil {
                guard let members = blockMembers(detail) else { continue }
                let item = ScottMatch.Candidate(number: number, description: [field(4), variety]
                    .filter { !$0.isEmpty }.joined(separator: " · "), year: field(2),
                    denomination: raw, perforation: field(5))
                listings.append(BlockListing(item: item, form: detail.contains("block of 4") ? .block : .sheet,
                                             members: members, type: type))
            } else if number.first?.isNumber == true, number.allSatisfy({ $0.isNumber || $0.isLetter }),
                      !raw.contains("×"), !raw.lowercased().contains("x"),
                      let key = UInt32(exactly: sqlite3_column_int64(query, 7)) {
                singles.append(BlockMember(number: number, type: type, year: field(2), key: key))
            }
        }
        guard !Task.isCancelled else { return nil }
        var result = stamp
        if conflicts == [true] {
            result.scottNumber = nil
            result.scottMatch = ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil, candidates: [])
        }
        let suffixed = Set(listings.flatMap(\.members).filter { $0.last?.isLetter == true })
        singles.removeAll { $0.number.last?.isLetter == true && !suffixed.contains($0.number) }
        guard !listings.isEmpty, let front, let index = StampVisualIndex.bundled,
              let frame = BlockFrame(front), let winners = frame.identify(singles, index: index) else {
            // Never fall through to a single-stamp correction for a joined block.
            return format == .block ? result : nil
        }
        let numbers = Set(winners.map(\.number))
        let options = listings.filter { listing in
            numbers == Set(listing.members) &&
            winners.allSatisfy { $0.type == listing.type && $0.year == listing.item.year }
        }
        guard !options.isEmpty else { return result }
        let preferred = options.filter { $0.form == format }
        // The same artwork can appear on a souvenir sheet and on a normal pane.
        // Require the reported format and the visible margins to agree.
        let plate = stamp.plateNumber.contains(where: \.isNumber)
        let completePane = preferred.count == 1 && preferred[0].item.description.range(
            of: #"\bfrom (?:a )?pane of 4\b"#, options: [.caseInsensitive, .regularExpression]) != nil
        let plausible = format == .sheet ? frame.hasSurround && !plate : !frame.hasSurround || plate || completePane
        let best = preferred.count == 1 && plausible ? preferred[0].item : nil
        var seen = Set<String>()
        let candidates = (preferred + options).map(\.item).filter { seen.insert($0.number).inserted }
        result.scottMatch = ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: best?.number,
                                      candidates: candidates, visualNumber: best?.number)
        if let best {
            result.scottNumber = best.number
            if best.year.count == 4, Int(best.year) != nil, best.year != stamp.year {
                result.year = best.year
                if stamp.year.count == 4, Int(stamp.year) != nil {
                    let pattern = "(?<![0-9])" + stamp.year + "(?![0-9])"
                    result.shortDesc = stamp.shortDesc.replacingOccurrences(of: pattern, with: best.year,
                                                                            options: .regularExpression)
                    for (language, values) in stamp.localizations {
                        result.localizations[language]?["short_desc"] = values["short_desc"]?.replacingOccurrences(
                            of: pattern, with: best.year, options: .regularExpression)
                    }
                }
            }
        }
        return result
    }

    struct BlockFrame {
        let image: CGImage
        let hasSurround: Bool

        init?(_ front: Data) {
            guard let source = UIImage(data: front)?.cgImage,
                  (120...4096).contains(source.width), (120...4096).contains(source.height) else { return nil }
            let w = source.width, h = source.height
            var pixels = [UInt8](repeating: 0, count: w * h)
            let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            // Locate the paper on a dark backing, then look for broad pale margins
            // outside the design. Ignore isolated bright spots and narrow lettering.
            func bounds(_ area: CGRect, threshold: Int, include: (UInt8) -> Bool) -> CGRect? {
                var xs = [Int](repeating: 0, count: w), ys = [Int](repeating: 0, count: h)
                for y in Int(area.minY)..<Int(area.maxY) {
                    for x in Int(area.minX)..<Int(area.maxX) where include(pixels[y * w + x]) {
                        xs[x] += 1
                        ys[y] += 1
                    }
                }
                let xLimit = Int(area.height) * threshold / 100, yLimit = Int(area.width) * threshold / 100
                // A single dark perforation line or scanner edge isn't artwork.
                func span(_ counts: [Int], limit: Int) -> (Int, Int)? {
                    let indices = 1..<(counts.count - 1)
                    func covered(_ i: Int) -> Bool {
                        min(counts[i - 1], counts[i], counts[i + 1]) > limit
                    }
                    guard let lo = indices.first(where: covered), let hi = indices.last(where: covered) else { return nil }
                    return (lo - 1, hi + 1)
                }
                guard let (x, x2) = span(xs, limit: xLimit), let (y, y2) = span(ys, limit: yLimit),
                      x2 - x >= 110, y2 - y >= 110 else { return nil }
                return CGRect(x: x, y: y, width: x2 - x + 1, height: y2 - y + 1)
            }
            guard let paper = bounds(CGRect(x: 0, y: 0, width: w, height: h),
                                     threshold: 10, include: { $0 >= 155 }) else { return nil }
            let ink = bounds(paper.insetBy(dx: 2, dy: 2), threshold: 28, include: { $0 < 188 }) ?? paper
            let top = (ink.minY - paper.minY) / paper.height, bottom = (paper.maxY - ink.maxY) / paper.height
            let left = (ink.minX - paper.minX) / paper.width, right = (paper.maxX - ink.maxX) / paper.width
            var area = paper
            if ink.width > paper.width * 0.58 && ink.height > paper.height * 0.58 {
                if top > 0.085 { area.origin.y = ink.minY; area.size.height = paper.maxY - ink.minY }
                if left > 0.085 { area.origin.x = ink.minX; area.size.width = paper.maxX - ink.minX }
                if bottom > 0.085 { area.size.height = ink.maxY - area.minY }
                if right > 0.085 { area.size.width = ink.maxX - area.minX }
            }
            // In illustrated margins the ink can run clear to the edge. Three
            // regularly perforated lines are stronger evidence of the tile edges.
            // Leave an already tight crop alone. The outermost perforations
            // can move the split by a few pixels on small reference scans.
            if let x = Self.grid(pixels, count: w, length: h, step: w, offset: 1),
               CGFloat(x.count) < paper.width * 0.95 {
                area.origin.x = CGFloat(x.lowerBound)
                area.size.width = CGFloat(x.count)
            }
            if let y = Self.grid(pixels, count: h, length: w, step: 1, offset: w),
               CGFloat(y.count) < paper.height * 0.95 {
                area.origin.y = CGFloat(y.lowerBound)
                area.size.height = CGFloat(y.count)
            }
            let vertical = min(top, bottom), horizontal = min(left, right)
            hasSurround = max(vertical, horizontal) > 0.085 && min(vertical, horizontal) > 0.04
            guard let cropped = source.cropping(to: area) else { return nil }
            image = cropped
        }

        private static func grid(_ pixels: [UInt8], count: Int, length: Int,
                                 step: Int, offset: Int) -> Range<Int>? {
            var lines = [(position: Int, strength: Int)]()
            for position in 0..<count {
                var light = false, holes = [Int]()
                for i in (length / 8)..<(length - length / 8) {
                    let value = pixels[position * offset + i * step]
                    if value >= 168 { light = true }
                    if value < 127 && light {
                        holes.append(i)
                        light = false
                    }
                }
                guard holes.count >= 10 else { continue }
                let gaps = zip(holes, holes.dropFirst()).map { $1 - $0 }
                let pitch = gaps.sorted()[gaps.count / 2]
                let regular = gaps.filter { abs($0 - pitch) <= max(1, pitch / 5) }.count
                if regular * 3 >= gaps.count * 2 { lines.append((position, regular)) }
            }
            let strongest = lines.sorted { $0.strength > $1.strength }
            guard let middle = strongest.first(where: { abs($0.position - count / 2) < count / 8 }),
                  let start = strongest.first(where: { $0.position < middle.position - count / 5 }),
                  let end = strongest.first(where: { $0.position > middle.position + count / 5 }),
                  abs(end.position + start.position - 2 * middle.position) <= max(4, count / 50)
            else { return nil }
            return start.position..<end.position
        }

        func identify(_ singles: [BlockMember], index: StampVisualIndex) -> [BlockMember]? {
            let entries = singles.map { row in
                StampVisualMatcher.Entry(key: row.key, candidate: .init(number: row.number, description: "",
                    year: row.year, denomination: "", perforation: ""), year: Int(row.year))
            }
            let width = image.width / 2, height = image.height / 2
            var winners = [BlockMember]()
            for position in 0..<4 {
                let tile = CGRect(x: (position % 2) * width, y: (position / 2) * height, width: width, height: height)
                guard !Task.isCancelled, let crop = image.cropping(to: tile),
                      let data = UIImage(cgImage: crop).jpegData(compressionQuality: 0.9),
                      let scores = try? StampVisualMatcher.compare(entries, index: index, front: data, cropped: true),
                      scores.count >= 4 else { return nil }
                // Require a clear winner for *each* quarter, against same-price
                // singles including unrelated designs. No partial-set guesses.
                let ranked = scores.sorted { $0.vision + $0.lines < $1.vision + $1.lines }
                let first = ranked[0], second = ranked[1]
                let total = first.vision + first.lines
                guard first.vision <= 190, first.lines <= 150, total <= 270,
                      second.vision + second.lines >= total + 24,
                      let member = singles.first(where: { $0.key == first.entry.key }),
                      !winners.contains(where: { $0.number == member.number }) else { return nil }
                winners.append(member)
            }
            return winners
        }
    }
}
