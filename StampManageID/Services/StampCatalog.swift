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

    /// Only the number is stored in the collection. Recheck the current
    /// details and front on demand, without writing back a new selection.
    static func savedConfidence(for stamp: StampIdentification, original: StampIdentification?,
                                frontURL: URL?) async -> ScottConfidence? {
        guard !Task.isCancelled, !ScottConfidence.clean(stamp.scottNumber).isEmpty else { return nil }
        var probe = stamp
        if let original, original.country == stamp.country, original.denomination == stamp.denomination,
           original.stampCategory == stamp.stampCategory, original.textOnStamp == stamp.textOnStamp,
           original.designSubject == stamp.designSubject, original.reverseEvidence == nil {
            probe.isBackOfBook = original.isBackOfBook
            probe.scottNumber = original.scottNumber
        }
        probe.scottMatch = nil
        let front = frontURL.flatMap {
            try? ImageStorage.jpegData(from: $0, maxDimension: 1200, compressionQuality: 0.68)
        }
        guard !Task.isCancelled else { return nil }
        let match = resolve([probe], front: front).first?.scottMatch
        return ScottConfidence(number: stamp.scottNumber, match: match)
    }

    /// Editing an existing stamp should never silently change the collector's number.
    static func suggestions(for stamp: StampIdentification, frontURL: URL? = nil,
                            frontImage: UIImage? = nil) async -> ScottMatch? {
        let front = frontURL.flatMap {
            try? ImageStorage.jpegData(from: $0, maxDimension: 1200, compressionQuality: 0.68)
        } ?? frontImage.flatMap {
            try? ImageStorage.jpegData(for: $0, maxDimension: 1200, compressionQuality: 0.68)
        }
        // Recheck the original estimate against edited evidence. The current
        // selection may already be a replacement chosen by the collector.
        let original = stamp.scottMatch?.originalNumber
        var probe = stamp
        probe.scottMatch = nil
        if let original { probe.scottNumber = original }
        guard let match = resolve([probe], front: front).first?.scottMatch else { return nil }
        return ScottMatch(originalNumber: original,
                          recommendedNumber: match.recommendedNumber, candidates: match.candidates,
                          visualNumber: match.visualNumber, isPhotoOverride: match.isPhotoOverride,
                          needsPerforationCheck: match.needsPerforationCheck,
                          hasDenominationConflict: original != nil && match.hasDenominationConflict,
                          needsVarietyCheck: match.needsVarietyCheck, uncertainMarkingNumber: match.uncertainMarkingNumber)
    }

    static func resolve(
        _ stamps: [StampIdentification],
        front: Data?,
        hasReverse: Bool = false,
        database: URL? = bundledURL,
        useVisual: Bool = true,
        prepared: StampVisualMatcher.Search? = nil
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
                var search: StampVisualMatcher.Search?
                if canUsePhotos, let singleFront, !hasReverse,
                   ["single", "single stamp"].contains(stamp.format.lowercased().trimmingCharacters(in: .whitespaces)) {
                    search = prepared?.front == singleFront ? prepared : StampVisualMatcher.Search(front: singleFront)
                }
                var photos: [StampVisualMatcher.Entry]? = canUsePhotos ? [] : nil
                let face = observedFace(stamp, country: country)
                let text = lookup(stamp, face: face, country: country, db: db, front: singleFront,
                                  hasReverse: hasReverse && stamps.count == 1, photos: &photos, search: search)
                let printed = stamps.count == 1 && !hasReverse && printedSingleValue(stamp, face: face)
                let original = ScottConfidence.clean(stamp.scottNumber)
                let conflict = printed && original.allSatisfy(\.isNumber)
                    && contradictsFace(original, face: face, inscription: stamp.textOnStamp, country: country, db: db)
                var resolved = text
                if let photos, !photos.isEmpty, let singleFront, !Task.isCancelled {
                    resolved = StampVisualMatcher.resolve(photos, front: singleFront, stamp: stamp,
                        face: face, year: issueYear(stamp.year), text: text,
                        printedValue: printed, conflictingOriginal: conflict, search: search) { number in
                        catalogFace(number, country: country, db: db)
                    }
                }
                if let search, !Task.isCancelled,
                   resolved?.needsPerforationCheck != true, resolved?.needsVarietyCheck != true,
                   resolved?.uncertainMarkingNumber == nil,
                   let extra = worldwideMatch(search, stamp: stamp, country: country, face: face,
                                              current: resolved, db: db) {
                    resolved = extra
                }
                guard var match = resolved else { return stamp }
                // A price misread alone must not erase a good number. Require a
                // catalog design supported by the inscription or the photograph.
                if conflict && (match.visualNumber != nil || match.candidates.contains(where: { printedSubject($0, stamp: stamp) })) {
                    match.hasDenominationConflict = true
                }
                var result = stamp
                result.scottNumber = match.recommendedNumber ?? (match.hasDenominationConflict ? nil : stamp.scottNumber)
                if let search, match.recommendedNumber == nil, let number = result.scottNumber,
                   face.contains(" on ") || stamp.variety.localizedCaseInsensitiveContains("overprint"),
                   uncertainPrint(ScottConfidence.clean(number), match: match, search: search, photos: photos,
                                  face: face, country: country, db: db) {
                    match.uncertainMarkingNumber = ScottConfidence.clean(number)
                }
                // A military administration can have an entirely separate
                // numbering system from the territory printed on the stamp.
                if (country.name == eastAfricaForces || country.name == britishMorocco),
                   let number = match.recommendedNumber,
                   let item = match.candidates.first(where: { $0.number == number }),
                   let mark = britishOfficeMark(stamp.textOnStamp),
                   britishOfficeMark(item.description) == mark ||
                    (country.name == britishMorocco && mark == "agencies" && moroccoCurrency(stamp)?.accepts(number) == true) {
                    result.country = country.name
                }
                if let number = result.scottNumber, number.first?.isNumber == true, !stamp.variety.isEmpty {
                    let marking = words(stamp.variety)
                    // A new value alone can land on the ordinary stamp at that
                    // price. Do not present it as supporting a reported surcharge.
                    if !marking.isDisjoint(with: ["surcharge", "surcharged"]),
                       !face.contains(" on "), !face.contains("+"), match.recommendedNumber == number,
                       match.visualNumber == nil || match.visualNumber == number,
                       let item = match.candidates.first(where: { $0.number == number }),
                       !item.description.lowercased().contains("surcharg") {
                        match.uncertainMarkingNumber = number
                    }
                    let official = stamp.stampCategory.lowercased() == "official"
                        || marking.isSuperset(of: ["franqueo", "oficial"])
                    if official, !words(stamp.textOnStamp).isDisjoint(with: ["oficial", "official", "service"]),
                       !marking.isDisjoint(with: ["handstamp", "overprint", "overprinted", "oficial", "official"]) {
                        match.uncertainMarkingNumber = ScottConfidence.clean(number)
                    }
                }
                if let candidate = match.strongerCandidate,
                   supportsDefault(candidate, for: stamp, match: match, face: face, country: country) {
                    // A price printed without its currency (e.g. "CANADA 95")
                    // is useful here only after the design and value also agree.
                    if !hasReverse && contradictsFace(original, face: face, inscription: stamp.textOnStamp,
                                                     country: country, db: db) {
                        match.hasDenominationConflict = true
                    }
                    result.scottNumber = candidate.number
                }
                result.scottMatch = match
                return result
            }
        } ?? stamps
    }

    // A short list can also contain review-only entries (a color, a similar
    // printing, or an overprint). Don't turn those into automatic corrections.
    private static func supportsDefault(_ item: ScottMatch.Candidate, for stamp: StampIdentification,
                                        match: ScottMatch, face: String, country: Issuer) -> Bool {
        let original = ScottConfidence.clean(match.originalNumber)
        guard original.allSatisfy(\.isNumber), item.number.allSatisfy(\.isNumber),
              !StampVisualMatcher.Service.requiresRestriction(stamp),
              StampVisualMatcher.clearMarking(stamp),
              !face.isEmpty, !face.contains("?"), !face.contains(" on "), !face.contains("+"),
              catalogDenomination(item.denomination, issuer: country.name,
                                  oldPence: country.usesOldPence(year: item.year)) == face,
              !words(stamp.variety).contains(where: { $0.hasPrefix("overprint") || $0.hasPrefix("surcharg") })
        else { return false }
        if let observed = edge(stamp.perforation), let catalog = edge(item.perforation), observed != catalog {
            return false
        }
        if let observed = gauge(stamp.perforation), let catalog = gauge(item.perforation),
           observed.lowerBound > catalog.upperBound + 1 || catalog.lowerBound > observed.upperBound + 1 {
            return false
        }
        if match.visualNumber == item.number { return true }
        guard let year = issueYear(stamp.year), year == issueYear(item.year) else { return false }
        let terms = words(item.description).subtracting(words(country.name))
        let evidence = words(stamp.designSubject).union(words(stamp.textOnStamp))
        return !terms.isDisjoint(with: evidence)
    }

    // Do not promote a lone text listing when the price filter hid a nearly
    // exact rival, or when the photograph cannot separate two printings.
    private static func uncertainPrint(_ number: String, match: ScottMatch, search: StampVisualMatcher.Search,
                                       photos: [StampVisualMatcher.Entry]?, face: String, country: Issuer,
                                       db: OpaquePointer) -> Bool {
        guard match.visualNumber == nil || match.visualNumber == number,
              match.candidates.contains(where: { $0.number == number }) else { return false }
        let selected = photos?.first { $0.candidate.number == number }
        // If the shortlist already includes the alternatives, preserve its
        // more specific variety warning. Sparse, undated rows can be missing.
        if match.candidates.count == 1, face.contains(" on "), let selected,
           selected.year == nil, !selected.incompletePrice, photos?.contains(where: {
               $0.key != selected.key && !$0.incompletePrice && $0.year == nil
           }) == true { return true }
        guard search.hits.count >= 2 else { return false }
        let best = search.hits[0], second = search.hits[1]
        if let selected, match.visualNumber == number, best.vision == second.vision, best.lines == second.lines,
           best.key == selected.key || second.key == selected.key {
            let rival = best.key == selected.key ? second.key : best.key
            return photos?.contains { $0.key == rival && !$0.incompletePrice } == true
        }
        guard best.distance <= 160, second.distance - best.distance >= 40 else { return false }
        // Some services have no price-filtered photo pool. Check the already
        // ranked row directly, without another full catalog search.
        if let selected, selected.key == best.key { return false }
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        let sql = "SELECT ScottNum FROM Varieties WHERE rowid = ? AND CountryID = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int64(query, 1, Int64(best.key)) == SQLITE_OK,
              sqlite3_bind_int(query, 2, country.id) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW, let value = sqlite3_column_text(query, 0) else { return false }
        return ScottConfidence.clean(String(cString: value)) != number
    }

    private struct PhotoListing {
        let item: ScottMatch.Candidate
        let face: String
        let variety: String
        let hit: StampVisualIndex.Hit
    }

    // Look up just the finalists, after the worldwide ranking. Require the
    // winning issuer itself to agree, even if a lower-ranked picture fits.
    private static func worldwideMatch(_ search: StampVisualMatcher.Search, stamp: StampIdentification,
                                       country: Issuer, face: String, current: ScottMatch?,
                                       db: OpaquePointer) -> ScottMatch? {
        typealias Visual = StampVisualMatcher
        let postalTax = country.name == "Panama" && face.contains(" on ") && stamp.isBackOfBook == true
        guard let best = search.hits.first, search.hits.count >= 2,
              best.distance <= 285, best.lines <= 140, !face.isEmpty,
              !face.contains("?"), !face.contains("+"), postalTax || !face.contains(" on "),
              let year = issueYear(stamp.year), Visual.clearMarking(stamp) else { return nil }
        // Only revisit a supported number when a very close image could
        // reveal an omitted original price. Other fallbacks cannot replace it.
        let lead = search.hits[1].distance - best.distance
        let checkBar = best.distance <= 175 && best.lines <= 75 && lead >= 30
            && stamp.isBackOfBook == false && face.first?.isNumber == true
        guard current?.recommendedNumber == nil || checkBar else { return nil }
        let sql = """
            SELECT ScottNum, DescriptiveName, YearIssued, VarietyDenomination, Perforation, Variety
            FROM Varieties WHERE rowid = ? AND CountryID = ?
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return nil }
        func field(_ column: Int32) -> String {
            sqlite3_column_text(query, column).map {
                String(cString: $0).trimmingCharacters(in: .whitespacesAndNewlines)
            } ?? ""
        }
        var nearby = [PhotoListing]()
        for hit in search.hits.prefix(5) {
            guard sqlite3_reset(query) == SQLITE_OK,
                  sqlite3_bind_int64(query, 1, Int64(hit.key)) == SQLITE_OK,
                  sqlite3_bind_int(query, 2, country.id) == SQLITE_OK else { return nil }
            let step = sqlite3_step(query)
            if step == SQLITE_DONE { continue }
            guard step == SQLITE_ROW else { return nil }
            let item = ScottMatch.Candidate(number: field(0), description: field(1), year: field(2),
                                            denomination: field(3), perforation: field(4))
            let value = catalogDenomination(item.denomination, issuer: country.name,
                                             oldPence: country.usesOldPence(year: item.year))
            nearby.append(PhotoListing(item: item, face: value, variety: field(5), hit: hit))
        }
        guard let target = nearby.first, target.hit.key == best.key,
              !target.item.number.isEmpty, !target.item.description.isEmpty else { return nil }
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let item = target.item
        let subject = words(stamp.designSubject)
        let legend = words(stamp.textOnStamp)
        let details = [stamp.variety, stamp.color, stamp.shortDesc, stamp.designSubject,
                       target.variety, item.description].joined(separator: " ").lowercased()
        let marked = ["overprint", "ovpt", "ovprt", "surcharg", "surtax", "official", "inverted",
                      "imperf", "double", "omitted"].contains(where: details.contains)
        if let seen = edge(stamp.perforation), let listed = edge(item.perforation), seen != listed { return nil }
        if let seen = gauge(stamp.perforation), let listed = gauge(item.perforation),
           seen.lowerBound > listed.upperBound + 1 || listed.lowerBound > seen.upperBound + 1 { return nil }

        if postalTax {
            // A postal tax overprint on an airmail stamp is filed under RA,
            // even though the underlying design still reads CORREO AEREO.
            guard target.face == face, lead >= 40, best.lines <= 105,
                  original.hasPrefix("RAC"), !original.dropFirst(3).isEmpty, original.dropFirst(3).allSatisfy(\.isNumber),
                  catalogFace(original, country: country, db: db) == nil,
                  item.number.hasPrefix("RA"), !item.number.dropFirst(2).isEmpty, item.number.dropFirst(2).allSatisfy(\.isNumber),
                  !nearby.dropFirst().contains(where: { $0.face == face || sameIssue(item.number, $0.item.number) }),
                  let observed = gauge(stamp.perforation), observed == gauge(item.perforation),
                  !words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]),
                  colors(stamp.color).contains("black"),
                  let base = item.description.split(separator: " ").first, base.hasPrefix("#C"),
                  words(item.description).contains("surcharged") else { return nil }
            let text = " " + issuerKey(stamp.textOnStamp.folding(options: .diacriticInsensitive, locale: nil)) + " "
            let prices = face.components(separatedBy: " on ")
            guard prices.count == 2, let amount = ["5c": "cinco", "10c": "diez"][prices[1]],
                  prices[0].hasSuffix("c"), Int(prices[0].dropLast()) != nil,
                  text.contains(" panama "), text.contains(" correo aereo "), text.contains(" lucha contra el cancer "),
                  text.contains(" " + prices[0].dropLast() + " centesimo "),
                  text.contains(" " + amount + " centesimos de balboa "),
                  text.split(whereSeparator: { !$0.isNumber }).allSatisfy({
                      $0 == prices[0].dropLast() || $0 == prices[1].dropLast()
                  }),
                  catalogFace(String(base.dropFirst()), country: country, db: db) == prices[1] else { return nil }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item], visualNumber: item.number, isPhotoOverride: true)
        }

        if checkBar, target.face.hasPrefix(face + " on "), !original.isEmpty, original.allSatisfy(\.isNumber),
           item.number.allSatisfy(\.isNumber), let issued = issueYear(item.year), abs(year - issued) <= 2,
           !words(item.description).isDisjoint(with: ["surcharged", "surcharge", "overprint", "overprinted"]),
           printedSingleValue(stamp, face: face) || Visual.priceNumerals(face, in: stamp.textOnStamp),
           !nearby.dropFirst().contains(where: { $0.face == target.face || sameIssue(item.number, $0.item.number) }) {
            let base = String(target.face.dropFirst(face.count + 4))
            let plain = nearby.dropFirst().first { $0.face == face }
            let choices = [item] + (current?.candidates ?? []).filter { $0.number != item.number }.prefix(4)
            // A plain successor and an older base can share the design.
            // Require both in the finalists AND a physical strike through
            // the price. An image-led change is never independent high confidence.
            // The plain design and the original price can trade second
            // and third place depending on the crop and print quality.
            if lead >= 50, let plain, search.hits.prefix(3).contains(where: { $0.key == plain.hit.key }),
               plain.hit.lines >= best.lines + 20, plain.hit.vision >= best.vision + 20,
               plain.item.number == current?.recommendedNumber || plain.item.number == original,
               nearby.dropFirst().contains(where: { other in
                   other.face == base && other.hit.distance <= 260 &&
                       search.hits.prefix(3).contains(where: { $0.key == other.hit.key })
               }),
               base != face, !base.isEmpty, !base.contains("?"),
               StampInk.hasValueBar(in: search.front) {
                return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                                  candidates: Array(choices), visualNumber: item.number, isPhotoOverride: true)
            }
            if current?.recommendedNumber == nil, stamp.variety.lowercased().contains("surcharg") {
                return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil,
                                  candidates: Array(choices), visualNumber: item.number)
            }
        }
        guard current?.recommendedNumber == nil else { return nil }

        // The A.M.G. V.G. lettering selects the postwar occupation series,
        // not the unmarked Italian stamp with the same portrait. Only correct
        // a different price inside that series, never change a suffix or zone.
        if country.name == "Italy", stamp.stampCategory.lowercased() == "occupation",
           (1945...1947).contains(year), let issued = issueYear(item.year), abs(issued - year) <= 1,
           original.hasPrefix("1LN"), item.number.hasPrefix("1LN"),
           [original, item.number].allSatisfy({ $0.count > 3 && $0.dropFirst(3).allSatisfy(\.isNumber) }),
           issuerKey(stamp.textOnStamp).hasPrefix("amg vg "), issuerKey(stamp.variety).contains("amg vg"),
           legend.isSuperset(of: ["poste", "italiane"]), !legend.isDisjoint(with: ["lire", "centesimi"]),
           words(item.description).contains("overprinted"), target.face == face, lead >= 30, best.lines <= 115,
           Visual.priceNumerals(face, in: stamp.textOnStamp),
           let previous = catalogFace(original, country: country, db: db), previous != face, !previous.isEmpty,
           !nearby.dropFirst().contains(where: { $0.face == face && $0.item.number.hasPrefix("1LN") }) {
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item], visualNumber: item.number, isPhotoOverride: true)
        }

        // An aircraft and issuer legend can support an airmail design even
        // without the words "AIR MAIL". Two printings must agree on the
        // design and value. A unitless suffix is a review choice only.
        let air = Visual.Service.airPost
        if stamp.isBackOfBook == true, ["air post", "airmail", "air mail"].contains(stamp.stampCategory.lowercased()),
           air.acceptsBase(original), air.accepts(item.number), !marked,
           item.number.last?.isLowercase == true, best.lines <= 100, lead >= 5,
           Visual.priceNumerals(face, in: stamp.textOnStamp) {
            let base = String(item.number.dropLast())
            let aircraft: Set<String> = ["aircraft", "biplane", "monoplane", "plane", "aviation"]
            let issuerWords = words(country.name)
            let printedIssuer = (!issuerWords.isEmpty && issuerWords.isSubset(of: legend))
                || (country.name == "Switzerland" && legend.contains("helvetia"))
            guard printedIssuer, !subject.isDisjoint(with: aircraft),
                  !words(item.description).isDisjoint(with: aircraft),
                  air.acceptsBase(base), let parent = nearby.first(where: { $0.item.number == base }),
                  parent.face == face, parent.item.description.lowercased() == item.description.lowercased(),
                  parent.hit.lines <= 145, let issued = issueYear(parent.item.year), abs(issued - year) <= 2,
                  target.face == face || (target.face.allSatisfy(\.isNumber) && !target.face.isEmpty
                    && face.prefix(while: \.isNumber) == target.face),
                  !nearby.contains(where: {
                      // A distant regular issue can share the same price.
                      // Keep every competing airmail and any close look-alike.
                      $0.item.number != base && $0.hit.key != best.key && $0.face == face
                          && (air.accepts($0.item.number) || $0.hit.distance < best.distance + 25)
                  })
            else { return nil }
            let wrong = original != base && contradictsFace(original, face: face, inscription: stamp.textOnStamp,
                                                            country: country, db: db)
            guard original == base || wrong else { return nil }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: wrong ? base : nil,
                              candidates: [parent.item, item], visualNumber: item.number,
                              hasDenominationConflict: wrong, needsVarietyCheck: true)
        }

        guard target.face == face, let issued = issueYear(item.year), abs(issued - year) <= 5,
              current?.visualNumber == nil || current?.visualNumber == item.number,
              best.vision <= 145, best.lines <= 115, lead >= 45,
              !nearby.dropFirst().contains(where: { $0.face == face && $0.item.number == original }),
              contradictsFace(original, face: face, inscription: stamp.textOnStamp, country: country, db: db)
        else { return nil }

        // An uppercase insertion can have its own face value. For an official
        // overprint require the catalog's named underlying stamp to be an
        // independent image hit with the printed subject and same price.
        let official = Visual.Service.official
        if Visual.Service.recognized(stamp) == official, official.acceptsBase(original),
           official.accepts(item.number), item.number.last?.isLowercase != true {
            let label = words(item.description)
            let base = item.description.split(whereSeparator: { !$0.isNumber }).first
            guard label.contains("official"), label.contains("overprinted"),
                  item.description.lowercased().hasPrefix("no. "),
                  legend.contains("official"), words(stamp.variety).contains("official"),
                  !words(stamp.variety).isDisjoint(with: ["overprint", "overprinted"]),
                  !details.contains("surcharg"), !details.contains("inverted"),
                  Visual.priceNumerals(face, in: stamp.textOnStamp), let base,
                  let parent = nearby.first(where: { $0.item.number == base && $0.face == face }),
                  printedSubject(parent.item, stamp: stamp),
                  !nearby.dropFirst().contains(where: { official.accepts($0.item.number) && $0.face == face })
            else { return nil }
        } else {
            guard !marked, original.allSatisfy(\.isNumber), item.number.allSatisfy(\.isNumber),
                  printedSingleValue(stamp, face: face), printedSubject(item, stamp: stamp),
                  current?.candidates.contains(where: { $0.number == item.number }) == true else { return nil }
        }
        let others = (current?.candidates ?? []).filter { $0.number != item.number && $0.number != original }
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                          candidates: [item] + others.prefix(4), visualNumber: item.number,
                          hasDenominationConflict: true)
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
            // Include the decimal transition issues. Their crossed-out
            // sterling amounts still use d, p and /- for the base price.
            case "Solomon Islands", "Papua New Guinea":
                return Int(year.prefix(4)).map { $0 <= 1966 } ?? false
            case "Cook Islands", "Pitcairn Islands":
                return Int(year.prefix(4)).map { $0 <= 1967 } ?? false
            case "Antigua":
                return Int(year.prefix(4)).map { $0 <= 1951 } ?? false
            case StampCatalog.britishMorocco, StampCatalog.eastAfricaForces,
                 "Cape of Good Hope", "Orange Free State",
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
    static let britishMorocco = "British Offices in Morocco"
    static let eastAfricaForces = "British Offices Abroad - East Africa Forces"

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

    // StampManage assigns separate numbers to state and federal issues.
    // Expand only a complete state name, optionally qualified by Malaya.
    private static let malayanStates = [
        "johor": "Johore", "johore": "Johore", "kedah": "Kedah", "kelantan": "Kelantan",
        "negri sembilan": "Negri Sembilan", "negeri sembilan": "Negri Sembilan",
        "pahang": "Pahang", "penang": "Penang (Pulau Pinang)", "pulau pinang": "Penang (Pulau Pinang)",
        "penang pulau pinang": "Penang (Pulau Pinang)", "perak": "Perak", "perlis": "Perlis",
        "selangor": "Selangor", "sungei ujong": "Sungei Ujong",
        "trengganu": "Trengganu", "terengganu": "Trengganu"
    ]

    private static func malayanIssuer(_ key: String, stamp: StampIdentification) -> String? {
        var name = key
        for qualifier in ["british malaya", "malaya", "malay states"] {
            if key.hasPrefix(qualifier + " ") {
                name = String(key.dropFirst(qualifier.count + 1))
                break
            }
            if key.hasSuffix(" " + qualifier) {
                name = String(key.dropLast(qualifier.count + 1))
                break
            }
        }
        guard let state = malayanStates[name] else { return nil }
        // A federal overprint can retain the state of the underlying stamp.
        // Pahang overprinted Perak issues, so both names can be visible.
        let marks = " " + stamp.textOnStamp.lowercased().split { !$0.isLetter }.joined(separator: " ") + " "
        if marks.contains(" federated malay states ") || marks.contains(" federation of malaya ") { return "" }
        for (label, other) in malayanStates where other != state && marks.contains(" " + label + " ") {
            if state == "Pahang", other == "Perak", marks.contains(" pahang ") { continue }
            return ""
        }
        return "Malaya - " + state
    }

    private static func issuerKey(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "&", with: " and ")
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    // E.A.F., B.M.A. SOMALIA and B.A. SOMALIA use the same catalog heading.
    // The last two repeat the same prices, so keep the initials distinct.
    static func britishOfficeMark(_ text: String) -> String? {
        let legend = " " + text.lowercased().split { !$0.isLetter }.joined(separator: " ") + " "
        guard ![" m e f ", " mef ", " eritrea ", " tripolitania ", " somaliland ",
                " maroc ", " marokko ", " reich ", " protectorat "].contains(where: legend.contains)
            else { return nil }
        var marks: [String] = []
        if legend.contains(" b m a somalia ") || legend.contains(" bma somalia ") { marks.append("bma") }
        if legend.contains(" b a somalia ") || legend.contains(" ba somalia ") { marks.append("ba") }
        if legend.contains(" e a f ") || legend.contains(" eaf ") { marks.append("eaf") }
        if legend.contains(" morocco agencies ") { marks.append("agencies") }
        if legend.contains(" tangier ") { marks.append("tangier") }
        return marks.count == 1 ? marks.first : nil
    }

    // An occupation name alone can also describe ordinary Somali mail or a
    // neighboring administration. Require the office mark on a British base.
    private static func britishOverseasOffice(_ key: String, stamp: StampIdentification, year: Int?) -> String? {
        switch key {
        case "morocco agencies", "british offices in morocco", "british post offices in morocco",
             "morocco agencies british post offices in morocco", "british offices in morocco tangier",
             "great britain morocco agencies", "great britain offices in morocco",
             "great britain post offices in morocco", "united kingdom post offices in morocco",
             "british offices in tangier", "british post offices in tangier", "tangier british post offices",
             "great britain offices in tangier", "great britain post offices in tangier",
             "great britain offices in morocco tangier", "great britain post offices in morocco tangier",
             "british postal agencies in morocco", "morocco british offices", "morocco british post offices":
            if let year, !(1898...1957).contains(year) { return "" }
            let named = ["morocco agencies", "british offices in morocco", "british post offices in morocco"].contains(key)
            if named && stamp.textOnStamp.isEmpty { return britishMorocco }
            let mark = britishOfficeMark(stamp.textOnStamp)
            if mark == "tangier", let year, year < 1927 { return "" }
            guard named || year != nil, mark == "agencies" || mark == "tangier",
                  !key.contains("tangier") || mark == "tangier",
                  !key.contains("agencies") || mark == "agencies",
                  named || issuerKey(stamp.textOnStamp).split(separator: " ").contains("postage"),
                  StampVisualMatcher.clearMarking(stamp) else { return "" }
            return britishMorocco
        case "somalia", "somalia british occupation", "british occupation of somalia",
             "somalia british military administration", "british military administration somalia",
             "british military administration of somalia", "bma somalia", "ba somalia",
             "east africa forces", "east african forces", "british east africa forces",
             "british occupation of italian colonies east africa forces":
            let inscription = issuerKey(stamp.textOnStamp).split(separator: " ")
            guard let mark = britishOfficeMark(stamp.textOnStamp),
                  ["bma", "ba", "eaf"].contains(mark) else {
                // Keep ordinary Somali issues separate. A British base with
                // conflicting initials must not fall back to local numbering.
                let britishBase = inscription.contains("postage") && year.map { (1943...1950).contains($0) } == true
                return key == "somalia" && !britishBase ? nil : ""
            }
            guard let year, (1943...1950).contains(year),
                  inscription.contains("postage"),
                  key != "bma somalia" || mark == "bma", key != "ba somalia" || mark == "ba",
                  StampVisualMatcher.clearMarking(stamp) else { return "" }
            return eastAfricaForces
        default: return nil
        }
    }

    // The catalog uses both "Turkey" and "the Turkish Empire" for foreign
    // offices. Require the administering power and the complete destination
    // together. A currency, cancellation or occupation alone cannot decide it.
    private static func levantOffice(_ key: String, stamp: StampIdentification, year: Int?) -> String? {
        let power: String
        if key == "british levant" {
            power = "british"
        } else {
            guard let separator = key.range(of: " offices in "),
                  ["turkey", "the turkish empire", "turkish empire", "the ottoman empire",
                   "ottoman empire", "the levant", "levant"].contains(key[separator.upperBound...])
                else { return nil }
            let name = key[..<separator.lowerBound]
            power = String(name.hasSuffix(" post") ? name.dropLast(" post".count) : name)
        }
        let catalog: String
        let years: ClosedRange<Int>
        let marks = words(stamp.textOnStamp)
        let german = marks.contains("reichspost") || marks.isSuperset(of: ["deutsches", "reich"])
        let french = marks.contains("francaise") || marks.contains("francais")
        let british = !marks.isDisjoint(with: ["pence", "penny", "revenue"])
        switch power {
        case "british", "great britain", "united kingdom":
            guard !german && !french else { return "" }
            catalog = "British Offices in the Turkish Empire"
            years = 1885...1923
        case "french", "france":
            guard !german && !british else { return "" }
            catalog = "French Offices in Turkey"
            years = 1885...1923
        case "german", "germany", "german empire":
            guard !french && !british else { return "" }
            catalog = "German Offices in Turkey"
            years = 1884...1914
        default: return nil
        }
        // Several French city offices have their own numbering, as do
        // foreign offices elsewhere that used the very same base stamps.
        guard year.map(years.contains) ?? true,
              !stamp.issuerType.lowercased().contains("occupation"),
              !stamp.stampCategory.lowercased().contains("occupation"),
              marks.isDisjoint(with: ["china", "maroc", "marokko", "morocco", "belgien", "crete",
                                      "cavalle", "dedeagh", "vathy", "lagos", "samos"]) else { return "" }
        return catalog
    }

    // These provisional issues share the underlying Hungarian design, but
    // belong to the regional listings in Yugoslavia, separate from Croatia.
    static func croatiaSlavonia(_ stamp: StampIdentification) -> Bool {
        guard let year = issueYear(stamp.year), (1918...1919).contains(year),
              ["yugoslavia", "yugoslavia croatia", "croatia yugoslavia",
               "croatia slavonia", "yugoslavia croatia slavonia",
               "croatia slavonia yugoslavia"].contains(issuerKey(stamp.country)) else { return false }
        let legend = " " + issuerKey(stamp.textOnStamp) + " "
        return legend.contains(" hrvatska ") && (legend.contains(" shs ") || legend.contains(" s h s "))
    }

    // Serbia’s occupied postage dues reused the Yugoslav design. The
    // overprint, underlying postal authority and due legend must all agree.
    static func serbianOccupationDue(_ stamp: StampIdentification) -> Bool {
        guard stamp.isBackOfBook == true,
              ["occupation", "postage due"].contains(stamp.stampCategory.lowercased()),
              ["serbia", "serbia german occupation", "german occupation of serbia",
               "german occupied serbia"].contains(issuerKey(stamp.country)),
              let year = issueYear(stamp.year), (1941...1944).contains(year),
              StampVisualMatcher.clearMarking(stamp) else { return false }
        let number = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " #")).uppercased()
        let legend = words(stamp.textOnStamp)
        let markings = words(stamp.variety)
        return StampVisualMatcher.Service.serbianDue.acceptsBase(number)
            && legend.contains("serbien") && !legend.isDisjoint(with: ["porto", "порто"])
            && !legend.isDisjoint(with: ["jugoslavija", "југославија"])
            && markings.contains("serbien") && !markings.isDisjoint(with: ["overprint", "overprinted"])
    }

    // Resolve whole names only. A partial match on "Canada", for example, would
    // send a colonial issue to a different numbering system.
    private static func catalogName(_ stamp: StampIdentification) -> String {
        let trimmed = stamp.country.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let key = issuerKey(trimmed)
        let year = issueYear(stamp.year)
        let legend = stamp.textOnStamp.filter { !$0.isWhitespace }
        if italianOccupationDue(stamp) { return "Austria" }
        if let office = levantOffice(key, stamp: stamp, year: year) { return office }
        if let office = britishOverseasOffice(key, stamp: stamp, year: year) { return office }
        switch key {
        case "venezia giulia", "italy venezia giulia", "italy venezia giulia allied military government",
             "italy allied military government venezia giulia", "italy allied occupation of venezia giulia":
            // The earlier Italian occupation dues have a separate Austrian
            // listing. Only the postwar A.M.G. V.G. issues belong under Italy.
            let marks = " " + issuerKey(stamp.textOnStamp) + " "
            guard let year, (1945...1947).contains(year), marks.contains(" poste italiane "),
                  marks.contains(" amg vg ") || marks.contains(" a m g v g "),
                  !marks.contains(" trieste ") else { return "" }
            return "Italy"
        case "romania occupation of hungary", "hungary romanian occupation", "romanian occupation of hungary",
             "hungary romanian occupation of transylvania", "hungary romanian occupation debrecen",
             "hungary debrecen romanian occupation":
            guard year == 1919, words(stamp.textOnStamp).isSuperset(of: ["magyar", "zona", "ocupatie", "romana"])
                else { return "" }
            return "Hungary"
        case "hungary banat bacska", "hungary banat bacska occupation", "hungary banat bacska issue":
            return StampVisualMatcher.Service.recognized(stamp) == .banat ? "Hungary" : ""
        case "british solomon islands", "british solomon islands protectorate":
            guard let year, (1907...1978).contains(year),
                  (" " + issuerKey(stamp.textOnStamp) + " ").contains(" solomon islands ") else { return "" }
            return "Solomon Islands"
        case "papua and new guinea", "territory of papua and new guinea":
            guard let year, (1952...1975).contains(year),
                  words(stamp.textOnStamp).isSuperset(of: ["papua", "new", "guinea"]) else { return "" }
            return "Papua New Guinea"
        case "yugoslavia bosnia and herzegovina", "yugoslavia bosnia herzegovina",
             "bosnia and herzegovina yugoslavia", "bosnia herzegovina yugoslavia":
            // The base design belongs to Bosnia. Only the provisional SHS
            // marking supports a lookup under Yugoslavia's regional issues.
            let marks = " " + issuerKey(stamp.textOnStamp) + " "
            guard let year, (1918...1919).contains(year),
                  [" shs ", " s h s ", " схс ", " с х с "].contains(where: marks.contains),
                  !marks.contains(" hrvatska ") else { return "" }
            return "Yugoslavia"
        case "serbia german occupation", "german occupation of serbia", "german occupied serbia":
            return serbianOccupationDue(stamp) ? "Serbia" : ""
        case "german post offices in china", "germany post offices in china", "germany offices in china",
             "german empire post offices in china", "german empire offices in china":
            let marks = words(stamp.textOnStamp)
            guard let year, (1898...1917).contains(year), marks.contains("china"),
                  marks.contains("reichspost") || marks.isSuperset(of: ["deutsches", "reich"]),
                  !stamp.issuerType.lowercased().contains("occupation"),
                  !stamp.stampCategory.lowercased().contains("occupation"),
                  marks.isDisjoint(with: ["kiautschou", "marokko", "belgien", "levant"]) else { return "" }
            return "German Offices in China"
        case "hejaz", "hedjaz", "hijaz", "kingdom of hejaz", "kingdom of the hejaz",
             "kingdom of hijaz", "kingdom of the hijaz":
            return "Hejaz"
        case "yugoslavia croatia", "croatia yugoslavia",
             "croatia slavonia", "yugoslavia croatia slavonia", "croatia slavonia yugoslavia":
            return croatiaSlavonia(stamp) ? "Yugoslavia" : ""
        case "central african empire", "empire centrafricain":
            // The printed date can belong to the original issue. A visible
            // empire overprint corroborates the issuer even on an older base.
            let marks = words(stamp.textOnStamp)
            guard marks.isDisjoint(with: ["british", "equatoriale"]),
                  marks.isSuperset(of: ["empire", "centrafricain"])
                    || year.map({ (1976...1979).contains($0) }) == true else { return "" }
            return "Central African Republic"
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
        case "hungary french occupation", "french occupation of hungary":
            return StampVisualMatcher.Service.recognized(stamp) == .frenchOccupation ? "Hungary" : ""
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
        default: return malayanIssuer(key, stamp: stamp) ?? postalIssuer(key) ?? trimmed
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

    // A lone numeral can be part of a date, fraction or surcharge. For a veto
    // require the complete price, including the unit, in the actual inscription.
    static func printedSingleValue(_ stamp: StampIdentification, face: String) -> Bool {
        let digits = face.prefix(while: \.isNumber)
        let unit = face.dropFirst(digits.count)
        guard stamp.isBackOfBook != true, stamp.stampCategory.lowercased() == "general issues",
              ["single", "single stamp"].contains(stamp.format.lowercased().trimmingCharacters(in: .whitespaces)),
              Int(digits).map({ $0 > 0 }) == true, unit.count == 1, unit.allSatisfy(\.isLetter),
              StampVisualMatcher.priceNumerals(face, in: stamp.textOnStamp) else { return false }
        let details = [stamp.variety, stamp.color, stamp.shortDesc, stamp.designSubject, stamp.textOnStamp]
            .joined(separator: " ").lowercased()
        guard !["overprint", "ovpt", "ovprt", "surcharg", "surtax"].contains(where: details.contains) else { return false }
        let legend = stamp.textOnStamp.lowercased()
        guard legend.split(whereSeparator: { !$0.isNumber }).count == 1,
              let range = legend.range(of: digits),
              legend[..<range.lowerBound].last.map({ $0.isWhitespace || "([|".contains($0) }) ?? true else { return false }
        let rest = legend[range.upperBound...].drop(while: \.isWhitespace)
        let symbol = rest.prefix { $0.isLetter || $0 == "¢" }
        guard rest.dropFirst(symbol.count).first.map({ !$0.isNumber }) ?? true else { return false }
        return symbol == unit || (unit == "c" && ["¢", "cent", "cents"].contains(symbol))
    }

    static func printedSubject(_ item: ScottMatch.Candidate, stamp: StampIdentification) -> Bool {
        let shared = words(item.description).subtracting(words(stamp.country))
            .intersection(words(stamp.designSubject)).intersection(words(stamp.textOnStamp))
        return shared.count >= 2 || shared.contains { $0.count >= 7 }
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
    static func sameIssue(_ a: String, _ b: String) -> Bool {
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

    // Both printed amounts are independent checks on the model's proposed
    // number. A surcharge changes the price. A semi-postal adds a donation.
    // Never treat the two forms as interchangeable.
    static func printedPair(_ face: String, stamp: StampIdentification, label: String,
                            issuer: String, year: Int) -> Bool {
        let legend = stamp.textOnStamp.lowercased()
        let mark = words(stamp.variety)
        guard StampVisualMatcher.clearMarking(stamp, allowSurtax: face.contains("+")),
              mark.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable"]),
              !legend.contains("%") else { return false }
        if face.contains("+") {
            // Verify the exact catalog caption, including the event dates,
            // and each amount with its unit and explicit donation sign.
            guard StampVisualMatcher.Service.recognized(stamp) == .semiPostal,
                  let caption = label.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first,
                  label.filter({ $0 == "\"" }).count == 2,
                  words(String(caption)).count >= 3, words(String(caption)).isSubset(of: words(legend))
            else { return false }
            let pair = face.split(separator: "+", omittingEmptySubsequences: false)
            let dates = caption.split { !$0.isNumber }.filter { $0.count == 4 }.map { String($0) }
            guard pair.count == 2, pair[0] != pair[1], dates.contains(String(year)),
                  dates.allSatisfy({ legend.contains($0) }),
                  pair.allSatisfy({ price in
                      let unit = price.drop(while: \.isNumber)
                      return price.first?.isNumber == true && !unit.isEmpty && unit.allSatisfy(\.isLetter)
                  }) else { return false }
            let parts = legend.split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init)
            var printed = [String]()
            var position = 0
            while position < parts.count {
                var part = parts[position]
                position += 1
                if part == "+", position < parts.count { part += parts[position]; position += 1 }
                // A second script may repeat a price. It must not add a new amount.
                guard part.contains(where: \.isNumber) || part.contains("+") else { continue }
                if dates.contains(part) { continue }
                if part.last?.isNumber == true, position < parts.count, parts[position].allSatisfy(\.isLetter) {
                    part += parts[position]
                    position += 1
                }
                let digits = part.prefix(while: \.isNumber)
                if issuer == "Laos", !digits.isEmpty, digits.allSatisfy({ ("໐"..."໙").contains($0) }),
                   part.dropFirst(digits.count) == "ກ",
                   digits.compactMap(\.wholeNumberValue).map(String.init).joined() + "k" == pair[0] { continue }
                printed.append(part)
            }
            return printed.sorted() == [String(pair[0]), "+" + pair[1]].sorted()
        }

        let prices = face.components(separatedBy: " on ")
        guard prices.count == 2, prices[0] != prices[1],
              ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
              !mark.isDisjoint(with: ["surcharged", "surcharge"]),
              !words(stamp.designSubject).isDisjoint(with: words(label).subtracting(["surcharge", "surcharged", "overprint"])),
              !legend.contains("+") else { return false }
        let unit = prices[0].drop(while: \.isNumber)
        guard !unit.isEmpty, prices[1].drop(while: \.isNumber) == unit else { return false }
        // A bare numeral may repeat an amount, but both explicit prices in
        // the description must include a unit appropriate to this issuer.
        func readAmount(_ text: Substring) -> String? {
            let parts = text.split(whereSeparator: \.isWhitespace)
            guard let first = parts.first, first.first?.isNumber == true else { return nil }
            let digits = first.prefix(while: \.isNumber)
            let rawUnit = first.count == digits.count ? parts.dropFirst().first : first.dropFirst(digits.count)
            guard let rawUnit, postalUnit(rawUnit, issuer: issuer) == String(unit) else { return nil }
            return digits + String(unit)
        }
        if StampVisualMatcher.priceNumerals(face, in: legend) {
            // Require the new price in the added marking as well as the base.
            let variety = stamp.variety.lowercased()
            guard let split = variety.range(of: " on "), label.lowercased().contains("surcharg") else { return false }
            return readAmount(variety[..<split.lowerBound]) == prices[0]
                && readAmount(variety[split.upperBound...]) == prices[1]
                && StampVisualMatcher.priceNumerals(prices[0], in: String(variety[..<split.lowerBound]))
                && StampVisualMatcher.priceNumerals(prices[1], in: String(variety[split.upperBound...]))
        }
        // Malayan state surcharges often spell out the new price.
        guard issuer.hasPrefix("Malaya - "), prices.allSatisfy({ $0.hasSuffix("c") }),
              let amount = Int(prices[0].dropLast()), (2...99).contains(amount),
              StampVisualMatcher.priceNumerals(prices[1], in: legend) else { return false }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .spellOut
        guard let spelled = formatter.string(from: NSNumber(value: amount)) else { return false }
        let state = issuer.dropFirst("Malaya - ".count).lowercased()
        let phrase = state + " " + spelled.replacingOccurrences(of: "-", with: " ") + " cents"
        return [legend, stamp.variety.lowercased()].allSatisfy { text in
            let phraseText = text.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            return (" " + phraseText + " ").contains(" " + phrase + " ")
        }
    }

    // Some catalog snapshots have an empty Hejaz heading and list these
    // stamps under Saudi Arabia with an L prefix. Require the date, marking,
    // printed price and a unique member of the catalogued gold overprint set.
    private static func hejazOverprint(_ stamp: StampIdentification, country: Issuer,
                                       db: OpaquePointer) -> ScottMatch? {
        let number = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let mark = words(stamp.variety)
        let legend = stamp.textOnStamp
        guard stamp.isBackOfBook == false, ["commemorative", "general issues"].contains(stamp.stampCategory.lowercased()),
              stamp.year == "1924", let serial = Int(number), String(serial) == number, serial > 0,
              mark.isSuperset(of: ["gold", "overprint"]), mark.isDisjoint(with: ["surcharge", "surcharged"]),
              words(stamp.variety + " " + stamp.designSubject + " " + stamp.shortDesc).contains("caliphate"),
              StampVisualMatcher.clearMarking(stamp), legend.contains("الهاشمية"), legend.contains("شعبان"),
              legend.contains("الخلافة") || legend.contains("إعلان"), legend.contains("قرش") else { return nil }
        let authority = "Saudi Arabia"
        let amount = denomination(stamp.denomination, issuer: authority, oldPence: false)
        let digits = legend.map { $0.wholeNumberValue.map(String.init) ?? String($0) }.joined()
        let fields = digits.split { !$0.isNumber && $0 != "/" }
        let prices = fields.filter { $0 != "1340" && $0 != "1342" }
        guard fields.contains("1342"),
              prices.count == 1, amount.hasSuffix("pi"),
              denomination(String(prices[0]) + "pi", issuer: authority, oldPence: false) == amount else { return nil }

        // A populated local heading takes precedence. Reject duplicate values
        // and varieties, and never manufacture a number from a set range.
        let sql = """
            SELECT v.ScottNum, v.VarietyDenomination, v.DescriptiveName, v.Perforation
            FROM Varieties v JOIN Countries c ON v.CountryID = c.CountryID
            WHERE c.CountryName = 'Saudi Arabia' AND v.YearIssued = '1924'
              AND v.ScottNum GLOB 'L[0-9]*'
              AND NOT EXISTS (SELECT 1 FROM Varieties WHERE CountryID = ?)
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int(query, 1, country.id) == SQLITE_OK else { return nil }
        func field(_ column: Int32) -> String {
            sqlite3_column_text(query, column).map { String(cString: $0) } ?? ""
        }
        var title: String?
        var value: String?
        var perf = ""
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { return nil }
            let listing = field(0)
            let range = listing.split(separator: "-")
            if range.count == 2, range[1].first == "L",
               let low = Int(range[0].dropFirst()), let high = Int(range[1].dropFirst()),
               low <= serial, serial <= high, words(field(2)).isSuperset(of: ["overprinted", "gold"]) {
                guard title == nil else { return nil }
                title = field(2)
            } else if range.count == 1, catalogDenomination(field(1), issuer: authority, oldPence: false) == amount {
                guard value == nil, listing == "L" + number else { return nil }
                value = field(1)
                perf = field(3)
            }
        }
        guard let title, let value else { return nil }
        let item = ScottMatch.Candidate(number: "L" + number, description: title, year: stamp.year,
                                        denomination: value, perforation: perf)
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number, candidates: [item])
    }

    // Match the complete value in the inscription, separately from the
    // model's denomination. British bases often use a fraction or spell it out.
    private static func officePrice(_ face: String, mark: String, legend: String) -> Bool {
        let text = legend.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "½", with: ".5")
            .replacingOccurrences(of: #"(\d)\s+1/2"#, with: "$1.5", options: .regularExpression)
            .replacingOccurrences(of: "1/2", with: ".5")
        let tokens = text.split { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "/" }
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
        let parts = face.components(separatedBy: " on ")
        if mark == "tangier" {
            if face.hasSuffix("d"), Int(face.dropLast()) != nil {
                return tokens.filter { $0.contains(where: \.isNumber) } == [face]
            }
            let amounts = face.components(separatedBy: "sh")
            return amounts.count == 2 && amounts[1].hasSuffix("p")
                && tokens.contains(amounts[0] + "/" + amounts[1].dropLast())
        }
        guard parts.count == (mark == "eaf" ? 1 : 2), let base = parts.last,
              base.hasSuffix("d") || base.hasSuffix("p") else { return false }
        let value = String(base.dropLast())
        let seen = tokens.contains(value + "d") || (value == "0.5" && tokens.contains(".5d"))
            || zip(tokens, tokens.dropFirst()).contains { amount, unit in
                let printed = amount == ".5" ? "0.5" : amount
                return (printed == value || numberWords[amount] == value) && ["d", "pence", "penny"].contains(unit)
            }
            || (value == "1.5" && tokens.contains(value) &&
                (text.contains("three half pence") || text.contains("three halfpence")))
        guard seen else { return false }
        if mark == "eaf" { return true }
        guard parts[0].hasSuffix("c"), let cents = Int(parts[0].dropLast()) else { return false }
        let units = mark == "agencies" ? ["centimos", "centimes"] : ["cents"]
        return zip(tokens, tokens.dropFirst()).contains { $0 == String(cents) && units.contains($1) }
    }

    // A British base can be nearly identical across several agencies and
    // currency zones. Require the actual office, both prices and an issue date.
    private static func officeChoice(_ rows: [StampVisualMatcher.Entry], stamp: StampIdentification,
                                     mark: String, year: Int, face: String, original: String,
                                     search: StampVisualMatcher.Search?) -> ScottMatch? {
        let occupation = ["bma", "ba", "eaf"].contains(mark)
        let serial = occupation && original.first == "N" ? original.dropFirst() : original[...]
        guard !rows.isEmpty, !serial.isEmpty, serial.allSatisfy(\.isNumber),
              ["general issues", "occupation", "offices abroad", "commemorative"].contains(stamp.stampCategory.lowercased()),
              StampVisualMatcher.clearMarking(stamp), issuerKey(stamp.textOnStamp).split(separator: " ").contains("postage"),
              officePrice(face, mark: mark, legend: stamp.textOnStamp) else { return nil }
        var dated = rows.filter {
            $0.year == year || inIssueRange(year, start: $0.year, issued: $0.candidate.year)
        }
        if dated.isEmpty, mark == "tangier" {
            dated = rows.filter { $0.year.map { abs($0 - year) == 1 } == true }
        }
        // A contemporary definitive can carry the same value and overprint.
        let jubilee = words(stamp.textOnStamp).isSuperset(of: ["silver", "jubilee"])
        if let monarch = overprintedPortrait(stamp.designSubject) {
            dated.removeAll { row in
                guard let described = overprintedPortrait(row.candidate.description) else { return false }
                return described != monarch
            }
        }
        if jubilee {
            dated = dated.filter { words($0.candidate.description).isSuperset(of: ["silver", "jubilee"]) }
        }
        guard dated.count == 1, let winner = dated.first, !winner.edgeConflict,
              winner.candidate.number.allSatisfy(\.isNumber),
              jubilee || !words(winner.candidate.description).contains("jubilee"),
              !rows.contains(where: { $0.key != winner.key && sameIssue($0.candidate.number, winner.candidate.number) })
        else { return nil }
        let item = winner.candidate
        if mark == "tangier", face.hasSuffix("d") {
            guard winner.year == year, words(stamp.variety).contains("tangier"),
                  !colors(winner.color).subtracting(["dark", "light"]).isDisjoint(with: colors(stamp.color)),
                  let hits = search?.hits, hits.count >= 2, hits[0].key == winner.key,
                  hits[1].distance - hits[0].distance >= 25 else { return nil }
        }
        if let measured = gauge(stamp.perforation), let listed = gauge(item.perforation),
           measured.lowerBound > listed.upperBound + 1 || listed.lowerBound > measured.upperBound + 1 { return nil }
        // Check the unfiltered winner before dropping the other currency
        // or administration. A conflicting scan must not confirm the text.
        if let search, let first = search.hits.first, first.key != winner.key,
           first.distance <= 155, search.hits.count >= 2, search.hits[1].distance - first.distance >= 40 {
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil, candidates: [item],
                              uncertainMarkingNumber: ScottConfidence.clean(stamp.scottNumber))
        }
        // British bases are also indexed under Great Britain and other
        // agencies. Compare the leading photos in the confirmed section.
        let pictures = search?.hits.prefix(5).filter { hit in
            hit.distance <= 300 && hit.lines <= 130 && rows.contains { $0.key == hit.key }
        } ?? []
        let agrees = pictures.first?.key == winner.key
        // A date alone cannot select a printing. Keep conflicting pictures,
        // including another version of the same surcharge, out of automatic use.
        if rows.count > 1 && !jubilee && !agrees { return nil }
        if !pictures.isEmpty && !agrees { return nil }
        if !occupation && !agrees && !jubilee { return nil }
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                          candidates: [item], visualNumber: agrees ? item.number : nil,
                          isPhotoOverride: (!occupation && !jubilee) || search?.hits.first?.key != winner.key)
    }

    // Search all years for this issuer. The year is often inferred incorrectly,
    // while the denomination and words on the stamp can be read directly.
    private static func lookup(_ stamp: StampIdentification, face: String, country: Issuer, db: OpaquePointer,
                               front: Data?, hasReverse: Bool,
                               photos: inout [StampVisualMatcher.Entry]?, search: StampVisualMatcher.Search?) -> ScottMatch? {
        let year = issueYear(stamp.year)
        let excluded = words(stamp.country).union(words(country.name))
        let design = words(stamp.designSubject).subtracting(excluded)
        let inscription = words(stamp.textOnStamp).subtracting(excluded)
        let evidence = design.union(inscription).union(words(stamp.shortDesc)).subtracting(excluded)
        let single = ["single", "single stamp"].contains(stamp.format.lowercased().trimmingCharacters(in: .whitespaces))
        if country.name == "Hejaz", single, !hasReverse,
           let historical = hejazOverprint(stamp, country: country, db: db) { return historical }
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
        let checkPair = single && reverse == nil && year != nil && !original.isEmpty
            && ((original.allSatisfy(\.isNumber) && stamp.isBackOfBook == false && face.contains(" on "))
                || (service == .semiPostal && service?.acceptsBase(original) == true && face.contains("+")))
        var pairCount = 0
        var supportedPair: String?
        var originalPriceFits = false
        // Thousands of rows share the same denomination. Parse each spelling
        // only once per scan and keep the original text for display.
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
        let repeatedPrice = parts.count == 1 && !face.isEmpty ? face + " on " + face : nil
        let fallback = photos != nil && year != nil ? SurchargeReview(parts) : nil
        let markWords = photos != nil && !restricted && overprint && year != nil
            ? words(stamp.variety).subtracting(["overprint", "overprinted", "surcharge", "surcharged",
                                                "black", "red", "blue", "green", "violet", "dated"]) : []
        let includeNewspapers = photos != nil && !restricted && overprint
            && StampVisualMatcher.Service.reviewNewspapers(stamp, issuer: country.name, year: year)
        let currency = country.name == britishMorocco ? moroccoCurrency(stamp) : nil
        let office = single && !hasReverse && (country.name == britishMorocco || country.name == eastAfricaForces)
            ? britishOfficeMark(stamp.textOnStamp) : nil
        var officeRows = [StampVisualMatcher.Entry]()
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, !Task.isCancelled else { return nil }
            let value = field(0)
            let issued = field(4)
            let noSubject = sqlite3_column_type(query, 1) == SQLITE_NULL && sqlite3_column_type(query, 2) == SQLITE_NULL
            if noSubject && !canReview && photos == nil && !addedPrint && !checkPair { continue }
            let oldPence = country.usesOldPence(year: issued)
            let cacheKey = (oldPence ? "d:" : "p:") + value
            let normalized = normalizedValues[cacheKey] ?? catalogDenomination(value, issuer: country.name, oldPence: oldPence)
            normalizedValues[cacheKey] = normalized
            let matchesFace = normalized == face
            var reviewOnly = false
            if !matchesFace && !face.isEmpty {
                // A numeral overprint can repeat a price without changing it.
                // With no reported marking, compare a dated catalog surcharge
                // only for review. Never treat it as the unsurcharged stamp.
                if normalized == repeatedPrice && !repeatedMark {
                    guard let year, issueYear(issued) == year,
                          field(9).lowercased().contains("surcharg") else { continue }
                    if field(3).trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == original {
                        originalPriceFits = true
                    }
                    reviewOnly = true
                } else if normalized != donation && normalized != repeatedPrice && !(normalized == newPrice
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
            if checkPair, matchesFace, !field(3).contains("-"), !field(3).contains("–") {
                // Count sparse and unpictured competitors too.
                pairCount += 1
            }
            if !matchesFace && photos == nil { continue }
            let name = field(1).trimmingCharacters(in: .whitespacesAndNewlines)
            let series = field(2).trimmingCharacters(in: .whitespacesAndNewlines)
            let number = field(3).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !number.isEmpty else { continue }
            if let currency, !currency.accepts(number) { continue }
            // Sets can repeat an individual stamp's description and denomination.
            if single && (number.contains("-") || number.contains("–")) { continue }
            if let service, !service.accepts(number) { continue }
            if reviewOnly, service == nil, number.first?.isNumber != true { continue }
            let sparse = name.isEmpty && series.isEmpty
            let catalogYear = issueYear(issued)
            if includeNewspapers, matchesFace, StampVisualMatcher.Service.newspaper.accepts(number),
               let year, let catalogYear, abs(year - catalogYear) <= 12 {
                reviewOnly = true
            }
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
            if let office, matchesFace, let key = UInt32(exactly: sqlite3_column_int64(query, 11)),
               (office == "agencies" && currency != nil || britishOfficeMark(name) == office ||
                (office == "tangier" && country.name == britishMorocco && face.hasSuffix("d")
                 && name.contains("Overprinted Type \"c\"") && number.count == 3 && number.hasPrefix("5"))) {
                let item = ScottMatch.Candidate(number: number, description: name, year: issued,
                                                denomination: value, perforation: perf)
                officeRows.append(.init(key: key, candidate: item, year: catalogYear,
                                        edgeConflict: conflict, color: field(7)))
            }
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
                                     color: field(7), variety: field(9), series: series))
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
            if checkPair, pairCount == 1, sameYear, let year, compatible,
               (service?.acceptsBase(number) ?? number.allSatisfy(\.isNumber)), number != original,
               (service == .semiPostal || !main.isEmpty),
               printedPair(face, stamp: stamp, label: name, issuer: country.name, year: year) {
                supportedPair = number
            }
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
        if let office, let year,
           let choice = officeChoice(officeRows, stamp: stamp, mark: office, year: year,
                                     face: face, original: String(original), search: search) {
            photos = nil
            return choice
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
        let uniquePair = pairCount == 1 && supportedPair == best.candidate.number && !originalPriceFits
            && catalogFace(original, country: country, db: db).map {
                !$0.isEmpty && $0 != face && !$0.contains("?")
            } == true
        let recommended = (best.strong || uniquePair) && clear && !variantChange && !ambiguousPrint && !protectPrint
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

    // British Morocco uses "c" for two currencies. Even the description,
    // value, date and color of the Silver Jubilee pairs can be identical.
    // Use the printed currency only to exclude incompatible catalog sections.
    enum MoroccoCurrency {
        case spanish, french, conflicting

        func accepts(_ number: String) -> Bool {
            guard let section = Int(number.prefix(while: \.isNumber)) else { return false }
            switch self {
            case .spanish: return (1..<200).contains(section)
            case .french: return (400..<500).contains(section)
            case .conflicting: return false
            }
        }
    }

    static func moroccoCurrency(_ stamp: StampIdentification) -> MoroccoCurrency? {
        let text = (stamp.textOnStamp + " " + stamp.denomination)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let units = Set(text.split { !$0.isLetter })
        let spanish = !units.isDisjoint(with: ["centimo", "centimos", "peseta", "pesetas"])
        let french = !units.isDisjoint(with: ["centime", "centimes", "franc", "francs"])
        if spanish && french { return .conflicting }
        if spanish { return .spanish }
        if french { return .french }
        return nil
    }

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
        guard ["Russia", "Poland", "Iran (Persia until 1935)", "Austria", "Laos",
               "Denmark", "Sweden", "Norway"].contains(issuer) else { return nil }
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
        // Keep the original sign in the base, e.g. "3c on $1" or "45pe on £1".
        let digits = right.first == "$" || right.first == "£" ? right.dropFirst().drop(while: \.isWhitespace) : right[...]
        guard digits.first?.isNumber == true || (digits.first == "." && digits.dropFirst().first?.isNumber == true),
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
        // Falkland decimal surcharges can retain "2/-" or "2s" on the
        // shilling base. Keep later decimal-on-decimal prices in new pence.
        let shillingBase = issuer == "Falkland Islands"
            && (right.contains("/-") || right.drop(while: { $0.isNumber || $0.isWhitespace }).first == "s")
        guard !left.hasSuffix("("), !right.contains(")") || (shillingBase && right.hasSuffix(")")) else { return nil }
        func price(_ part: String, oldPence: Bool) -> String? {
            if part.contains("+") { return surtax(part.filter { !$0.isWhitespace }, issuer: issuer) }
            return denomination(part, issuer: issuer, oldPence: oldPence)
        }
        guard var amount = price(left, oldPence: oldPence) else { return nil }
        let sterling = gulfAgencies.contains(issuer)
            && ["a", "r", "np"].contains(amount.drop(while: { $0.isNumber || $0 == "." }))
        guard var base = price(right, oldPence: oldPence || sterling || shillingBase),
              !amount.isEmpty, !base.isEmpty, !amount.contains(" on "), !base.contains(" on ") else { return nil }
        if shillingBase, base.contains(")") { return nil }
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
            // A few Portuguese réis surcharges abbreviate "80r on 150r"
            // as "80 on 150r". Infer only the omitted catalog unit. A scan
            // with a missing price or unit still needs independent evidence.
            if issuer == "Portugal", fields.count == 3, fields[1] == "on",
               fields[0].allSatisfy(\.isNumber), fields[2].last == "r",
               fields[2].count > 1, fields[2].dropLast().allSatisfy(\.isNumber) {
                return "\(fields[0])r on \(fields[2])"
            }
            if fields.count == 3, ["of", "om", "ib", "0n", "in", "over"].contains(fields[1]),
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

    // Inflation issues use both 5000b and 5,000b. Require a complete local
    // unit and full groups of three. Decimal commas still follow the normal
    // parser and an unqualified number is never expanded.
    private static func groupedPrice(_ value: String, issuer: String) -> String? {
        let digits = value.prefix { ($0.isASCII && $0.isNumber) || $0 == "," }
        let groups = digits.split(separator: ",", omittingEmptySubsequences: false)
        guard (2...4).contains(groups.count), (1...3).contains(groups[0].count),
              groups[0].first != "0", groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        var raw = value.dropFirst(digits.count)
        if raw.last == "." { raw = raw.dropLast() }
        let unit = postalUnit(raw, issuer: issuer) ?? String(raw)
        switch (issuer, unit) {
        case ("Bolivia", "b"), ("Venezuela", "b"), ("Brazil", "cr"), ("Peru", "i"),
             ("Argentina", "p"), ("Chile", "p"), ("Colombia", "p"), ("Uruguay", "p"),
             ("Yugoslavia", "d"), ("Turkey", "l"), ("Saudi Arabia", "pi"):
            return groups.joined() + unit
        default: return nil
        }
    }

    static func denomination(_ text: String, issuer: String, oldPence: Bool) -> String {
        var folded = text.folding(options: .widthInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        // The Saudi catalog mixes ¹/₈, 1/8 and ⅛. Preserve mixed-number
        // boundaries while bringing superscripts and Arabic digits together.
        if issuer == "Saudi Arabia", !folded.utf8.allSatisfy({ $0 < 128 }) {
            folded = folded.map { character -> String in
                if character == "⁄" { return "/" }
                if let digit = character.wholeNumberValue, (0...9).contains(digit) { return String(digit) }
                return String(character)
            }.joined()
        }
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
        // Rarotonga issues repeat the pence in Māori. Compare the complete
        // second reading, including the halfpenny, before accepting it.
        if issuer == "Cook Islands", oldPence {
            switch value {
            case "taipene": return "1d"
            case "taipeneeapa": return "1.5d"
            case "ruapene": return "2d"
            case "ruapeneeteapa": return "2.5d"
            case "torupene": return "3d"
            default: break
            }
        }
        if oldPence, value.hasSuffix("/-"), let shillings = Int(value.dropLast(2)),
           (1...20).contains(shillings), value == "\(shillings)/-" { return "\(shillings)sh" }
        if issuer == "Germany", let marks = germanMarks(value) { return marks }
        if issuer == "Switzerland", value.count > 3, value.hasSuffix("(c)"), value.dropLast(3).allSatisfy(\.isNumber) {
            return String(value.dropLast(3)) + "c"
        }
        if issuer == "Albania", value.hasSuffix("(fr.ar)") {
            let price = value.dropLast("(fr.ar)".count)
            let amount = price.prefix(while: \.isNumber)
            if Int(amount) != nil, ["franc", "francs"].contains(price.dropFirst(amount.count)) {
                return amount + "fr"
            }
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
            // A hyphen can separate the whole number from the same fraction
            // in the catalog, as in "1-1/2pi on 30pf".
            var integer = ""
            var fraction = value
            if words.count > 1 && words[0].allSatisfy(\.isNumber) {
                integer = String(words[0])
                fraction = words.dropFirst().joined()
            } else if let first = words.first, let dash = first.firstIndex(of: "-"),
                      dash != first.startIndex, first[..<dash].allSatisfy(\.isNumber) {
                integer = String(first[..<dash])
                fraction = String(value.dropFirst(integer.count + 1))
            }
            let key = String(fraction.prefix(3))
            let eighths = issuer == "Saudi Arabia" ? ["1/8": "⅛", "3/8": "⅜", "5/8": "⅝", "7/8": "⅞"][key] : nil
            guard let glyph = eighths ?? ["1/2": "½", "1/4": "¼", "3/4": "¾"][key],
                  fraction.dropFirst(3).first?.isNumber != true else { return value }
            value = integer + glyph + fraction.dropFirst(3)
        }
        if issuer == "Saudi Arabia" {
            value = value.replacingOccurrences(of: "⅛", with: ".125").replacingOccurrences(of: "⅜", with: ".375")
                .replacingOccurrences(of: "⅝", with: ".625").replacingOccurrences(of: "⅞", with: ".875")
        }
        if issuer == historicChina && value.hasPrefix("nt$") { value.removeFirst(2) }
        if let symbol = value.first, "$£¢¥₩".contains(symbol) {
            value = String(value.dropFirst()) + String(symbol)
        }
        // The source uses decimal commas (3,5a) and thousands separators
        // (1,000r). Keep ambiguous groups of three digits intact.
        if let comma = value.firstIndex(of: ",") {
            if let grouped = groupedPrice(value, issuer: issuer) { return grouped }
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
               "Somalia", "Eritrea", "Haiti", "Portuguese Guinea", "Bolivia", "Venezuela",
               "Argentina", "Chile", "Colombia", "Uruguay", "Brazil", "Yugoslavia", "Turkey"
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
            .replacingOccurrences(of: " 1/4", with: ".25")
            .replacingOccurrences(of: " 3/4", with: ".75")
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
        // The denomination field may contain only the new price. Require the
        // old and new francs to be transcribed in both fields before expanding it.
        if francIssuers.contains(country.name), face.hasSuffix("fr"), face.contains("."),
           !face.contains(" on "), !face.contains("+"),
           let pair = StampVisualMatcher.printedFrancPair(face, stamp: stamp) {
            return pair
        }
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
        case "Saudi Arabia", "Hejaz":
            if ["pi", "pia", "piastre", "piastres", "piaster", "piasters", "قرش", "قروش"].contains(unit) { return "pi" }
        case "Cyprus", "Cilicia", "French Offices in Turkey", "German Offices in Turkey",
             "Austrian Offices in the Turkish Empire", "British Offices in the Turkish Empire",
             "Russian Offices in the Turkish Empire":
            if ["pi", "pia", "piastre", "piastres", "piaster", "piasters"].contains(unit) { return "pi" }
            if ["para", "paras"].contains(unit) { return "pa" }
            if issuer == "Cyprus", ["mil", "mils"].contains(unit) { return "m" }
            if issuer == "German Offices in Turkey" {
                if ["mark", "marks"].contains(unit) { return "m" }
                if ["pfennig", "pfennige", "pfennigs", "pfg"].contains(unit) { return "pf" }
            }
        case "Haiti":
            if ["g", "gourde", "gourdes"].contains(unit) { return "g" }
        case "Macau":
            if ["avo", "avos"].contains(unit) { return "a" }
            if ["r", "reis"].contains(unit) { return "r" }
        case "Straits Settlements":
            if ["anna", "annas"].contains(unit) { return "a" }
        case "Lebanon":
            if ["piastre", "piastres", "piaster", "piasters"].contains(unit) { return "p" }
        case "Somaliland Protectorate":
            if ["rupee", "rupees", "rs"].contains(unit) { return "r" }
            if ["anna", "annas"].contains(unit) { return "a" }
        case britishMorocco:
            if ["centimo", "centimos", "centime", "centimes"].contains(unit) { return "c" }
            if ["pe", "peseta", "pesetas", "pta", "ptas"].contains(unit) { return "pe" }
        case "German Offices in Morocco":
            if ["centimo", "centimos"].contains(unit) { return "c" }
            if ["peseta", "pesetas", "pta", "ptas"].contains(unit) { return "p" }
            if ["pfennig", "pfennige", "pfennigs", "pfg"].contains(unit) { return "pf" }
            if ["mark", "marks"].contains(unit) { return "m" }
        case "Panama":
            if ["centesimo", "centesimos", "centesimodebalboa", "centesimosdebalboa"].contains(unit) { return "c" }
            if ["balboa", "balboas"].contains(unit) { return "b" }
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
            // The catalog distinguishes Chahis (c) from the earlier s values,
            // including surcharges where both occur on the same stamp.
            if ["c", "chahi", "chahis"].contains(unit) { return "c" }
            if ["r", "rial", "rials"].contains(unit) { return "r" }
            if ["k", "kran", "krans", "qiran", "qirans"].contains(unit) { return "k" }
            if ["dinar", "dinars"].contains(unit) { return "d" }
        case "Laos":
            if ["k", "kip", "kips", "ກີບ", "₭"].contains(unit) { return "k" }
            if ["pi", "piastre", "piastres", "piaster", "piasters"].contains(unit) { return "pi" }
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
            if ["g", "groschen", "grosch"].contains(unit) { return "g" }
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
            if ["i", "inti", "intis"].contains(unit) { return "i" }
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
            if issuer == "Germany" {
                if ["gr", "groschen", "grosch"].contains(unit) { return "gr" }
                if ["kr", "kreuzer", "kreuzers"].contains(unit) { return "kr" }
            }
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
        case "Estonia":
            if ["m", "mk", "mark", "marks", "marka"].contains(unit) { return "m" }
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
            if ["fr.ar", "fr·ar", "frar"].contains(unit) { return "fr" }
            if ["f", "frank", "franka"].contains(unit) { return "f" }
            if ["l", "lek", "leke"].contains(unit) { return "l" }
            if ["q", "qind", "qindar", "qindarka"].contains(unit) { return "q" }
        case "Serbia", "Yugoslavia":
            // Local provisionals on Hungarian and Bosnian stamps.
            if issuer == "Yugoslavia" {
                if ["f", "filler", "fillers"].contains(unit) { return "f" }
                if ["k", "kruna", "krune", "krone", "kronen"].contains(unit) { return "k" }
                if ["h", "heller", "hellers"].contains(unit) { return "h" }
            }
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
