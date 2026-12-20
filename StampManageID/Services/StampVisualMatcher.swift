import CryptoKit
import Foundation

// Two normalized edge counts and one broad ink family, aligned by visual-index
// position. Missing evidence is different from a smooth edge or neutral ink.
struct CatalogAppearance {
    var horizontal: UInt8 = 0
    var vertical: UInt8 = 0
    var ink: StampInk?
    var edges: [UInt8] { [horizontal, vertical] }
}

/// Memory-mapped, immutable visual catalog. The row keys only make sense for
/// the exact SQLite file that produced them. An absent or stale index is safe.
struct StampVisualIndex {
    typealias Bits = StampFingerprint.Bits
    private static let headerSize = 80 + 768 * 4
    private let data: Data
    private let count: Int
    private let details: Data?
    private let surchargeData: Data?
    var hasAppearance: Bool { details != nil }
    let center: [Float]

    static let bundled: StampVisualIndex? = {
        guard let url = Bundle.main.url(forResource: "StampVisual", withExtension: "idx"),
              let db = Bundle.main.url(forResource: "cerveau", withExtension: "db") else { return nil }
        return StampVisualIndex(index: url, catalog: db,
                                appearance: Bundle.main.url(forResource: "StampAppearance", withExtension: "idx"),
                                surcharges: Bundle.main.url(forResource: "StampSurcharge", withExtension: "idx"))
    }()

    init?(index: URL, catalog: URL, appearance: URL? = nil, surcharges: URL? = nil) {
        guard let bytes = try? Data(contentsOf: index, options: .alwaysMapped),
              bytes.count >= Self.headerSize, bytes.prefix(8) == Data("SMVIS001".utf8) else { return nil }
        let n = bytes.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 12, as: UInt32.self)) }
        guard n > 0, bytes.count == Self.headerSize + n * 132,
              bytes.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) }) == StampFingerprint.revision,
              let db = try? Data(contentsOf: catalog, options: .alwaysMapped),
              SHA256.hash(data: db).elementsEqual(bytes[16..<48]),
              SHA256.hash(data: bytes.dropFirst(80)).elementsEqual(bytes[48..<80]) else { return nil }
        center = bytes.withUnsafeBytes { Array($0[80..<Self.headerSize].bindMemory(to: Float.self)) }
        data = bytes
        count = n
        // Bind measurements to this exact set and order of catalog images.
        if let appearance, let info = try? Data(contentsOf: appearance, options: .alwaysMapped),
           info.count == 72 + 3 * n, info.prefix(8) == Data("SMAPP001".utf8),
           info[8..<40].elementsEqual(bytes[48..<80]),
           SHA256.hash(data: info.dropFirst(72)).elementsEqual(info[40..<72]) {
            details = info
        } else {
            details = nil
        }
        // Sparse measurements are useful only with their original visual catalog.
        if let surcharges, let extra = try? Data(contentsOf: surcharges, options: .alwaysMapped),
           extra.count >= 72, (extra.count - 72).isMultiple(of: 4 + SurchargePrint.byteCount),
           extra.prefix(8) == Data("SMSUR001".utf8), extra[8..<40].elementsEqual(bytes[48..<80]),
           SHA256.hash(data: extra.dropFirst(72)).elementsEqual(extra[40..<72]) {
            surchargeData = extra
        } else {
            surchargeData = nil
        }
    }

    func surcharge(for key: UInt32) -> SurchargePrint? {
        guard let surchargeData else { return nil }
        return surchargeData.withUnsafeBytes { buffer in
            let stride = 4 + SurchargePrint.byteCount
            var low = 0, high = (buffer.count - 72) / stride
            while low < high {
                let mid = (low + high) / 2
                let offset = 72 + mid * stride
                let id = buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                if id < key { low = mid + 1 }
                else if id > key { high = mid }
                else { return SurchargePrint(bytes: Array(buffer[(offset + 4)..<(offset + stride)])) }
            }
            return nil
        }
    }

    // Sorted UInt32 keys are followed by fixed-width pairs of fingerprints.
    func fingerprints(for key: UInt32) -> (vision: Bits, lines: Bits, appearance: CatalogAppearance)? {
        data.withUnsafeBytes { buffer in
            var low = 0
            var high = count
            while low < high {
                let mid = (low + high) / 2
                let id = buffer.loadUnaligned(fromByteOffset: Self.headerSize + 4 * mid, as: UInt32.self)
                if id < key { low = mid + 1 }
                else if id > key { high = mid }
                else {
                    let start = Self.headerSize + count * 4 + 128 * mid
                    var appearance = CatalogAppearance()
                    if let details {
                        let offset = 72 + 3 * mid
                        appearance.horizontal = details[offset]
                        appearance.vertical = details[offset + 1]
                        appearance.ink = StampInk(rawValue: Int(details[offset + 2]) - 1)
                    }
                    return (buffer.loadUnaligned(fromByteOffset: start, as: Bits.self),
                            buffer.loadUnaligned(fromByteOffset: start + 64, as: Bits.self), appearance)
                }
            }
            return nil
        }
    }
}

enum StampVisualMatcher {
    // Restrict back-of-book retrieval to the observed service. Other services
    // reuse the same artwork, sometimes with only a small change to the legend.
    enum Service: String {
        case official = "O", airPost = "C", postageDue = "J", parcelPost = "Q", semiPostal = "B"
        case berlin = "9N", baranya = "7N", banat = "10N"
        case occupationDue = "NJ", newspaper = "P"

        func accepts(_ number: String) -> Bool {
            // The first and second Baranya issues have different prefixes.
            // Keep suffixes as competitors, but exclude compound services
            // such as NJ (occupation postage due), CB and CO.
            guard number.hasPrefix(rawValue) || (self == .baranya && number.hasPrefix("8N")) else { return false }
            let tail = number.dropFirst(rawValue.count)
            return tail.first?.isNumber == true && tail.drop(while: \.isNumber).allSatisfy(\.isLetter)
        }

        func acceptsBase(_ number: String) -> Bool {
            accepts(number) && number.last?.isNumber == true
        }

        private static func original(_ stamp: StampIdentification) -> String {
            (stamp.scottNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                .drop(while: { $0 == "#" || $0.isWhitespace }).uppercased()
        }

        static func requiresRestriction(_ stamp: StampIdentification) -> Bool {
            // The model sometimes supplies a territorial prefix but leaves
            // the back-of-book flag off. Other occupations use ordinary numbers.
            stamp.isBackOfBook == true || (stamp.stampCategory.lowercased() == "occupation"
                && (original(stamp).drop(while: \.isNumber).first == "N"
                    || nationalBerlinSurcharge(stamp, number: original(stamp))))
        }

        // The model may give the underlying German stamp's ordinary number.
        // Restrict the search to Berlin only with an explicit occupation,
        // named surcharge, territorial inscription and German postal legend.
        private static func nationalBerlinSurcharge(_ stamp: StampIdentification, number: String) -> Bool {
            guard !number.isEmpty, number.allSatisfy(\.isNumber), stamp.country.lowercased() == "germany",
                  let year = Int(stamp.year.prefix(4)), (1948...1949).contains(year) else { return false }
            let marking = StampCatalog.words(stamp.variety)
            return marking.isSuperset(of: ["berlin", "surcharge", "overprint"])
                && StampCatalog.words(stamp.textOnStamp).isSuperset(of: ["deutsche", "post", "berlin"])
        }

        private static func occupation(_ stamp: StampIdentification, number: String) -> Service? {
            if nationalBerlinSurcharge(stamp, number: number) { return .berlin }
            let tail = number.drop(while: \.isNumber)
            guard tail.first == "N", tail.dropFirst().first?.isNumber == true,
                  tail.dropFirst().allSatisfy(\.isNumber),
                  let year = Int(stamp.year.prefix(4)) else { return nil }
            let legend = StampCatalog.words(stamp.textOnStamp)
            let marking = StampCatalog.words(stamp.variety)
            let issuer = StampCatalog.words(stamp.country)
            guard !marking.isDisjoint(with: ["overprint", "overprinted"]) else { return nil }
            // Require a named territory in the lettering and the overprint.
            // A guessed zone alone is unreliable on repeated base designs.
            if issuer.contains("germany") || issuer == ["berlin"] || issuer == ["west", "berlin"] {
                guard (1948...1949).contains(year), berlin.acceptsBase(number),
                      legend.contains("berlin"), marking.contains("berlin") else { return nil }
                return .berlin
            }
            if issuer.contains("hungary"), year == 1919, legend.isSuperset(of: ["baranya", "magyar"]),
               marking.contains("baranya"), stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).contains("1919") {
                return .baranya
            }
            let territory: Set<String> = ["banat", "bacska"]
            if issuer.contains("hungary"), year == 1919, territory.isSubset(of: marking),
               territory.isSubset(of: legend), legend.contains("magyar"),
               stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).contains("1919") {
                return .banat
            }
            return nil
        }

        static func recognized(_ stamp: StampIdentification) -> Service? {
            guard requiresRestriction(stamp) else { return nil }
            let number = original(stamp)
            let category = stamp.stampCategory.lowercased()
            if category == "occupation" {
                return clearMarking(stamp) ? occupation(stamp, number: number) : nil
            }
            if StampCatalog.italianOccupationDue(stamp), clearMarking(stamp) {
                return .occupationDue
            }
            guard let service = Service(rawValue: String(number.prefix(1))), service.acceptsBase(number),
                  clearMarking(stamp, allowSurtax: (service == .semiPostal || service == .airPost)
                    && stamp.denomination.contains("+")) else { return nil }
            let words = StampCatalog.words(stamp.textOnStamp)
            let air = !words.isDisjoint(with: ["airmail", "aerienne", "aereo", "aerea"])
                || words.isSuperset(of: ["air", "mail"]) || stamp.textOnStamp.contains("پست هوائی")
            let official = !words.isDisjoint(with: ["service", "official"])
            guard !air || service == .airPost, !official || service == .official else { return nil }
            switch service {
            case .official:
                func hasOS(_ text: String) -> Bool {
                    let tokens = text.lowercased().split { !$0.isLetter }
                    return tokens.contains("os") || zip(tokens, tokens.dropFirst()).contains { $0 == "o" && $1 == "s" }
                }
                let sudan = stamp.country.lowercased() == "sudan" && words.contains("sudan")
                    && [stamp.textOnStamp, stamp.variety].allSatisfy {
                        $0.uppercased().replacingOccurrences(of: ".", with: "").split { !$0.isLetter }.contains("SG")
                    }
                guard category == "official", !words.contains("army"),
                      official || sudan || (stamp.country.lowercased() == "australia"
                        && hasOS(stamp.textOnStamp) && hasOS(stamp.variety)) else { return nil }
            case .newspaper:
                let mark: Set<String> = ["journaux", "dagbladen"]
                guard ["newspaper", "newspaper stamps"].contains(category),
                      mark.isSubset(of: words), mark.isSubset(of: StampCatalog.words(stamp.variety)) else { return nil }
            case .airPost:
                guard ["air post", "airmail", "air mail"].contains(category), air else { return nil }
            case .postageDue:
                guard category == "postage due", !words.isDisjoint(with: ["porteado", "percevoir", "taxe", "تاقسه"])
                        || stamp.textOnStamp.lowercased().contains("postage due") else { return nil }
            case .parcelPost:
                guard category == "parcel post", words.contains("postcolli")
                        || words.isSuperset(of: ["colis", "postaux"])
                        || words.isSuperset(of: ["parcel", "post"]) else { return nil }
            case .semiPostal:
                let label = StampCatalog.words(stamp.variety)
                guard ["semi-postal", "semi postal", "semipostal"].contains(category),
                      (stamp.denomination.contains("+") && stamp.textOnStamp.contains("+"))
                        || label.isSuperset(of: ["red", "cross"]) || label.contains("charity")
                        || (label.isSuperset(of: ["war", "orphans"]) && stamp.textOnStamp.contains("شهدا")) else { return nil }
            case .berlin, .baranya, .banat, .occupationDue: return nil
            }
            return service
        }
    }

    struct Entry {
        let key: UInt32
        let candidate: ScottMatch.Candidate
        let year: Int?
        var edgeConflict = false
        var incompletePrice = false
        var reviewOnly = false
        var color = ""
        var variety = ""
        var appearance = CatalogAppearance()
    }

    struct Score {
        let entry: Entry
        let vision: Int
        let lines: Int
    }

    private typealias Bits = StampFingerprint.Bits

    @inline(__always)
    private static func distance(_ a: Bits, _ b: Bits) -> Int {
        Int((a ^ b).nonzeroBitCount.wrappedSum())
    }

    static func compare(_ entries: [Entry], index: StampVisualIndex, front: Data,
                        cropped: Bool = false) throws -> [Score] {
        var pictures: [(entry: Entry, vision: Bits, lines: Bits)] = []
        for entry in entries {
            if let pair = index.fingerprints(for: entry.key) {
                var item = entry
                item.appearance = pair.appearance
                pictures.append((item, pair.vision, pair.lines))
            }
        }
        guard !pictures.isEmpty, !Task.isCancelled else { return [] }
        let query = try StampFingerprint.vision(front, center: index.center)
        let windows = try StampFingerprint.windows(front, cropped: cropped)
        guard !windows.isEmpty else { return [] }
        // Bound the more expensive alignment search when the amount was unreadable.
        let ranked = pictures.map { ($0.entry, distance($0.vision, query), $0.lines) }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.key < $1.0.key }
        var scores = [Score]()
        for (entry, vision, lines) in ranked.prefix(1024) {
            if Task.isCancelled { return [] }
            var best = 513
            for crop in windows { best = min(best, distance(lines, crop)) }
            scores.append(Score(entry: entry, vision: vision, lines: best))
        }
        return scores
    }

    struct Decision {
        let entry: Entry
        let automatic: Bool
    }

    // Dates are estimates. Compare across years, but require stronger support
    // outside the original five-year window and when the amount is missing.
    static func choose(_ scores: [Score], year: Int?, hasFace: Bool, textNumber: String? = nil) -> Decision? {
        guard !scores.isEmpty else { return nil }
        func gap(_ s: Score) -> Int {
            guard let year, let issued = s.entry.year else { return 6 }
            return abs(year - issued)
        }
        func rank(_ feature: KeyPath<Score, Int>) -> [Score] {
            func adjusted(_ score: Score) -> Int {
                score[keyPath: feature] + min(12, max(0, gap(score) - 5))
            }
            return scores.sorted { a, b in
                let left = adjusted(a), right = adjusted(b)
                return left == right ? a.entry.key < b.entry.key : left < right
            }
        }
        let vision = rank(\.vision)
        let lines = rank(\.lines)
        func winner(_ order: [Score], _ other: [Score], _ feature: KeyPath<Score, Int>, limit: Int) -> Decision? {
            let best = order[0]
            let distance = best[keyPath: feature]
            guard distance <= limit else { return nil }
            let lead = order.count > 1 ? order[1][keyPath: feature] - distance : 0
            let supported = other.prefix(3).contains { $0.entry.key == best.entry.key }
            let agreement = other[0].entry.key == best.entry.key
            // When one of the two image comparisons backs the catalog's existing
            // recommendation, a competing look-alike is only a review choice.
            let keepText = !agreement && other[0].entry.candidate.number == textNumber
            let clearDesign = feature == \.lines && distance <= 80 && lead >= 40
            let strong = lead >= 20 && (supported || clearDesign)
            let fallback = gap(best) > 5 || !hasFace
            // With a readable amount, a double margin in BOTH comparisons can
            // overcome an estimated date. Still enforce both distance limits.
            let clearPair = agreement && hasFace && order.count > 1 && best.vision <= 160 && best.lines <= 150
                && vision[1].vision - best.vision >= 40 && lines[1].lines - best.lines >= 40
            if strong && (!fallback || clearDesign || clearPair || (agreement && best.lines <= 130)) {
                return Decision(entry: best.entry, automatic: !keepText)
            }
            return nil
        }
        if let decision = winner(vision, lines, \.vision, limit: 160)
            ?? winner(lines, vision, \.lines, limit: 150) { return decision }
        // Corroboration without enough separation is only a manual suggestion.
        if lines[0].entry.key == vision[0].entry.key && lines[0].lines <= 145 && vision[0].vision <= 180 {
            return Decision(entry: lines[0].entry, automatic: false)
        }
        return nil
    }

    // Auxiliary measurements are evidence for distinguishing pictures in a
    // design family. A match on color or edge type by itself never picks a stamp.
    private struct Evidence {
        let ink: StampInk?
        let edges: [UInt8]
        let observedEdge: StampCatalog.Edge?
        let gauge: ClosedRange<Double>?
        let colorWords: Set<String>
        let year: Int?

        init(stamp: StampIdentification, front: Data, year: Int?) {
            self.year = year
            ink = StampInk.corroborated(stamp.color, front: front)
            edges = EdgeCycles.signature(front, inspectMargins: true)
            observedEdge = StampCatalog.edge(stamp.perforation)
            gauge = StampCatalog.gauge(stamp.perforation)
            colorWords = Self.simpleColors(stamp.color)
        }

        private static func simpleColors(_ label: String) -> Set<String> {
            let parts = label.lowercased().split { !$0.isLetter }.map(String.init)
            let palette = Set(parts).subtracting(["and"])
            let known: Set<String> = ["red", "blue", "green", "yellow", "brown", "orange", "violet", "black"]
            return palette.isSubset(of: known) ? palette : []
        }

        func agreesOnColor(_ entry: Entry) -> Bool {
            if let ink {
                let named = StampInk.family(entry.color)
                if let named, named != ink { return false }
                if let scanned = entry.appearance.ink, scanned != ink { return false }
                return named == ink || (entry.color.isEmpty && entry.appearance.ink == ink)
            }
            // Use a two-color description only for corroboration, never exclusion.
            return colorWords.count == 2 && colorWords == Self.simpleColors(entry.color)
        }

        func agreesOnGauge(_ entry: Entry) -> Bool {
            guard let gauge, let listed = StampCatalog.gauge(entry.candidate.perforation) else { return false }
            return abs(listed.lowerBound - gauge.lowerBound) <= 0.25
                && abs(listed.upperBound - gauge.upperBound) <= 0.25
        }

        func separatedByEdge(_ entry: Entry) -> Bool {
            let other = entry.appearance.edges
            guard edges.allSatisfy({ $0 >= 20 }), other.allSatisfy({ $0 >= 20 }) else { return false }
            return zip(edges, other).allSatisfy { abs(Int($0) - Int($1)) >= 5 }
        }

        func agreesOnSpacing(_ entry: Entry) -> Bool {
            let other = entry.appearance.edges
            return zip(edges, other).allSatisfy { $0 >= 20 && $1 >= 20 && abs(Int($0) - Int($1)) <= 2 }
        }

        private var apparentlyUnpunched: Bool {
            // Require either two pairs of continuous edges or one pair plus
            // a compatible observation. Missing borders are not a negative.
            edges == [1, 1] || (edges.contains(1) && !edges.contains(where: { $0 >= 20 })
                && observedEdge == .imperforate)
        }

        func incompatible(_ entry: Entry) -> Bool {
            if let ink {
                let named = StampInk.family(entry.color)
                let printed = entry.appearance.ink
                if let named, ink.conflicts(with: named), printed == nil || printed == named { return true }
            }
            let kind = StampCatalog.edge(entry.candidate.perforation)
            if apparentlyUnpunched && kind == .perforated { return true }
            if kind == .imperforate && edges.allSatisfy({ $0 >= 20 }) { return true }
            return separatedByEdge(entry)
        }

        func agreesOnEdge(_ entry: Entry) -> Bool {
            if apparentlyUnpunched {
                let kind = StampCatalog.edge(entry.candidate.perforation)
                return kind == .imperforate || kind == .rouletted
            }
            return agreesOnSpacing(entry)
        }

        func decision(_ scores: [Score], fallback: Decision?, text: String?) -> Decision? {
            // Preserve a supported result. A direct conflict makes the suggestion
            // review-only. Re-rank only if at least one real competitor was excluded.
            let retained = scores.filter { !incompatible($0.entry) }
            if let fallback, fallback.automatic, !incompatible(fallback.entry) { return fallback }
            let review = fallback.map { Decision(entry: $0.entry, automatic: false) }
            guard retained.count >= 2 else { return review }
            // Continuous margins alone are common to many issues. To promote
            // a new winner require either matching tooth spacing on both axes
            // or independent support from ink, even after a competitor is removed.
            if retained.count < scores.count,
               let choice = choose(retained, year: year, hasFace: true, textNumber: text),
               choice.automatic, !choice.entry.edgeConflict,
               agreesOnSpacing(choice.entry) || agreesOnColor(choice.entry) {
                return choice
            }

            // For a less distinct design, require agreement between the two
            // image comparisons and another independent catalog detail.
            guard ink != nil || colorWords.count == 2 else { return review }
            let vision = retained.sorted { $0.vision < $1.vision }
            let lines = retained.sorted { $0.lines < $1.lines }
            let best = vision[0]
            guard best.entry.key == lines[0].entry.key, !best.entry.edgeConflict,
                  best.vision <= 180, best.lines <= 165,
                  vision[1].vision - best.vision >= 20, lines[1].lines - best.lines >= 20,
                  let year, let issued = best.entry.year, abs(issued - year) <= 5,
                  agreesOnColor(best.entry),
                  agreesOnEdge(best.entry) || issued == year else { return review }
            return Decision(entry: best.entry, automatic: true)
        }
    }

    // The new exceptions require independent evidence that the original number
    // cannot be right. Reject composite values and partial matches inside dates,
    // fractions or decimals. Both amounts are already in catalog units.
    private static func contradictsPrintedAmount(_ face: String, listed: String, legend: String) -> Bool {
        let amount = face.prefix(while: \.isNumber)
        let unit = face.dropFirst(amount.count)
        guard !amount.isEmpty, !unit.isEmpty, unit.allSatisfy(\.isLetter),
              listed.hasSuffix(unit), legend.split(whereSeparator: {
                  !$0.isNumber && !".,/+".contains($0)
              }).contains(amount) else { return false }
        let other = listed.dropLast(unit.count)
        let parts = other.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              parts.count == 1 || parts[1].count <= 2,
              let value = Double(other), let printed = Double(amount) else { return false }
        return value > 0 && printed > 0 && value != printed
    }

    // Accept only an explicit catalog acronym transcribed both on the stamp
    // and in the description of the overprint. Periods may separate initials.
    private static func confirmsOverprint(_ stamp: StampIdentification, description: String) -> Bool {
        func tokens(_ s: String) -> [Substring] {
            s.replacingOccurrences(of: ".", with: "").split { !$0.isLetter && !$0.isNumber }
        }
        let words = tokens(description)
        guard let code = words.last, (3...8).contains(code.count), code.allSatisfy(\.isUppercase),
              words.dropLast().last?.lowercased() == "overprinted" else { return false }
        let label = tokens(stamp.variety)
        let flags: Set<String> = ["no", "not", "without", "unclear", "uncertain", "possible", "possibly",
                                  "suspected", "inverted", "double", "doubled", "error", "missing", "wrong",
                                  "forged", "forgery", "fake", "unverified", "faint", "illegible"]
        guard !stamp.variety.contains("?"), !label.contains(where: { flags.contains($0.lowercased()) }),
              tokens(stamp.textOnStamp).contains(code) else { return false }
        return zip(label, label.dropFirst()).contains { left, right in
            (left == code && right.lowercased() == "overprint")
                || (left.lowercased() == "overprinted" && right == code)
        }
    }

    // Do not upgrade the first review choice in general. Require a shared
    // design term, the same text and image winner, and one issue of that value
    // in the reported year, counting even varieties without catalog photos.
    static func confirmedCorrection(_ decision: Decision, entries: [Entry], scores: [Score],
                                    stamp: StampIdentification, face: String, year: Int?, text: ScottMatch?,
                                    original: String, inkAgrees: Bool, catalogFace: (String) -> String?) -> Bool {
        let entry = decision.entry
        let candidate = entry.candidate
        guard let year, entry.year == year, !original.isEmpty, original.allSatisfy(\.isNumber),
              original != candidate.number, !candidate.number.isEmpty, candidate.number.allSatisfy(\.isNumber),
              text?.recommendedNumber == nil, text?.candidates.first?.number == candidate.number,
              !stamp.variety.lowercased().contains("surcharg"), !stamp.textOnStamp.contains("+"),
              !stamp.textOnStamp.contains("?"),
              !stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).contains(where: {
                  $0.count == 4 && (1840...2099).contains(Int($0) ?? 0) && Int($0) != year
              }),
              !entries.contains(where: { other in
                  guard other.key != entry.key else { return false }
                  if other.year == year || StampCatalog.inIssueRange(year, start: other.year, issued: other.candidate.year) {
                      return true
                  }
                  // Do not resolve a near tie by dropping a pictured design's unscanned sibling.
                  return other.candidate.description == candidate.description
                      && abs((other.year ?? year) - year) <= 5 && !scores.contains { $0.entry.key == other.key }
              }),
              let best = scores.first(where: { $0.entry.key == entry.key }), scores.count > 1,
              let listed = catalogFace(original),
              contradictsPrintedAmount(face, listed: listed, legend: stamp.textOnStamp) else { return false }
        let subject = StampCatalog.words(stamp.designSubject).subtracting(StampCatalog.words(stamp.country))
        guard !subject.isDisjoint(with: StampCatalog.words(candidate.description)) else { return false }

        let others = scores.filter { $0.entry.key != entry.key }
        guard let gauge = StampCatalog.gauge(stamp.perforation),
              let catalog = StampCatalog.gauge(candidate.perforation) else { return false }
        if stamp.variety.lowercased().contains("overprint") || candidate.description.lowercased().contains("overprint") {
            return decision.automatic && inkAgrees && confirmsOverprint(stamp, description: candidate.description)
                && gauge.lowerBound <= catalog.upperBound + 1 && catalog.lowerBound <= gauge.upperBound + 1
                && best.vision <= 160 && best.lines <= 150
                && others.allSatisfy { $0.vision >= best.vision + 20 && $0.lines >= best.lines + 20 }
        }

        // A dated design may be reissued much later with a different gauge.
        // The printed amount, two colors and gauge must support the text choice.
        // A close picture is only discounted when BOTH date and gauge disagree.
        func palette(_ s: String) -> Set<String> {
            var colors = StampCatalog.colors(s)
            // Treat yellow-brown as one ink, with fawn as its catalog synonym.
            if colors.contains("yellow") && colors.contains("brown") {
                colors.subtract(["yellow", "brown"])
                colors.insert("fawn")
            }
            return colors
        }
        let colors = palette(entry.color)
        let inks: Set<String> = ["blue", "green", "red", "orange", "yellow", "brown", "fawn", "black", "violet"]
        guard !decision.automatic, stamp.variety.isEmpty, colors.count == 2, colors.isSubset(of: inks),
              colors == palette(stamp.color), gauge.overlaps(catalog),
              best.vision <= 180, best.lines <= 145 else { return false }
        return others.allSatisfy { other in
            if other.vision >= best.vision + 20 || other.lines >= best.lines + 20 { return true }
            guard let issued = other.entry.year, abs(issued - year) > 5,
                  let alternative = StampCatalog.gauge(other.entry.candidate.perforation) else { return false }
            return alternative.upperBound + 1 < gauge.lowerBound || alternative.lowerBound > gauge.upperBound + 1
        }
    }

    // Parse both values independently. A letter embedded between digits is a
    // monetary separator (1F75). Keep fractions, extras and uncertain readings out.
    static func confirmsValues(_ face: String, legend: String, variety: String = "") -> Bool {
        let parts = face.components(separatedBy: " on ")
        guard parts.count == 2, !legend.contains(where: { "+?/%".contains($0) }) else { return false }
        let tokens = legend.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "," }
        let words = tokens.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
                .replacingOccurrences(of: ",", with: ".") }
        guard !words.contains("or"), !words.contains("and"), !words.contains("no") else { return false }
        func printed(_ value: String) -> Bool {
            let amount = value.prefix { $0.isNumber || $0 == "." }
            let unit = String(value.dropFirst(amount.count))
            guard !amount.isEmpty, !unit.isEmpty, unit.allSatisfy(\.isLetter) else { return false }
            let pieces = amount.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...2).contains(pieces.count), pieces.allSatisfy({ !$0.isEmpty }),
                  pieces.count == 1 || pieces[1].count <= 2 else { return false }
            let names: [String]
            switch unit {
            case "fr": names = ["f", "fr", "franc", "francs"]
            case "c": names = ["c", "centesimi", "centimes", "cents", "ctvs", "centavos"]
            case "m": names = ["m", "mils"]
            case "r": names = ["р", "руб"]
            case "k": names = ["коп"]
            case "a": names = ["anna", "annas"]
            default: return false
            }
            if pieces.count == 2 {
                guard unit == "fr" else { return false }
                let decimals = String(pieces[1]) + (pieces[1].count == 1 ? "0" : "")
                return names.contains { name in
                    let base = String(pieces[0]) + name
                    return words.contains(base + decimals) || words.contains(base + "." + decimals)
                }
            }
            return words.indices.contains { i in
                names.contains { name in
                    let n = String(amount)
                    if words[i] == n + name || words[i] == name + n { return true }
                    guard i + 1 < words.count else { return false }
                    return (words[i] == name && words[i + 1] == n) || (words[i] == n && words[i + 1] == name)
                }
            }
        }
        guard parts[0] != parts[1], parts.allSatisfy(printed) else { return false }
        // Extra numeric groups may indicate a second surcharge. Do not reduce
        // them to just the two amounts that fit one candidate.
        let values = parts.map { String($0.prefix { $0.isNumber || $0 == "." }) }
        let allowed = Set(values.flatMap { value -> [String] in
            let split = value.components(separatedBy: ".")
            guard split.count == 2 else { return [value] }
            return [split[0], split[1] + (split[1].count == 1 ? "0" : "")]
        })
        let numeric = legend.split(whereSeparator: { !$0.isNumber })
        let expectedCount = values.reduce(0) { $0 + ($1.contains(".") ? 2 : 1) }
        guard numeric.count == expectedCount || (numeric.count == expectedCount + 1
              && numeric.first == numeric.dropFirst().first && numeric.first == Substring(values[1])) else { return false }
        return (legend + " " + variety).split(whereSeparator: { !$0.isNumber }).allSatisfy { allowed.contains(String($0)) }
    }

    // Never promote a bare visual suggestion. Require a complete two-way
    // comparison, a contradicted original and independent evidence of the added ink.
    private static func confirmedSurcharge(_ decision: Decision, entries: [Entry], scores: [Score],
                                           stamp: StampIdentification, face: String, original: String,
                                           year: Int?, text: ScottMatch?, evidence: Evidence, front: Data,
                                           index: StampVisualIndex, catalogFace: (String) -> String?) -> Bool {
        guard face.contains(" on "), entries.count == 2, scores.count == 2, let year,
              stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
              text?.recommendedNumber == nil, !original.isEmpty, original.allSatisfy(\.isNumber),
              entries.allSatisfy({ !$0.candidate.number.isEmpty && $0.candidate.number.allSatisfy(\.isNumber)
                  && $0.candidate.number != original }),
              let best = scores.first(where: { $0.entry.key == decision.entry.key }),
              let other = scores.first(where: { $0.entry.key != decision.entry.key }),
              best.vision <= 150, best.lines <= 120, best.vision < other.vision,
              best.lines <= other.lines + 5, let issued = best.entry.year, abs(year - issued) <= 10,
              let rivalYear = other.entry.year, issued != rivalYear,
              let listed = catalogFace(original), listed.first?.isNumber == true, listed != face,
              !listed.contains("+"), !listed.contains("?"),
              evidence.observedEdge == .perforated, let gauge = evidence.gauge,
              confirmsValues(face, legend: stamp.textOnStamp, variety: stamp.variety) else { return false }
        let label = stamp.variety.lowercased()
        let flags: Set<String> = ["no", "not", "without", "uncertain", "unclear", "possible", "possibly",
                                  "suspected", "inverted", "double", "doubled", "multiple", "triple", "error",
                                  "missing", "wrong", "fake", "forged", "forgery", "unverified", "illegible",
                                  "faint", "incomplete", "additional", "second", "reversed", "reprint", "or", "ambiguous", "doubtful", "likely", "probable"]
        let words = label.split { !$0.isLetter }
        let warnings = StampCatalog.words(stamp.shortDesc + " " + stamp.textOnStamp)
        guard warnings.isDisjoint(with: flags) else { return false }
        guard !label.contains("?"), !label.contains("+"), !words.contains(where: { flags.contains(String($0)) }),
              words.filter({ $0 == "surcharge" || $0 == "surcharged" }).count == 1,
              let target = index.surcharge(for: best.entry.key), let rival = index.surcharge(for: other.entry.key),
              target.kind == rival.kind, let scan = SurchargePrint.measure(front), scan.kind == target.kind
        else { return false }
        let distance = scan.distance(to: target)
        let separation = scan.distance(to: rival) - distance
        // Match the design independently of the surcharge amounts. Local
        // synonyms here deliberately leave the general text scorer untouched.
        func subjectWords(_ description: String) -> Set<String> {
            let aliases = ["amphitheatre": "amphitheater", "leone": "lion", "elefante": "elephant"]
            let words = StampCatalog.words(description).subtracting(["roman", "stamp", "currency", "overprint"])
            return Set(words.map { aliases[$0] ?? $0 })
        }
        let subject = subjectWords(stamp.designSubject)
        guard !subject.isDisjoint(with: subjectWords(best.entry.candidate.description)),
              !subject.isDisjoint(with: subjectWords(other.entry.candidate.description)) else { return false }
        switch scan.kind {
        case .overprint:
            return false // Different ink colors are compared separately.
        case .redType:
            // The position of a surcharge can shift. Require a strong match to
            // the numeral shapes as well as the position and the catalog distinction.
            let variants: Set<String> = [best.entry.variety.lowercased(), other.entry.variety.lowercased()]
            let gauges = entries.compactMap { StampCatalog.gauge($0.candidate.perforation) }
            guard variants == ["large digits", "small digits"], !gauges.isEmpty,
                  gauges.allSatisfy({ $0.overlaps(gauge) }),
                  !words.contains("small") || best.entry.variety.lowercased() == "small digits",
                  !words.contains("large") || best.entry.variety.lowercased() == "large digits",
                  words.contains("red"),
                  StampCatalog.colors(stamp.color).isSuperset(of: ["red", "blue"]),
                  StampInk.family(best.entry.color) == .blue, best.entry.appearance.ink == .blue,
                  best.lines < other.lines, !listed.contains(" on "),
                  distance <= 80, separation >= 40, target.distance(to: rival) >= 80,
                  abs(scan.top - target.top) <= 12, abs(scan.bottom - target.bottom) <= 12 else { return false }
            return true
        case .darkBars:
            // An exposed original value at the top must be clearly readable.
            // Do not infer a barred variant from a dark cancellation.
            guard year == issued, abs(issued - rivalYear) > 10,
                  evidence.agreesOnColor(best.entry), evidence.agreesOnGauge(best.entry),
                  evidence.agreesOnSpacing(best.entry), listed.contains(" on "),
                  !words.contains("bars"), !words.contains("obliterated"), !words.contains("barred"),
                  best.entry.variety.isEmpty, other.entry.variety.isEmpty,
                  !words.contains("bar"),
                  StampCatalog.words(best.entry.candidate.description) == StampCatalog.words(other.entry.candidate.description),
                  scan.top <= 3, target.top <= 3, rival.top >= 24, scan.bottom >= 16, target.bottom >= 16,
                  distance <= 36, separation >= 32, target.distance(to: rival) >= 48 else { return false }
            return true
        }
    }

    // The image may settle a surcharge when the price pair is independently
    // legible and the alternative designs or edge types are distinguishable.
    // Do not use this route for different surcharge dies on the same artwork.
    private static func distinctSurcharge(_ decision: Decision, stamp: StampIdentification, face: String,
                                          original: String, listed: String?, year: Int?, text: ScottMatch?,
                                          entries: [Entry], scores: [Score], evidence: Evidence) -> Bool {
        let target = decision.entry
        let candidate = target.candidate
        guard stamp.isBackOfBook == false, text?.recommendedNumber == nil,
              ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
              !original.isEmpty, original.allSatisfy(\.isNumber),
              listed != face, listed?.contains(where: { "+?".contains($0) }) != true,
              !entries.contains(where: { $0.candidate.number == original || $0.incompletePrice }),
              candidate.number.allSatisfy(\.isNumber), let year, let issued = target.year, abs(year - issued) <= 2,
              evidence.observedEdge == .perforated, let gauge = evidence.gauge,
              let perf = StampCatalog.gauge(candidate.perforation),
              gauge.lowerBound <= perf.upperBound + 0.5, perf.lowerBound <= gauge.upperBound + 0.5,
              let best = scores.first(where: { $0.entry.key == target.key }),
              (stamp.variety.isEmpty ? stamp.shortDesc : stamp.variety).lowercased().contains("surcharg"),
              clearMarking(stamp),
              confirmsSurchargeLegend(face, stamp: stamp, issued: issued) else { return false }

        // If the original number isn't listed, require both visual comparisons,
        // two axes of measured spacing and a design named in the inscription.
        let subject = StampCatalog.words(stamp.designSubject)
        let common = subject.intersection(StampCatalog.words(candidate.description))
        if listed == nil {
            return scores.count == entries.count && scores.count > 1 && decision.automatic
                && text?.candidates.first?.number == candidate.number && evidence.agreesOnSpacing(target)
                && best.vision <= 130 && best.lines <= 110 && common.count >= 2
                && !common.isDisjoint(with: StampCatalog.words(stamp.textOnStamp))
                && scores.allSatisfy { $0.entry.key == target.key
                    || ($0.vision >= best.vision + 40 && $0.lines >= best.lines + 40) }
        }
        guard let listed, listed.first?.isNumber == true, best.vision <= 150, best.lines <= 120 else { return false }

        // A single price pair can lack a text match if the catalog names
        // the source country and the scan describes a portrait. Require the issuer
        // in both inscriptions, close linework and two matching edge counts.
        if entries.count == 1 {
            let authority = StampCatalog.words(stamp.country)
            return year == issued && best.lines <= 80 && evidence.agreesOnSpacing(target)
                && !authority.isEmpty && authority.isSubset(of: StampCatalog.words(stamp.textOnStamp))
                && authority.isSubset(of: StampCatalog.words(candidate.description))
                && candidate.description.lowercased().contains("surcharg")
        }

        guard decision.automatic, text?.candidates.first?.number == candidate.number,
              !listed.contains(" on "), scores.count == 2,
              let other = scores.first(where: { $0.entry.key != target.key }),
              other.entry.candidate.number.allSatisfy(\.isNumber),
              other.vision >= best.vision + 30, other.lines > best.lines else { return false }
        guard common.contains(where: { $0.count >= 6 }) else { return false }
        if entries.count == 2, evidence.agreesOnSpacing(target),
           other.lines >= best.lines + 30, other.entry.year == issued {
            let rival = StampCatalog.words(other.entry.candidate.description)
            return common.isDisjoint(with: rival) && subject.intersection(rival).count < common.count
        }
        // Perforated and imperforate versions can share the entire design.
        // Only disregard unpictured suffixes explicitly cataloged as errors or pairs.
        guard abs(year - issued) <= 1, best.vision <= 130, other.lines >= best.lines + 15,
              StampCatalog.edge(other.entry.candidate.perforation) == .imperforate,
              other.entry.candidate.description == candidate.description,
              zip(evidence.edges, target.appearance.edges).contains(where: {
                  $0 >= 20 && $1 >= 20 && abs(Int($0) - Int($1)) <= 2
              }) else { return false }
        return entries.allSatisfy { entry in
            if entry.key == target.key || entry.key == other.entry.key { return true }
            let base = entry.candidate.number.prefix(while: \.isNumber)
            return (base == candidate.number || base == other.entry.candidate.number)
                && entry.candidate.number.last?.isLetter == true
                && !StampCatalog.words(entry.variety).isDisjoint(with: ["double", "inverted", "pair"])
        }
    }

    static func confirmsSurchargeLegend(_ face: String, stamp: StampIdentification, issued: Int) -> Bool {
        let parts = face.components(separatedBy: " on ")
        let legend = stamp.textOnStamp.lowercased()
        guard parts.count == 2, !legend.contains(where: { "+?%".contains($0) }) else { return false }
        // A slash in the British base value separates shillings and pence.
        if parts[0].hasSuffix("np"), parts[1].contains("sh"), parts[1].hasSuffix("p") {
            let base = parts[1].dropLast().replacingOccurrences(of: "sh", with: "/")
            let label = parts[0] + base
            let printed = legend.filter { !$0.isWhitespace }
            return printed.hasSuffix(label)
                && !printed.dropLast(label.count).contains(where: { $0.isNumber || $0 == "/" })
                && stamp.variety.split(whereSeparator: { !$0.isNumber }).allSatisfy {
                    legend.split(whereSeparator: { !$0.isNumber }).contains($0)
                }
        }
        var tokens = legend.split(whereSeparator: \.isWhitespace).map(String.init)
        let numbers = tokens.compactMap(Int.init)
        // Remove a printed anniversary span only if both years are consistent
        // with the centenary inscription, never two arbitrary extra amounts.
        if tokens.contains("centenario"), numbers.count >= 2, issued >= 1000,
           (1000...issued).contains(numbers[0]), ((issued - 5)...issued).contains(numbers[1]),
           numbers[0] < numbers[1], (numbers[1] - numbers[0]).isMultiple(of: 100),
           let start = tokens.firstIndex(of: String(numbers[0])), start + 1 < tokens.count,
           tokens[start + 1] == String(numbers[1]) {
            tokens.removeSubrange(start...start + 1)
        }
        // Written kopek amount between the numeral and its abbreviated unit.
        if parts[0].hasSuffix("r"), parts[1].hasSuffix("k"), tokens.count >= 3,
           tokens[0] == String(parts[1].dropLast()), tokens[1].allSatisfy(\.isLetter),
           tokens[2] == "коп.", let kopeks = Int(tokens[0]), (1...999).contains(kopeks) {
            let spelling = NumberFormatter()
            spelling.locale = Locale(identifier: "ru_RU")
            spelling.numberStyle = .spellOut
            guard spelling.string(from: NSNumber(value: kopeks)) == tokens[1] else { return false }
            tokens.remove(at: 1)
        }
        // In escudos the sign separates whole units from centavos (4$50).
        // Match a complete price token, never two unrelated numbers.
        if parts[1].hasSuffix("e"), parts[0].hasSuffix("c"),
           tokens.contains("esc.") || tokens.contains("escudos") {
            let amount = parts[1].dropLast().split(separator: ".", omittingEmptySubsequences: false)
            guard amount.count == 2, !amount[0].isEmpty, amount[0].allSatisfy(\.isNumber),
                  (1...2).contains(amount[1].count), amount[1].allSatisfy(\.isNumber) else { return false }
            let cents = String(amount[1]) + (amount[1].count == 1 ? "0" : "")
            let printed = String(amount[0]) + "$" + cents
            let price = String(parts[0].dropLast())
            let allowed = [price, String(amount[0]), cents]
            guard let value = Int(price), value > 0, parts[0] == String(value) + "c",
                  tokens.filter({ $0 == printed }).count == 1,
                  tokens.filter({ $0 != printed && $0.contains(where: \.isNumber) }) == [price],
                  stamp.variety.split(whereSeparator: { !$0.isNumber }).allSatisfy({ allowed.contains(String($0)) })
            else { return false }
            return zip(tokens, tokens.dropFirst()).contains {
                $0 == price && ["c", "c.", "centavos"].contains($1)
            }
        }
        // Dutch surcharges can spell the new price out over a numeric base.
        // Read the complete inscription, retaining the two units and order.
        if parts.allSatisfy({ $0.hasSuffix("c") }), tokens.contains("nederland"),
           let price = Int(parts[0].dropLast()), (1...999).contains(price) {
            let spelling = NumberFormatter()
            spelling.locale = Locale(identifier: "nl_NL")
            spelling.numberStyle = .spellOut
            if let name = spelling.string(from: NSNumber(value: price)), tokens.contains(name) {
                let base = String(parts[1].dropLast())
                let phrase = tokens.filter { $0 != "nederland" }
                return parts[0] != parts[1] && Int(base) != nil
                    && (phrase == [name, "cent", base, "ct"] || phrase == [name, "cent", base, "ct."])
                    && stamp.variety.lowercased().split(whereSeparator: { !$0.isLetter }).contains(Substring(name))
                    && stamp.variety.split(whereSeparator: { !$0.isNumber }).allSatisfy { $0 == base || $0 == String(price) }
            }
        }
        return confirmsValues(face, legend: tokens.joined(separator: " "), variety: stamp.variety)
    }

    // A typographed territorial overprint may repeat the country name in
    // the base inscription. Require a separate literal mark, the catalog's
    // explicit base reference and a clear image lead over the proposed issue.
    private static func printedAuthority(_ decision: Decision, stamp: StampIdentification, face: String,
                                         original: String, entries: [Entry], scores: [Score], year: Int?,
                                         evidence: Evidence) -> Bool {
        let target = decision.entry
        let variety = StampCatalog.words(stamp.variety)
        guard stamp.stampCategory.lowercased() == "general issues", clearMarking(stamp),
              variety.isSuperset(of: ["typographed", "overprint"]),
              variety.isDisjoint(with: ["handstamp", "handstamped", "surcharge", "surcharged"]),
              let year, let issued = target.year, abs(year - issued) <= 1,
              let price = Int(face.dropLast()), price > 0, face.hasSuffix("c"),
              evidence.observedEdge == .perforated,
              evidence.agreesOnColor(target), evidence.agreesOnSpacing(target),
              let gauge = evidence.gauge, let catalog = StampCatalog.gauge(target.candidate.perforation),
              gauge.overlaps(catalog),
              let best = scores.first(where: { $0.entry.key == target.key }),
              best.vision <= 130, best.lines <= 110,
              scores.allSatisfy({ $0.entry.key == target.key || ($0.vision > best.vision && $0.lines > best.lines) }),
              let proposed = scores.first(where: { $0.entry.candidate.number == original }),
              proposed.vision >= best.vision + 40, proposed.lines >= best.lines + 40 else { return false }

        let parts = target.candidate.description.components(separatedBy: " Overprinted ")
        guard parts.count == 2, let base = parts[0].split(separator: "#").last,
              base.allSatisfy(\.isNumber), base != original,
              let source = scores.first(where: { $0.entry.candidate.number == base }),
              source.lines >= best.lines + 20,
              StampCatalog.words(source.entry.candidate.description).intersection(StampCatalog.words(stamp.designSubject)).count >= 2
        else { return false }
        let mark = parts[1]
        let fields = stamp.textOnStamp.uppercased().split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        let amounts = stamp.textOnStamp.split(whereSeparator: { !$0.isNumber })
        guard mark == mark.uppercased(), mark.split(separator: " ").count >= 2,
              fields.filter({ $0 == mark }).count == 1,
              fields.contains(where: { $0 != mark && !StampCatalog.words($0).isDisjoint(with: StampCatalog.words(mark)) }),
              amounts.count == 2, amounts.allSatisfy({ $0 == String(price) }) else { return false }
        return entries.allSatisfy { other in
            if other.key == target.key { return true }
            let sibling = other.candidate.number.prefix(while: \.isNumber) == target.candidate.number
            let description = other.candidate.description.uppercased()
            if sibling || (description.contains(mark) && (description.contains("OVERPRINT") || description.contains("OVPT"))) {
                return sibling && StampCatalog.words(other.variety).contains("handstamped")
            }
            return other.year != issued || scores.contains(where: { $0.entry.key == other.key })
        }
    }

    private static func clearMarking(_ stamp: StampIdentification, allowSurtax: Bool = false) -> Bool {
        // Two bars are a feature of one surcharge, unlike a double impression.
        let words = (stamp.variety.isEmpty ? stamp.shortDesc : stamp.variety).lowercased().split { !$0.isLetter }
        let flags: Set<Substring> = ["no", "not", "without", "unclear", "uncertain", "possible", "possibly",
                                     "suspected", "inverted", "double", "doubled", "error", "missing", "wrong", "forged",
                                     "fake", "unverified", "faint", "illegible", "multiple", "or", "reprint", "triple",
                                     "forgery", "reversed", "incomplete", "additional", "second", "ambiguous", "doubtful"]
        let symbols = allowSurtax ? "?%" : "+?%"
        return !(stamp.variety + stamp.textOnStamp).contains(where: { symbols.contains($0) })
            && !words.indices.contains { i in
                guard flags.contains(words[i]) else { return false }
                if words[i] == "double" {
                    let object = words.dropFirst(i + 1).drop {
                        ["horizontal", "vertical", "obliterating", "black"].contains($0)
                    }.first
                    if object == "bars" || object == "lines" { return false }
                }
                return true
            }
    }

    // On transferred issues, the postal authority can be the overprint.
    // Require it in the actual lettering as well as in the variety description.
    // Keep unpictured contemporaries and alternative printings as competitors.
    private static func authorityOverprint(_ decision: Decision, stamp: StampIdentification, face: String,
                                           entries: [Entry], scores: [Score], year: Int?, listed: String?,
                                           evidence: Evidence) -> Bool {
        let entry = decision.entry
        let name = stamp.country.lowercased().split { !$0.isLetter }
        let mark = stamp.variety.lowercased().split { !$0.isLetter }
        let legend = stamp.textOnStamp.lowercased().split { !$0.isLetter }
        // A dotted territorial abbreviation must spell the issuer's initials
        // in both transcriptions and the catalog. Do not infer it from the
        // coat of arms or the original authority on the underlying design.
        if name.count >= 3, face.hasSuffix("sh"), let listed, listed != face,
           listed.first?.isNumber == true, !listed.contains(where: { "+?".contains($0) }),
           decision.automatic, let year, entry.year == year, clearMarking(stamp),
           stamp.stampCategory.lowercased() == "general issues",
           evidence.agreesOnGauge(entry), scores.count > 1, scores.count == entries.count,
           let best = scores.first(where: { $0.entry.key == entry.key }), best.lines <= 145, best.vision <= 130,
           scores.allSatisfy({ $0.entry.key == entry.key ||
               ($0.vision >= best.vision + 40 && $0.lines >= best.lines + 40) }),
           writtenPrice(face, legend: stamp.textOnStamp) {
            let initials = name.map { String($0.prefix(1)) }.joined(separator: ".") + "."
            return [stamp.textOnStamp, stamp.variety, entry.candidate.description].allSatisfy {
                $0.lowercased().split(whereSeparator: \.isWhitespace).contains(Substring(initials))
            } && !entries.contains { $0.key != entry.key && $0.candidate.description.lowercased().contains(initials) }
        }
        guard decision.automatic, let year, let issued = entry.year, abs(issued - year) <= 1,
              let listed, let cost = Int(face.dropLast()), cost > 0, face.hasSuffix("c"),
              !listed.isEmpty, listed != face, !listed.contains(" on "), !listed.contains("+"),
              listed.first?.isNumber == true, (listed.hasSuffix("c") || listed.hasSuffix("$")),
              !listed.dropLast().isEmpty, listed.dropLast().allSatisfy(\.isNumber),
              stamp.stampCategory.lowercased() == "general issues",
              clearMarking(stamp), name.count >= 2, name.allSatisfy({ $0.count >= 3 }),
              (" " + mark.joined(separator: " ") + " ").contains(" " + name.joined(separator: " ") + " overprint "),
              (" " + legend.joined(separator: " ") + " ").contains(" " + name.joined(separator: " ") + " "),
              !mark.contains("surcharge"), !mark.contains("surcharged"),
              legend.contains("cents") || legend.contains("cent"),
              !StampCatalog.words(entry.candidate.description).isDisjoint(with: StampCatalog.words(stamp.designSubject)),
              evidence.observedEdge == .perforated, evidence.agreesOnSpacing(entry),
              let best = scores.first(where: { $0.entry.key == entry.key }), best.lines <= 100, best.vision <= 145,
              scores.count > 1, scores.count == entries.count, !entries.contains(where: { other in
                  other.key != entry.key && abs((other.year ?? year) - year) <= 1
              }),
              scores.allSatisfy({ $0.entry.key == entry.key
                  || ($0.vision >= best.vision + 20 && $0.lines >= best.lines + 40) }) else { return false }
        let amounts = stamp.textOnStamp.split { !$0.isNumber && !".,".contains($0) }.filter { $0.contains(where: \.isNumber) }
        return amounts.count == 2 && amounts.allSatisfy { $0 == String(cost) }
    }

    // A lone same-value picture has no runner-up to establish a margin.
    // For a dated air post surcharge, require the original value, new value,
    // ink, date, perforations and both image comparisons to agree independently.
    private static func datedAirPost(_ score: Score, stamp: StampIdentification, face: String,
                                     year: Int?, listed: String?, evidence: Evidence) -> Bool {
        let entry = score.entry
        let values = face.components(separatedBy: " on ")
        let label = StampCatalog.words(stamp.variety + " " + stamp.color)
        let description = StampCatalog.words(entry.candidate.description + " " + entry.variety)
        let measurements = zip(evidence.edges, entry.appearance.edges)
        let specifiedInk = StampCatalog.colors(stamp.variety).intersection(["red", "blue", "black", "green", "brown"])
        guard values.count == 2, values[0] != values[1],
              let listed, listed.hasSuffix("fr"), !listed.dropLast(2).isEmpty,
              listed.dropLast(2).allSatisfy(\.isNumber),
              values.allSatisfy({ $0.hasSuffix("fr") && !$0.dropLast(2).isEmpty && $0.dropLast(2).allSatisfy(\.isNumber) }),
              score.vision <= 140, score.lines <= 80, !entry.edgeConflict, !evidence.incompatible(entry),
              evidence.observedEdge == .perforated, let gauge = evidence.gauge,
              let catalog = StampCatalog.gauge(entry.candidate.perforation),
              gauge.lowerBound <= catalog.upperBound + 0.5, catalog.lowerBound <= gauge.upperBound + 0.5,
              measurements.contains(where: { $0 >= 20 && $1 >= 20 && abs(Int($0) - Int($1)) <= 2 }),
              let year, entry.year == nil || entry.year == year,
              description.isSuperset(of: ["surcharged", "red"]), label.contains("red"),
              specifiedInk.isEmpty || specifiedInk == ["red"],
              !StampCatalog.words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]),
              clearMarking(stamp) else { return false }

        if score.vision <= 130, score.lines <= 70, !values.contains(listed),
           confirmsDatedValues(face, legend: stamp.textOnStamp, variety: stamp.variety, year: year) { return true }
        // A commemorative airmail issue can carry just a year. Require its
        // event in the design, catalog and inscription, and both printed prices.
        func eventWords(_ words: Set<String>) -> Set<String> {
            Set(words.map { $0.hasPrefix("olympi") ? "olympic" : $0 })
        }
        let common = eventWords(description).intersection(eventWords(StampCatalog.words(stamp.designSubject)))
        let events = common.filter { $0.count >= 4 && !["surcharged", "overprint", "overprinted"].contains($0) }
        let legend = eventWords(StampCatalog.words(stamp.textOnStamp))
        guard evidence.agreesOnGauge(entry), events.count >= 2, !events.isDisjoint(with: legend) else { return false }
        return confirmsEventValues(face, legend: stamp.textOnStamp, variety: stamp.variety, year: year)
    }

    static func confirmsEventValues(_ face: String, legend: String, variety: String, year: Int) -> Bool {
        // Transcriptions may delimit inscription lines with a semicolon or
        // a spaced slash. Preserve embedded fraction bars and all numerals.
        let tokens = legend.replacingOccurrences(of: " / ", with: " ")
            .split { $0.isWhitespace || $0 == ";" }
        let date = String(year)
        guard (1840...2099).contains(year), tokens.filter({ $0 == date }).count == 1,
              !face.contains(date) else { return false }
        let label = variety.split(whereSeparator: \.isWhitespace).filter { $0 != date }.joined(separator: " ")
        return confirmsValues(face, legend: tokens.filter { $0 != date }.joined(separator: " "), variety: label)
    }

    static func confirmsDatedValues(_ face: String, legend: String, variety: String, year: Int) -> Bool {
        let values = face.components(separatedBy: " on ")
        guard values.count == 2, values.allSatisfy({ $0.hasSuffix("fr") }),
              !legend.contains(where: { "+?%".contains($0) }) else { return false }
        // A separate date field may also contain day numbers. Never discard a
        // third price or accept a date inferred solely from the model's year.
        let fields = legend.lowercased().split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        let dated = fields.filter { $0.split(whereSeparator: { !$0.isNumber }).contains(Substring(String(year))) }
        guard dated.count == 1, let date = dated.first,
              !StampCatalog.words(date).isDisjoint(with: ["janvier", "fevrier", "mars", "avril", "mai", "juin",
                                                          "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]),
              !date.lowercased().split(whereSeparator: { !$0.isLetter }).contains(where: {
                  ["f", "fr", "franc", "francs", "c", "centimes"].contains($0)
              }),
              date.split(whereSeparator: { !$0.isNumber }).allSatisfy({ part in
                  part == Substring(String(year)) || (1...31).contains(Int(part) ?? 0)
              }) else { return false }
        let marks = fields.filter { $0 != date && $0.contains(where: \.isNumber) }
        let amounts = values.map { String($0.dropLast(2)) }
        let allowed = Set(legend.split(whereSeparator: { !$0.isNumber }))
        guard variety.split(whereSeparator: { !$0.isNumber }).allSatisfy(allowed.contains),
              marks.count == 2, marks.allSatisfy({ mark in
                  let compact = mark.filter { !$0.isWhitespace }
                  return amounts.contains { compact == $0 + "f" || compact == $0 + "fr" }
              }) else { return false }
        return confirmsValues(face, legend: marks.joined(separator: " "))
    }

    // A single photographed design can survive because the rest of the
    // catalog is missing pictures. Require a single *catalog entry* instead,
    // both printed prices, and evidence independent of the model's number.
    private static func singleSurcharge(_ score: Score, stamp: StampIdentification, face: String,
                                        year: Int?, listed: String?, text: ScottMatch?, evidence: Evidence) -> Bool {
        let target = score.entry
        let candidate = target.candidate
        guard stamp.isBackOfBook == false, ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
              candidate.number.allSatisfy(\.isNumber), let year, let issued = target.year,
              let listed, listed.first?.isNumber == true, listed != face, !listed.contains(where: { "+?".contains($0) }),
              stamp.variety.lowercased().contains("surcharg"), clearMarking(stamp),
              evidence.observedEdge == .perforated, !target.incompletePrice,
              let gauge = evidence.gauge, let perf = StampCatalog.gauge(candidate.perforation),
              gauge.lowerBound <= perf.upperBound + 0.5, perf.lowerBound <= gauge.upperBound + 0.5,
              confirmsSurchargeLegend(face, stamp: stamp, issued: issued) else { return false }
        let common = StampCatalog.words(candidate.description).intersection(StampCatalog.words(stamp.designSubject))
        let namesSurcharge = candidate.description.lowercased().contains("surcharg")
        if evidence.agreesOnSpacing(target) {
            // A measured match along both edges outweighs a gauge estimate.
            if abs(year - issued) <= 1, score.lines <= 100, score.vision <= 170,
               !common.isDisjoint(with: StampCatalog.words(stamp.textOnStamp)) { return true }
            return issued == year && namesSurcharge && !common.isEmpty
                && text?.candidates.first?.number == candidate.number && evidence.agreesOnGauge(target)
                && score.vision <= 200 && score.lines <= 175
        }
        guard namesSurcharge, score.lines <= 125, abs(year - issued) <= 5 else { return false }
        if score.vision <= 160 && evidence.agreesOnGauge(target) { return true }
        // Where only a base number is given, the design must be in the
        // inscription as well as the description, with near-contemporary dates.
        return score.vision <= 190 && abs(year - issued) <= 1 && candidate.description.contains("#")
            && gauge.overlaps(perf) && StampCatalog.words(stamp.designSubject)
                .intersection(StampCatalog.words(stamp.textOnStamp)).contains { $0.count >= 5 }
    }

    // Require an amount next to its unit and no other unexplained numbers.
    // A calendar year is permitted only when explicitly requested by the caller.
    static func printedPrice(_ face: String, legend: String, year: Int? = nil) -> Bool {
        let amount = face.prefix(while: \.isNumber)
        let fields = legend.replacingOccurrences(of: " / ", with: " ")
        guard let value = Int(amount), value > 0,
              !fields.contains(where: { "?+%/$".contains($0) }) else { return false }
        let units: Set<String>
        switch face.dropFirst(amount.count) {
        case "r": units = ["rs", "rupees", "reis"]
        case "d", "p": units = ["d", "pence"]
        case "pf": units = ["pf", "pfennig"]
        case "f": units = ["f", "filler"]
        default: return false
        }
        let parts = legend.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en_US_POSIX"))
            .split { !$0.isNumber && !$0.isLetter }.map(String.init)
        let digits = legend.split { !$0.isNumber }
        let prices = digits.filter { Int($0) != year }
        guard !prices.isEmpty, prices.count <= (year == nil ? 1 : 2), prices.allSatisfy({ $0 == amount }),
              digits.count == prices.count + (year == nil ? 0 : 1) else { return false }
        return parts.indices.contains { i in
            units.contains { unit in
                parts[i] == String(amount) + unit ||
                    (parts[i] == String(amount) && i + 1 < parts.count && parts[i + 1] == unit)
            }
        }
    }

    // Service markings (e.g. SERVICE or POSTCOLLI) have already been
    // checked in Service.recognized. Never infer a suffix or decide between
    // multiple printings from a portrait or a postal emblem alone.
    private static func serviceCorrection(_ service: Service, best: Score, stamp: StampIdentification,
                                          face: String, listed: String?, year: Int?, entries: [Entry],
                                          scores: [Score], evidence: Evidence) -> Bool {
        let target = best.entry
        guard let year, let issued = target.year, let listed, listed != face,
              listed.first?.isNumber == true, !listed.contains(where: { "?+".contains($0) }),
              evidence.observedEdge == .perforated, !entries.contains(where: { $0.incompletePrice }),
              stamp.variety.lowercased().contains("overprint") || stamp.variety.lowercased().contains("surcharg")
        else { return false }
        if service == .parcelPost {
            // Both values, the overprint ink and the measurements of the
            // frame must agree even on a unique parcel post surcharge.
            let inks: Set<String> = ["green", "blue", "red", "black", "violet"]
            let named = StampCatalog.colors(stamp.variety).intersection(inks)
            return entries.count == 1 && best.vision <= 125 && best.lines <= 115
                && abs(year - issued) <= 5 && evidence.agreesOnSpacing(target)
                && named.count == 1 && named.isSubset(of: StampCatalog.colors(stamp.color))
                && named.isSubset(of: StampCatalog.colors(target.candidate.description))
                && confirmsValues(face, legend: stamp.textOnStamp, variety: stamp.variety)
        }
        guard evidence.agreesOnGauge(target), abs(year - issued) <= 1,
              printedPrice(face, legend: stamp.textOnStamp, year: service == .baranya ? issued : nil)
        else { return false }
        if service == .official, entries.count == 1 {
            let subject = StampCatalog.words(stamp.designSubject)
            return year == issued && best.vision <= 125 && best.lines <= 180 && subject.count >= 2
                && subject.isSubset(of: StampCatalog.words(target.candidate.description))
                && StampCatalog.words(target.candidate.description).contains(where: { $0.hasPrefix("ov") })
        }
        guard [.official, .postageDue, .baranya].contains(service), evidence.agreesOnSpacing(target),
              scores.count > 1, best.vision <= 150, best.lines <= 145,
              scores.allSatisfy({ $0.entry.key == target.key ||
                  ($0.vision >= best.vision + 25 && $0.lines >= best.lines + 30) }),
              entries.allSatisfy({ item in
                  if item.key == target.key { return true }
                  if service == .baranya { return scores.contains { $0.entry.key == item.key } }
                  // A variant of another issue decades later isn't a variant
                  // of this candidate. Protect every suffix of the winner.
                  let number = item.candidate.number
                  let sibling = number.hasPrefix(target.candidate.number)
                      && number.dropFirst(target.candidate.number.count).allSatisfy(\.isLetter)
                  guard !sibling, let otherYear = item.year else { return false }
                  return abs(otherYear - issued) > 2
                      && !StampCatalog.inIssueRange(issued, start: otherYear, issued: item.candidate.year)
              }) else { return false }
        let label = target.candidate.description.lowercased()
        if let mark = label.range(of: "overprinted in ") {
            let inks: Set<String> = ["red", "green", "blue", "black", "violet", "brown", "orange"]
            let observed = StampCatalog.colors(stamp.variety).intersection(inks)
            var expected = StampCatalog.colors(String(label[mark.upperBound...]))
            if expected.contains("carmine") || expected.contains("scarlet") { expected.insert("red") }
            if !observed.isEmpty && !expected.isDisjoint(with: inks) && observed.isDisjoint(with: expected) {
                return false
            }
        }
        return service == .baranya ? label.contains("baranya") : label.contains("overprint") || label.contains("ovpt")
    }

    // A year in an anniversary inscription may accompany a day of the
    // month. Accept the same numbers in local digits, but no extra price.
    static func annualLegend(_ legend: String, amount: Int, year: Int) -> Bool {
        let months = ["january", "february", "march", "april", "may", "june",
                      "july", "august", "september", "october", "november", "december"]
        let words = legend.lowercased().split { !$0.isLetter && !$0.isNumber }
        var allowed: Set<Int> = [amount, year]
        for (word, number) in zip(words, words.dropFirst()) where months.contains(String(word)) {
            if let day = Int(number), (1...31).contains(day) { allowed.insert(day) }
        }
        let tokens = legend.split { !$0.isNumber }.map { digits in
            digits.compactMap(\.wholeNumberValue).map(String.init).joined()
        }
        return amount > 0 && tokens.contains(String(amount)) && tokens.filter { $0 == String(year) }.count == 1
            && tokens.allSatisfy { Int($0).map(allowed.contains) == true }
    }

    // Annual and territorial overprints may share all of the base artwork.
    // Require a geometric ink measurement plus the literal marking. Search
    // the complete price group so an unpictured alternative still blocks a tie.
    private static func redOverprint(_ stamp: StampIdentification, face: String, year: Int?, front: Data,
                                      entries: [Entry], scores: [Score], evidence: Evidence) -> Entry? {
        let marking = StampCatalog.words(stamp.variety)
        guard let year, marking.isSuperset(of: ["red", "overprint"]), clearMarking(stamp),
              marking.isDisjoint(with: ["black", "surcharge", "surcharged"]),
              evidence.observedEdge == .perforated, !face.isEmpty,
              !face.contains(" on "), !face.contains("+"), scores.count >= 2 else { return nil }
        let matches: [Entry]
        let band: StampInk.RedBand
        if Service.recognized(stamp) == .berlin {
            guard printedPrice(face, legend: stamp.textOnStamp) else { return nil }
            matches = entries.filter {
                StampCatalog.words($0.candidate.description).isSuperset(of: ["red", "berlin"])
            }
            band = .diagonal
        } else {
            let label = stamp.variety.split(whereSeparator: { !$0.isNumber })
            guard stamp.isBackOfBook == false, marking.contains("vertical"),
                  ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
                  label.first == Substring(String(year)), let amount = Int(face.prefix(while: \.isNumber)),
                  annualLegend(stamp.textOnStamp, amount: amount, year: year),
                  !StampCatalog.words(stamp.color).isDisjoint(with: ["blue", "ultramarine", "indigo"])
            else { return nil }
            // A printed date can be an anniversary. Require the same series
            // with explicit annual overprints in at least two other years.
            let legend = StampCatalog.words(stamp.textOnStamp)
            let years = entries.compactMap { entry -> Int? in
                guard let issued = entry.year, issued != year, abs(issued - year) <= 5,
                      entry.candidate.description.contains(String(issued)),
                      entry.candidate.description.lowercased().contains("overprint"),
                      legend.intersection(StampCatalog.words(entry.candidate.description)).count >= 2 else { return nil }
                return issued
            }
            guard Set(years).count >= 2 else { return nil }
            matches = entries.filter {
                ($0.year == year || StampCatalog.inIssueRange(year, start: $0.year, issued: $0.candidate.year))
                    && (StampInk.family($0.color) == .blue || $0.color.isEmpty)
            }
            band = .vertical
        }
        guard matches.count == 1, let target = matches.first, target.year == year,
              StampInk.family(target.color) == .blue, !target.edgeConflict, !target.incompletePrice,
              !evidence.incompatible(target), let best = scores.first(where: { $0.entry.key == target.key }),
              best.vision <= 160, best.lines <= (band == .vertical ? 100 : 145),
              scores.allSatisfy({ $0.entry.key == target.key || $0.lines > best.lines }),
              StampInk.redBand(front) == band else { return nil }
        return target
    }

    private static func twoColorOverprint(_ decision: Decision, stamp: StampIdentification, face: String,
                                            original: String, entries: [Entry], scores: [Score], year: Int?,
                                            evidence: Evidence) -> Bool {
        let target = decision.entry
        let authority = StampCatalog.words(stamp.country)
        let colors = StampCatalog.colors(target.color)
        guard decision.automatic, let year, target.year == year, clearMarking(stamp),
              stamp.stampCategory.lowercased() == "general issues", authority.count >= 2,
              authority.isSubset(of: StampCatalog.words(stamp.textOnStamp)),
              printedPrice(face, legend: stamp.textOnStamp),
              target.candidate.description.lowercased().contains("overprint"),
              colors.count == 2, colors == StampCatalog.colors(stamp.color),
              evidence.agreesOnGauge(target), evidence.agreesOnSpacing(target),
              let best = scores.first(where: { $0.entry.key == target.key }), best.vision <= 120, best.lines <= 120,
              let prior = scores.first(where: { $0.entry.candidate.number == original }),
              let issued = prior.entry.year, abs(issued - year) >= 3,
              !prior.entry.color.isEmpty, colors.isDisjoint(with: StampCatalog.colors(prior.entry.color)),
              scores.allSatisfy({ $0.entry.key == target.key ||
                  ($0.vision >= best.vision + 40 && $0.lines >= best.lines + 40) }) else { return false }
        return entries.allSatisfy { other in
            if other.key == target.key { return true }
            if other.candidate.number.prefix(while: \.isNumber) == target.candidate.number { return false }
            guard other.year == year || StampCatalog.inIssueRange(year, start: other.year,
                                                                 issued: other.candidate.year) else { return true }
            return !other.color.isEmpty && colors.isDisjoint(with: StampCatalog.colors(other.color))
        }
    }

    // Check the added lettering independently of the underlying design. Both
    // references must exist and have demonstrably different ink. A missing red
    // signal is never by itself evidence for the dark printing.
    private static func contrastingInk(_ scores: [Score], index: StampVisualIndex, front: Data,
                                       stamp: StampIdentification, evidence: Evidence, year: Int) -> Entry? {
        guard scores.count == 2, let a = index.surcharge(for: scores[0].entry.key),
              let b = index.surcharge(for: scores[1].entry.key),
              let first = a.overprintInk, let second = b.overprintInk, first != second,
              abs(a.top - b.top) <= 2, abs(a.bottom - b.bottom) <= 2,
              scores.allSatisfy({ !$0.entry.incompletePrice && $0.entry.candidate.number.allSatisfy(\.isNumber)
                  && $0.vision <= 185 && $0.lines <= 125 }),
              let scan = SurchargePrint.measureOverprint(front), let ink = scan.overprintInk,
              let i = [a, b].firstIndex(where: { scan.matchesOverprint($0) }) else { return nil }
        let target = scores[i].entry
        let marking = StampCatalog.words(stamp.variety)
        let lettering = StampCatalog.words(stamp.textOnStamp)
        let territory = StampCatalog.words(stamp.country)
        guard !territory.isEmpty, territory.isSubset(of: lettering), let issued = target.year,
              abs(year - issued) <= 10, !target.edgeConflict, !evidence.incompatible(target),
              evidence.agreesOnGauge(target),
              marking.isDisjoint(with: ["blue", "violet", "purple", "green", "brown"]) else { return nil }
        if ink == .red {
            // The value and the territory may have been printed in different inks.
            guard marking.contains("red"), territory.isSubset(of: marking),
                  !marking.isDisjoint(with: ["overprint", "overprinted"]) else { return nil }
        } else {
            guard marking.contains("black"), !marking.contains("red") else { return nil }
        }
        return target
    }

    // Read entire price groups, including local digits. Two adjacent digits
    // within a date, a decimal or a fraction are not two separate face values.
    static func priceNumerals(_ face: String, in legend: String, before issueYear: Int? = nil) -> Bool {
        let parts = face.components(separatedBy: " on ")
        let amounts = parts.map { String($0.prefix(while: \.isNumber)) }
        guard parts.count <= 2, !legend.contains(where: { "+?%".contains($0) }),
              zip(parts, amounts).allSatisfy({ price, amount in
                  !amount.isEmpty && price.count > amount.count && price.dropFirst(amount.count).allSatisfy(\.isLetter)
              }) else { return false }
        var fields = legend.replacingOccurrences(of: " / ", with: " ")
        // A separate, historical date range in the design (e.g. 1893-94)
        // is not a second denomination. Never discard isolated numbers.
        if let issueYear, fields.contains("-") || fields.contains("–") {
            fields = fields.split(whereSeparator: \.isWhitespace).filter { field in
                let dates = field.trimmingCharacters(in: .punctuationCharacters)
                    .split { $0 == "-" || $0 == "–" }
                guard dates.count == 2, dates[0].count == 4, dates[1].count == 2,
                      let start = Int(dates[0]), let end = Int(dates[1]),
                      start >= 1840, start + 1 < issueYear else { return true }
                return (start + 1) % 100 != end
            }.joined(separator: " ")
        }
        guard !fields.contains(where: { "/+%?".contains($0) }) else { return false }
        let tokens = fields.split { !$0.isNumber && !".,/".contains($0) }
        var values = [String]()
        for token in tokens where token.contains(where: \.isNumber) {
            let digits = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
            guard !digits.isEmpty, digits.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains) else { return false }
            values.append(digits.compactMap(\.wholeNumberValue).map(String.init).joined())
        }
        return Set(values) == Set(amounts) && amounts.allSatisfy { price in
            values.filter { $0 == price }.count >= amounts.filter { $0 == price }.count
        }
    }

    // Let a commemorative inscription carry dates in a different calendar.
    // Require a complete monetary field, a separate date span, and a repeated
    // end year that is also transcribed in the overprint description.
    private static func datedPrice(_ face: String, stamp: StampIdentification) -> Bool {
        guard face.hasSuffix("pa"), !stamp.textOnStamp.contains(where: { "+?%".contains($0) }) else { return false }
        let latin = stamp.textOnStamp.map { c in
            c.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains) ? c.wholeNumberValue.map(String.init) ?? String(c) : String(c)
        }.joined()
        let fields = latin.split { $0 == "|" || $0 == "/" }.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains(where: \.isNumber) }
        guard fields.count == 3, let price = fields.first(where: { $0.hasSuffix("پاره") }),
              priceNumerals(face, in: price), let span = fields.first(where: { $0.contains("-") }) else { return false }
        let dates = span.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard dates.count == 2, dates.allSatisfy({ $0.count == 4 }),
              let first = Int(dates[0]), let last = Int(dates[1]), last > first,
              fields.contains(dates[1]) else { return false }
        return stamp.variety.split { !$0.isNumber }.contains(Substring(dates[1]))
    }

    // A unique amount in one service can have no runner-up photo. Insist on a
    // contradicted original price, the two printed values and corroboration by
    // the design, stamp measurements or a service inscription.
    private static func uniqueMarkedPrice(_ best: Score, service: Service?, face: String, stamp: StampIdentification,
                                          evidence: Evidence, year: Int, text: ScottMatch?, front: Data) -> Bool {
        let entry = best.entry
        guard let issued = entry.year, abs(year - issued) <= 5, face.contains(" on "),
              best.lines <= 160, best.vision <= 185 else { return false }
        let description = StampCatalog.words(entry.candidate.description)
        let subject = description.intersection(StampCatalog.words(stamp.designSubject))
        let priced = priceNumerals(face, in: stamp.textOnStamp)
        let label = stamp.textOnStamp.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        if service == .occupationDue {
            return priced && best.vision <= 145 && best.lines <= 120 && evidence.agreesOnSpacing(entry)
                && evidence.agreesOnGauge(entry) && description.contains("surcharged")
        }
        if service == .postageDue {
            // A franc group may be printed as three separate tokens, e.g. 1 F 20.
            let joined = label.replacingOccurrences(of: " f ", with: "f")
            let pigment = StampCatalog.colors(entry.color).intersection(StampCatalog.colors(stamp.color))
            return abs(year - issued) <= 2 && (priced || confirmsValues(face, legend: joined))
                && ((best.lines <= 110 && !subject.isEmpty && (evidence.agreesOnColor(entry)
                     || (pigment.count == 1 && !pigment.isDisjoint(with: ["green", "blue", "red", "violet"]))))
                    || (best.vision <= 150 && best.lines <= 130 && evidence.agreesOnGauge(entry)
                        && description.contains("surcharged")))
        }
        guard service == nil, best.vision <= 155 else { return false }
        if year == issued, priced, best.lines <= 150, description.contains("surcharged"),
           !StampCatalog.colors(entry.color).intersection(StampCatalog.colors(stamp.color)).isEmpty,
           let gauge = evidence.gauge, let listed = StampCatalog.gauge(entry.candidate.perforation),
           gauge.overlaps(listed) { return true }
        // A written price is useful only if it is present in both transcriptions.
        let named = StampCatalog.words(stamp.variety).intersection(StampCatalog.words(stamp.textOnStamp))
        return best.lines <= 125 && evidence.agreesOnGauge(entry) && subject.count >= 2
            && text?.candidates.first?.number == entry.candidate.number
            && named.count >= 2 && StampCatalog.words(stamp.variety).contains("red")
            && StampInk.hasRedLettering(front)
    }

    // A narrow exception to keeping the model's number for added markings.
    // Do not disturb a catalog correction or infer a suffix from a photograph.
    private static func markedWinner(_ scores: [Score], entries: [Entry], index: StampVisualIndex, front: Data,
                                     stamp: StampIdentification, face: String, year: Int, text: ScottMatch?,
                                     evidence: Evidence, catalogFace: (String) -> String?) -> Entry? {
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "#" || $0.isWhitespace }).uppercased()
        let service = Service.recognized(stamp)
        let marking = StampCatalog.words(stamp.variety)
        guard !original.isEmpty, clearMarking(stamp), evidence.observedEdge == .perforated,
              !marking.isDisjoint(with: ["overprint", "overprinted", "surcharge", "surcharged"]),
              !face.contains("+"), text?.recommendedNumber == nil else { return nil }
        if let service {
            guard service.acceptsBase(original) || service == .banat else { return nil }
        } else {
            guard stamp.isBackOfBook == false, original.allSatisfy(\.isNumber),
                  ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()) else { return nil }
            if entries.count == 2, face.contains(" on "),
               let ink = contrastingInk(scores, index: index, front: front, stamp: stamp, evidence: evidence, year: year) {
                return ink
            }
        }
        guard let best = scores.min(by: { $0.lines + $0.vision < $1.lines + $1.vision }) else { return nil }
        let target = best.entry
        let number = target.candidate.number
        let quoted = text?.candidates.first?.number
        guard let issued = target.year, !target.incompletePrice, !target.edgeConflict,
              !evidence.incompatible(target), !number.isEmpty, number != original,
              service?.acceptsBase(number) ?? number.allSatisfy(\.isNumber) else { return nil }
        let listed = catalogFace(original)
        let rivals = scores.filter { $0.entry.key != target.key }
        let strongPair = !rivals.isEmpty && best.vision <= 155 && best.lines <= 160 &&
            rivals.allSatisfy { $0.vision >= best.vision + 25 && $0.lines >= best.lines + 30 }
        let subject = StampCatalog.words(stamp.designSubject)
        let printed = StampCatalog.words(stamp.textOnStamp)
        let priceRead = priceNumerals(face, in: stamp.textOnStamp, before: year)
        // On repeated designs, require the actual overprint in the inscription
        // and a unique catalog variety naming that marking, even among rows
        // without photos. A slightly closer unmarked design must not win.
        if service == nil, !face.contains(" on "), priceRead, marking.contains("red"),
           let listed, listed != face, let quoted, quoted != original, quoted.allSatisfy(\.isNumber),
           let match = scores.first(where: { $0.entry.candidate.number == quoted }),
           match.entry.year == year, match.lines <= 110, match.vision <= 180, !match.entry.edgeConflict,
           !match.entry.incompletePrice, !evidence.incompatible(match.entry) {
            let words = StampCatalog.words(match.entry.variety)
            let inscription = words.subtracting(["overprinted", "overprint", "ovpt", "ovptd"])
            if words.contains("overprinted"), inscription.count >= 2, inscription.isSubset(of: marking),
               inscription.isSubset(of: printed), !subject.isDisjoint(with: StampCatalog.words(match.entry.candidate.description)),
               entries.allSatisfy({ $0.key == match.entry.key || !inscription.isSubset(of: StampCatalog.words($0.variety)) }),
               StampInk.hasRedLettering(front) { return match.entry }
        }
        guard !entries.contains(where: { other in
            guard other.key != target.key else { return false }
            let candidate = other.candidate.number
            if candidate.hasPrefix(number), candidate.dropFirst(number.count).allSatisfy(\.isLetter) { return true }
            return !scores.contains(where: { $0.entry.key == other.key }) &&
                (candidate == original || other.year == issued || other.candidate.description == target.candidate.description)
        }) else { return nil }
        if service == .official, strongPair, abs(year - issued) <= 1, quoted == number,
           best.lines <= 100, best.vision <= 130, priceRead,
           subject.intersection(StampCatalog.words(target.candidate.description)).count >= 2,
           rivals.contains(where: { $0.entry.candidate.number == original }),
           marking.contains("red"), StampInk.hasRedLettering(front) { return target }
        guard let listed, !listed.isEmpty, listed != face, !listed.contains("?") else { return nil }
        if entries.count == 1 {
            return uniqueMarkedPrice(best, service: service, face: face, stamp: stamp, evidence: evidence,
                                     year: year, text: text, front: front) ? target : nil
        }
        if service == .banat, strongPair, issued == year, quoted == number,
           printedPrice(face, legend: stamp.textOnStamp, year: year),
           entries.count == scores.count {
            let names = StampCatalog.words(target.variety).intersection(printed).filter { $0.count >= 6 }
            if !names.isEmpty && rivals.allSatisfy({ names.isDisjoint(with: StampCatalog.words($0.entry.variety)) }) {
                return target
            }
        }
        if service == .semiPostal, issued == year, strongPair,
           priceRead || datedPrice(face, stamp: stamp),
           subject.intersection(StampCatalog.words(target.candidate.description)).count >= 2,
           marking.intersection(StampCatalog.words(target.candidate.description)).count >= 2,
           StampCatalog.colors(target.color).intersection(StampCatalog.colors(stamp.color)).count == 1 { return target }
        // Some officials are described by a base number and the overprint ink.
        // Require that distinct ink on the scan and matching perforation spacing.
        if service == .official, priceRead, abs(issued - year) <= 3, marking.contains("red"),
           StampCatalog.words(target.variety).contains("red"), evidence.agreesOnSpacing(target),
           best.lines <= 100, best.vision <= 195, !rivals.isEmpty,
           rivals.allSatisfy({ $0.lines >= best.lines + 60 && $0.vision >= best.vision + 20 }),
           !subject.isDisjoint(with: printed), StampInk.hasRedLettering(front) { return target }
        // A clearly different color can settle a reissue of the same portrait.
        // Require all photographs and both prices, plus a substantial feature
        // lead and a unique exact color description among the competing designs.
        if service == nil, face.contains(" on "), priceRead, issued == year, quoted == number,
           scores.count == entries.count, !rivals.isEmpty, best.vision <= 135, best.lines <= 185,
           !subject.isDisjoint(with: StampCatalog.words(target.candidate.description)),
           !target.color.isEmpty, target.color.lowercased() == stamp.color.lowercased(),
           rivals.allSatisfy({ $0.vision >= best.vision + 50 && $0.lines >= best.lines - 20
               && !$0.entry.color.isEmpty && $0.entry.color.lowercased() != target.color.lowercased() }) { return target }
        // A decisive structural lead and a literal design name in the
        // inscription can resolve a transferred issue despite a poor color scan.
        if service == nil, year == issued, priceRead, !face.contains(" on "), evidence.agreesOnGauge(target),
           best.lines <= 100, best.vision <= 185, !rivals.isEmpty,
           rivals.allSatisfy({ $0.lines >= best.lines + 60 && $0.vision > best.vision }) {
            let title = target.candidate.description.lowercased().filter(\.isLetter)
            if title.count >= 8, stamp.textOnStamp.lowercased().filter(\.isLetter).contains(title),
               stamp.designSubject.lowercased().filter(\.isLetter).contains(title) { return target }
        }
        return nil
    }

    // A unique surcharge pair has no runner-up. Check the two prices
    // separately from the model's number, and require the frame or an
    // independently transcribed service marking as well as both image tests.
    private static func verifiedPricePair(_ best: Score, stamp: StampIdentification, face: String,
                                          original: String, year: Int, evidence: Evidence,
                                          catalogFace: (String) -> String?) -> Bool {
        let target = best.entry
        let parts = face.components(separatedBy: " on ")
        let marking = StampCatalog.words(stamp.variety)
        guard parts.count == 2, parts[0] != parts[1], !face.contains("+"),
              !original.isEmpty, !target.incompletePrice, let issued = target.year,
              abs(year - issued) <= 6, evidence.observedEdge == .perforated,
              clearMarking(stamp), !marking.isDisjoint(with: ["surcharge", "surcharged"]),
              marking.isDisjoint(with: ["likely", "probable", "unreadable", "fantasy", "unofficial"]),
              let listed = catalogFace(original), listed.first?.isNumber == true, listed != face,
              !listed.contains(where: { "?+".contains($0) }) else { return false }
        let description = StampCatalog.words(target.candidate.description)
        let read = priceNumerals(face, in: stamp.textOnStamp)
        // Distinguish a territorial surcharge from an unsurcharged stamp of
        // the same final value. Require matching base color, both measured
        // edges, an explicit zone on both sides of the comparison and both
        // printed amounts. The model's guessed overprint ink is unreliable.
        if Service.recognized(stamp) == .berlin, Service.berlin.acceptsBase(target.candidate.number) {
            return read && listed == parts[0] && abs(year - issued) <= 1 && best.vision <= 190
                && best.lines <= 170 && evidence.agreesOnSpacing(target)
                && description.isSuperset(of: ["berlin", "surcharge", "overprint"])
                && StampCatalog.words(stamp.textOnStamp).isSuperset(of: ["deutsche", "post", "berlin"])
                && StampCatalog.colors(target.color).contains(where: StampCatalog.colors(stamp.color).contains)
        }
        guard best.lines <= 135, best.vision <= 175 else { return false }
        if let service = Service.recognized(stamp) {
            guard read, service.acceptsBase(original), service.acceptsBase(target.candidate.number) else { return false }
            if service == .postageDue {
                // Some sparse catalog records carry no design name. Require
                // the surcharge in two scripts and both prices in the variety.
                let digits = stamp.textOnStamp.split(whereSeparator: { !$0.isNumber })
                let amount = String(parts[0].prefix(while: \.isNumber))
                let marks = Set(digits.filter { $0.compactMap(\.wholeNumberValue).map(String.init).joined() == amount })
                let variety = stamp.variety.split(whereSeparator: \.isWhitespace)
                    .filter { $0 != String(issued) }.joined(separator: " ")
                return abs(year - issued) <= 4 && marks.count >= 2 && priceNumerals(face, in: variety)
            }
            return false
        }
        guard stamp.isBackOfBook == false, ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
              original.allSatisfy(\.isNumber), target.candidate.number.allSatisfy(\.isNumber),
              evidence.agreesOnSpacing(target) else { return false }
        if read {
            if best.vision <= 135, description.contains("surcharge"),
               description.intersection(StampCatalog.words(stamp.designSubject)).contains(where: { $0.count >= 6 }) {
                return true
            }
            return best.lines <= 120 && (evidence.agreesOnColor(target) || abs(year - issued) <= 1)
                && priceNumerals(face, in: stamp.variety)
        }
        // A commemorative design can contain two earlier dates. Only
        // discount them with a literal catalog overprint in both fields.
        guard abs(year - issued) <= 2, best.vision <= 100, best.lines <= 100,
              !description.isDisjoint(with: ["ovpt", "overprint", "overprinted"]),
              description.intersection(marking).intersection(StampCatalog.words(stamp.textOnStamp))
                .contains(where: { $0.count >= 6 && !$0.hasPrefix("overprint") }) else { return false }
        let words = stamp.textOnStamp.split(whereSeparator: \.isWhitespace)
        let dates = words.filter { word in
            guard word.count == 4, let date = Int(word) else { return false }
            return date >= 1000 && date < issued
        }
        return dates.count == 2 && priceNumerals(face, in: words.filter { !dates.contains($0) }.joined(separator: " "))
    }

    // The description can accurately identify the underlying stamp even
    // when a dated event overprint changes the number. Require a literal
    // catalog link to that base and a clear lead over its actual photograph.
    private static func datedOverprint(_ decision: Decision, stamp: StampIdentification, face: String,
                                       original: String, year: Int, text: ScottMatch?, scores: [Score],
                                       entries: [Entry], evidence: Evidence) -> Bool {
        let target = decision.entry
        let name = target.candidate.description
        guard let base = text?.recommendedNumber, !base.isEmpty, base.allSatisfy(\.isNumber),
              base != target.candidate.number, target.candidate.number.allSatisfy(\.isNumber),
              original.allSatisfy(\.isNumber), stamp.isBackOfBook == false,
              stamp.stampCategory.lowercased() == "general issues", decision.automatic,
              name.lowercased().hasPrefix("#" + base + " overprinted "), target.year == year,
              !face.contains(" on "), !face.contains("+"), clearMarking(stamp),
              evidence.observedEdge == .perforated, evidence.agreesOnSpacing(target),
              let best = scores.first(where: { $0.entry.key == target.key }),
              best.lines <= 110, best.vision <= 130,
              scores.contains(where: { $0.entry.candidate.number == base }),
              scores.allSatisfy({ $0.entry.key == target.key ||
                  ($0.vision >= best.vision + 20 && $0.lines >= best.lines + 20) }),
              !entries.contains(where: { $0.key != target.key && $0.candidate.description == name })
        else { return false }
        let fields = stamp.textOnStamp.split(whereSeparator: \.isWhitespace)
        let dates = fields.filter { field in
            let parts = field.trimmingCharacters(in: .punctuationCharacters).split { "-./".contains($0) }
            guard parts.count == 3, let day = Int(parts[0]), (1...31).contains(day),
                  let month = Int(parts[1]), (1...12).contains(month) else { return false }
            return parts[2] == String(year) || (parts[2].count == 2 && Int(parts[2]) == year % 100)
        }
        return dates.count == 1 && priceNumerals(face, in: fields.filter { $0 != dates[0] }.joined(separator: " "))
    }

    // Promote a marked issue only when the existing visual winner also
    // explains independently transcribed details. Test against all pictures
    // before filtering by date or ink, and keep unpictured rivals in play.
    private static func corroboratedMark(_ decision: Decision, stamp: StampIdentification, face: String,
                                          original: String, year: Int, text: ScottMatch?, front: Data,
                                          entries: [Entry], scores: [Score], evidence: Evidence,
                                          catalogFace: (String) -> String?) -> Bool {
        let target = decision.entry
        let number = target.candidate.number
        let marking = StampCatalog.words(stamp.variety)
        let service = Service.recognized(stamp)
        let quoted = text?.candidates.first?.number
        guard !original.isEmpty, !number.isEmpty, original != number,
              let issued = target.year, evidence.observedEdge == .perforated, clearMarking(stamp),
              !marking.isDisjoint(with: ["overprint", "overprinted", "surcharge", "surcharged"]),
              marking.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable"]),
              !face.contains(" on ") || !marking.isDisjoint(with: ["surcharge", "surcharged"]),
              !face.contains("+"), quoted == nil || quoted == number,
              let best = scores.first(where: { $0.entry.key == target.key }),
              best.vision <= 165, best.lines <= 160,
              !entries.contains(where: { $0.incompletePrice || $0.reviewOnly }) else { return false }
        if let service {
            guard service.acceptsBase(original), service.acceptsBase(number) else { return false }
        } else {
            guard stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
                  original.allSatisfy(\.isNumber), number.allSatisfy(\.isNumber) else { return false }
        }

        let rivals = scores.filter { $0.entry.key != target.key }
        let pictured = Set(scores.map { $0.entry.candidate.number })
        for other in entries where other.key != target.key {
            let label = other.candidate.number
            var base = label
            while base.last?.isLetter == true { base.removeLast() }
            guard base != number else { return false }
            if !pictured.contains(label) {
                // A pair or doubled impression of a photographed rival is
                // inapplicable to a single with a clearly read normal marking.
                guard label != base, pictured.contains(base),
                      !StampCatalog.words(other.variety).isDisjoint(with: ["double", "pair", "inverted"])
                else { return false }
            }
        }
        guard stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).allSatisfy({
            guard $0.count == 4, let date = Int($0), (1840...2099).contains(date) else { return true }
            return date == issued
        }) else { return false }
        let listed = catalogFace(original)
        if let listed, listed.isEmpty || listed.contains(where: { "?+".contains($0) }) { return false }
        let readPrice = priceNumerals(face, in: stamp.textOnStamp)
        let label = StampCatalog.words(target.candidate.description)
        let ink = StampInk.family(target.color)
        func matchesInk() -> Bool {
            guard let ink, StampInk.measure(front) == ink else { return false }
            return StampCatalog.colors(stamp.color).contains { StampInk.family($0) == ink }
        }
        let subject = label.intersection(StampCatalog.words(stamp.designSubject))
            .subtracting(["surcharge", "surcharged", "overprint", "overprinted"]).filter { $0.count >= 6 }
        let delta = abs(issued - year)
        if service == .postageDue {
            // No second picture for a unique price pair. Require the service,
            // both numerals, a catalog design name and measured base ink. A
            // second script can repeat the prices, an extra field cannot.
            let numerals = stamp.textOnStamp.split { !$0.isNumber }
            let surchargeInk = StampCatalog.colors(stamp.color).intersection(["blue", "red", "black", "green", "violet"])
                .filter { StampInk.family($0) != ink }
            guard entries.count == 1, face.contains(" on "), readPrice, delta <= 3,
                  Set(numerals).count == numerals.count, surchargeInk.count == 1, surchargeInk.isSubset(of: marking),
                  let listed, listed != face, best.lines <= 120, !subject.isEmpty,
                  quoted == number else { return false }
            return matchesInk()
        }
        guard decision.automatic, !rivals.isEmpty,
              rivals.allSatisfy({ $0.vision >= best.vision + 10 && $0.lines >= best.lines + 30 }) else { return false }

        // A red surcharge on a blue stamp may repeat both values across
        // designs. Verify the cited base stamp's denomination independently.
        // Never settle type differences on the same underlying design.
        if service == nil, face.contains(" on "), readPrice, marking.contains("red"),
           delta <= 7, listed != face || pictured.contains(original),
           best.lines <= 120, ink == .blue, StampCatalog.colors(stamp.color).contains(where: { StampInk.family($0) == .blue }),
           rivals.allSatisfy({ $0.lines >= best.lines + 60 }),
           SurchargePrint.measure(front)?.kind == .redType {
            func base(_ entry: Entry) -> String? {
                let tokens = entry.candidate.description.lowercased().split { !$0.isLetter && !$0.isNumber }
                guard tokens.count >= 3, tokens[0] == "no", tokens[1].allSatisfy(\.isNumber),
                      tokens[2] == "surcharged", tokens.contains("red") else { return nil }
                return String(tokens[1])
            }
            if let source = base(target), catalogFace(source) == face.components(separatedBy: " on ").last,
               rivals.allSatisfy({ base($0.entry).map { $0 != source } == true }) { return true }
        }
        guard listed != face, delta <= 5,
              rivals.allSatisfy({ $0.vision >= best.vision + 20 }) else { return false }
        if service == .official {
            return issued == year && readPrice && listed != nil && best.lines <= 120
                && evidence.agreesOnSpacing(target) && StampCatalog.words(target.variety).contains("red")
                && stamp.color.lowercased().contains("red overprint") && StampInk.hasRedLettering(front)
        }
        guard service == nil, evidence.agreesOnGauge(target) else { return false }
        if face.contains(" on ") {
            // Transcriptions may split a franc and centimes, e.g. 1F 25.
            // Preserve the strict checks for extra prices and ambiguous marks.
            guard delta <= 1, quoted == number, !subject.isDisjoint(with: StampCatalog.words(stamp.textOnStamp)),
                  marking.isDisjoint(with: ["red", "green", "violet", "blue"]),
                  confirmsSpacedValues(face, legend: stamp.textOnStamp, variety: stamp.variety) else { return false }
            return matchesInk()
        }

        // A territorial overprint can be the only design text carried by the
        // scan. Require two distinctive transcribed words plus a double margin.
        let inscription = marking.intersection(StampCatalog.words(stamp.textOnStamp))
            .subtracting(["overprint", "overprinted", "surcharge", "surcharged", "black", "red", "blue"])
        guard inscription.filter({ $0.count >= 4 }).count >= 2, evidence.agreesOnColor(target),
              best.vision <= 150, best.lines <= 130, entries.count == scores.count,
              rivals.allSatisfy({ $0.vision >= best.vision + 50 && $0.lines >= best.lines + 50 })
        else { return false }
        return readPrice || (issued == year && listed != nil && writtenPrice(face, legend: stamp.textOnStamp))
    }

    static func confirmsSpacedValues(_ face: String, legend: String, variety: String) -> Bool {
        let fields = legend.replacingOccurrences(of: " / ", with: " ")
            .replacingOccurrences(of: #"(?i)(?<=[0-9])f (?=[0-9]{2}\b)"#, with: "f", options: .regularExpression)
        return confirmsValues(face, legend: fields, variety: variety)
    }

    // Some bilingual issues spell out the value. Match a complete
    // price field, including the unit, only when no other digits are present.
    static func writtenPrice(_ face: String, legend: String) -> Bool {
        let amount = face.prefix(while: \.isNumber)
        guard !legend.contains(where: { $0.isNumber || "?+%".contains($0) }),
              let value = Int(amount), (1...99).contains(value),
              let unit = ["p": "piastre", "pi": "piastre", "c": "centime", "fr": "franc",
                          "sh": "shilling"][String(face.dropFirst(amount.count))]
        else { return false }
        let spelling = NumberFormatter()
        spelling.locale = Locale(identifier: unit == "shilling" ? "en_GB" : "fr_FR")
        spelling.numberStyle = .spellOut
        guard var name = spelling.string(from: NSNumber(value: value)) else { return false }
        if value == 1 && unit == "piastre" { name = "une" }
        let phrase = name + " " + unit + (value == 1 ? "" : "s")
        let units: Set<Substring> = ["piastre", "piastres", "centime", "centimes", "franc", "francs",
                                     "shilling", "shillings", "penny", "pence", "pound", "pounds"]
        let fields = legend.lowercased().components(separatedBy: " / ")
        return fields.filter { $0.split(whereSeparator: { !$0.isLetter }).contains(where: units.contains) } == [phrase]
    }

    // Several postal authorities used the same base image. For a dated
    // airmail surcharge, require the issuer in the lettering, both printed
    // amounts, a matching year and independent frame and perforation evidence.
    // A catalog row missing the old price must also name the printed event.
    private static func datedAirSurcharge(_ score: Score, stamp: StampIdentification, face: String,
                                          year: Int, front: Data, catalogFace: (String) -> String?) -> Bool {
        let entry = score.entry
        guard !entry.reviewOnly, !entry.edgeConflict, entry.year == year,
              score.lines <= 75, score.vision <= (entry.incompletePrice ? 190 : 150),
              Service.recognized(stamp) == .airPost, Service.airPost.acceptsBase(entry.candidate.number),
              let original = stamp.scottNumber, original != entry.candidate.number,
              Service.airPost.acceptsBase(original), face.contains(" on "),
              !StampCatalog.words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]),
              confirmsEventValues(face, legend: stamp.textOnStamp, variety: stamp.variety, year: year)
        else { return false }
        let legend = StampCatalog.words(stamp.textOnStamp)
        let authority = StampCatalog.words(stamp.country).subtracting(["republique", "democratic", "african"])
        let lettering = stamp.textOnStamp.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                  locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter }
        guard let heading = lettering.lastIndex(of: "republique") else { return false }
        let line = lettering.dropFirst(heading + 1)
        let name = line.prefix(line.first == "du" || line.first == "de" ? 2 : 1)
        guard let last = name.last, authority.contains(where: { word in
            word.count >= 4 && (last == word || last == word + "aise" || last == word + "ais")
        }), StampInk.fitsRedInscription(front, words: Array(name)) else { return false }
        let listed = catalogFace(original)
        if let listed, listed == face || listed.contains(" on ") || listed.contains(where: { "+?".contains($0) }) {
            return false
        }
        if entry.incompletePrice {
            guard let listed, !listed.isEmpty, !face.components(separatedBy: " on ").contains(listed),
                  catalogFace(entry.candidate.number) == face.components(separatedBy: " on ").first else { return false }
            let event = StampCatalog.words(entry.candidate.description).filter { $0.count >= 6 }
            let observed = StampCatalog.words(stamp.designSubject + " " + stamp.variety)
            guard event.contains(where: { word in
                let stem = word.prefix(6)
                return legend.contains { $0.hasPrefix(stem) } && observed.contains { $0.hasPrefix(stem) }
            }) else { return false }
        }
        let evidence = Evidence(stamp: stamp, front: front, year: year)
        return evidence.observedEdge == .perforated && !evidence.incompatible(entry)
            && zip(evidence.edges, entry.appearance.edges).contains { a, b in
                a >= 20 && b >= 20 && abs(Int(a) - Int(b)) <= 2
            }
    }

    static func resolve(_ pool: [Entry], front: Data, stamp: StampIdentification, face: String,
                        year: Int?, text: ScottMatch?, catalogFace: (String) -> String?) -> ScottMatch? {
        guard let index = StampVisualIndex.bundled,
              let all = try? compare(pool, index: index, front: front), !all.isEmpty else { return text }
        if pool.count == 1, text?.recommendedNumber == nil, let year, index.hasAppearance,
           datedAirSurcharge(all[0], stamp: stamp, face: face, year: year, front: front, catalogFace: catalogFace) {
            let image = all[0].entry.candidate
            let other = (text?.candidates ?? []).filter { $0.number != image.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: image.number,
                              candidates: [image] + other.prefix(4), visualNumber: image.number)
        }
        // Share a single Vision pass. A near denomination or different service
        // must never win by displacing a valid candidate from the normal group.
        let entries = pool.filter { !$0.reviewOnly }
        let scores = all.filter { !$0.entry.reviewOnly }
        let result = scores.isEmpty ? text : resolveExact(entries, scores: scores, index: index,
            front: front, stamp: stamp, face: face, year: year, text: text, catalogFace: catalogFace)
        guard pool.count != entries.count, result?.recommendedNumber == nil, clearMarking(stamp),
              let best = all.min(by: { $0.lines + $0.vision < $1.lines + $1.vision }),
              best.entry.reviewOnly, !best.entry.edgeConflict,
              (best.lines <= 125 && best.vision <= 180 || best.lines <= 160 && best.vision <= 125),
              all.allSatisfy({ $0.entry.key == best.entry.key ||
                  $0.lines + $0.vision >= best.lines + best.vision + 25 }) else { return result }
        let image = best.entry.candidate
        var choices = result?.candidates ?? []
        choices.removeAll { $0.number == image.number }
        choices.insert(image, at: 0)
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil,
                          candidates: Array(choices.prefix(5)), visualNumber: image.number)
    }

    private static func resolveExact(_ entries: [Entry], scores: [Score], index: StampVisualIndex,
                                     front: Data, stamp: StampIdentification, face: String,
                                     year: Int?, text: ScottMatch?, catalogFace: (String) -> String?) -> ScottMatch? {
        let initial = choose(scores, year: year, hasFace: !face.isEmpty, textNumber: text?.recommendedNumber)
        let evidence = index.hasAppearance && hasReliableValue(face)
            ? Evidence(stamp: stamp, front: front, year: year) : nil
        let choice: Decision?
        if let evidence {
            choice = evidence.decision(scores, fallback: initial, text: text?.recommendedNumber)
        } else {
            choice = initial
        }
        if let year, let evidence, let entry = markedWinner(scores, entries: entries, index: index,
            front: front, stamp: stamp, face: face, year: year, text: text, evidence: evidence, catalogFace: catalogFace) {
            let number = entry.candidate.number
            let alternatives = (text?.candidates ?? []).filter { $0.number != number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: number,
                              candidates: [entry.candidate] + alternatives.prefix(4), visualNumber: number)
        }
        let inkMatch = text?.recommendedNumber == nil ? evidence.flatMap {
            redOverprint(stamp, face: face, year: year, front: front, entries: entries, scores: scores, evidence: $0)
        } : nil
        var supported = inkMatch.map { Decision(entry: $0, automatic: false) } ?? choice
        // A unique price pair or service design has no second-place image.
        // Allow a candidate outside the normal distance limits only when
        // the stronger, independent checks for that service succeed below.
        let single = entries.count == 1 && scores.count == 1
        if single, supported == nil, let best = scores.first, let evidence,
           !best.entry.edgeConflict, !best.entry.incompletePrice, !evidence.incompatible(best.entry),
           (face.contains(" on ") && best.vision <= 200 && best.lines <= 175
             || Service.recognized(stamp) == .official && best.vision <= 125 && best.lines <= 180) {
            supported = Decision(entry: best.entry, automatic: false)
        }
        guard let decision = supported else { return text }
        let image = decision.entry.candidate
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "#" || $0.isWhitespace })
        let current = text?.recommendedNumber ?? String(original)
        let variety = stamp.variety.lowercased()
        // A visual resemblance alone cannot establish a suffix, surcharge, or overprint.
        // Filling a blank number requires a printed issue year, agreement on
        // the ink and gauge, and a clear image match on both comparisons.
        let fillBlank = current.isEmpty && decision.automatic && year != nil && decision.entry.year == year
            && (text?.candidates.isEmpty != false || text?.candidates.first?.number == image.number)
            && stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).contains(where: { Int($0) == year })
            && evidence?.agreesOnColor(decision.entry) == true && evidence?.agreesOnGauge(decision.entry) == true
            && scores.min(by: { $0.vision < $1.vision })?.entry.key == decision.entry.key
            && scores.min(by: { $0.lines < $1.lines })?.entry.key == decision.entry.key
        let catalogVariety = decision.entry.variety.lowercased()
        let marked = catalogVariety.contains("ovpt") || catalogVariety.contains("overprint")
            || stamp.color.lowercased().contains("overprint")
        let ordinary = !marked && (!current.isEmpty || fillBlank)
            && current.allSatisfy(\.isNumber) && original.allSatisfy(\.isNumber)
            && image.number.allSatisfy(\.isNumber)
            && !face.contains(" on ") && !face.contains("+")
            && !variety.contains("overprint") && !variety.contains("surcharg")
        // A missing catalog photo can give a look-alike an artificial lead.
        // Preserve the current answer if supported by the text shortlist but
        // missing its photo. When two text choices also compete on date, the
        // absence of the exact-year picture must not break a tie in favor of
        // a different issue. Unrelated date-only rows are not competitors.
        let choices = text?.candidates ?? []
        let shortlisted = choices.contains { $0.number == image.number }
        let missingCompetitor = choices.contains { candidate in
            guard candidate.number != image.number, candidate.number.allSatisfy(\.isNumber) else { return false }
            let betterDate = year.map { date in
                Int(candidate.year.prefix(4)) == date && abs((decision.entry.year ?? date) - date) > 5
            } ?? false
            // A missing twin can make a different printing look decisive,
            // even when its issue date is only a year away.
            let sameDesign = !image.description.isEmpty && !image.year.isEmpty
                && candidate.description == image.description
                && (candidate.year == image.year || year.map { Int(candidate.year.prefix(4)) == $0 } == true)
            return (candidate.number == current || (shortlisted && betterDate) || sameDesign)
                && !scores.contains { $0.entry.candidate.number == candidate.number }
        }
        let eligible = !missingCompetitor && !decision.entry.edgeConflict && hasReliableValue(face)
            && !decision.entry.incompletePrice
        var selected = text?.recommendedNumber
        if eligible && decision.automatic && ordinary && !image.description.lowercased().contains("overprint") {
            selected = image.number
        } else if eligible, !marked || face.contains(" on "), let evidence, !evidence.incompatible(decision.entry),
                  (confirmedSurcharge(decision, entries: entries, scores: scores, stamp: stamp, face: face,
                                      original: String(original), year: year, text: text, evidence: evidence,
                                      front: front, index: index, catalogFace: catalogFace)
                   || confirmedCorrection(decision, entries: entries, scores: scores, stamp: stamp, face: face,
                                      year: year, text: text, original: String(original),
                                      inkAgrees: evidence.agreesOnColor(decision.entry), catalogFace: catalogFace)) {
            selected = image.number
        }
        if eligible, selected == nil, face.contains(" on "), let evidence, !evidence.incompatible(decision.entry),
           distinctSurcharge(decision, stamp: stamp, face: face, original: String(original),
                             listed: catalogFace(String(original)), year: year, text: text,
                             entries: entries, scores: scores, evidence: evidence) {
            selected = image.number
        }
        if eligible, stamp.isBackOfBook == false, selected == nil, let evidence,
           !evidence.incompatible(decision.entry), !original.isEmpty, original.allSatisfy(\.isNumber),
           image.number.allSatisfy(\.isNumber), original != image.number,
           variety.contains("overprint"),
           inkMatch != nil
            || twoColorOverprint(decision, stamp: stamp, face: face, original: String(original),
                                 entries: entries, scores: scores, year: year, evidence: evidence)
            || authorityOverprint(decision, stamp: stamp, face: face, entries: entries, scores: scores,
                              year: year, listed: catalogFace(String(original)), evidence: evidence)
            || printedAuthority(decision, stamp: stamp, face: face, original: String(original),
                                entries: entries, scores: scores, year: year, evidence: evidence) {
            selected = image.number
        }
        if single, eligible, selected == nil, face.contains(" on "), !original.isEmpty,
           original.allSatisfy(\.isNumber), original != image.number, let evidence,
           !evidence.incompatible(decision.entry),
           singleSurcharge(scores[0], stamp: stamp, face: face, year: year,
                            listed: catalogFace(String(original)), text: text, evidence: evidence) {
            selected = image.number
        }
        if Service.requiresRestriction(stamp) {
            guard let service = Service.recognized(stamp), entries.allSatisfy({ service.accepts($0.candidate.number) }),
                  service.acceptsBase(image.number),
                  !decision.entry.edgeConflict, let evidence, !evidence.incompatible(decision.entry) else { return text }
            // Apply only service-specific rules to these entries.
            selected = text?.recommendedNumber
            if eligible, selected == nil, original != image.number,
               let best = scores.first(where: { $0.entry.key == decision.entry.key }),
               serviceCorrection(service, best: best, stamp: stamp, face: face, listed: catalogFace(String(original)),
                                 year: year, entries: entries, scores: scores, evidence: evidence) {
                selected = image.number
            }
            if service == .berlin, eligible, inkMatch != nil, original != image.number,
               let listed = catalogFace(String(original)), listed != face, listed.hasSuffix("pf") {
                selected = image.number
            }
            if service == .airPost, eligible, selected == nil, entries.count == 1, scores.count == 1,
               original != image.number, datedAirPost(scores[0], stamp: stamp, face: face, year: year,
                                                      listed: catalogFace(String(original)), evidence: evidence) {
                selected = image.number
            }
        }
        if eligible, selected == nil, let year, let evidence, !evidence.incompatible(decision.entry),
           corroboratedMark(decision, stamp: stamp, face: face, original: String(original), year: year, text: text,
                            front: front, entries: entries, scores: scores, evidence: evidence, catalogFace: catalogFace) {
            selected = image.number
        }
        // Where the only alternate is an inverted surcharge, the same
        // numeral can appear on both layers. Check both, the service legend,
        // the measured frame, and an actual photo of the inverted variety.
        if eligible, selected == nil, original != image.number, let year, let evidence,
           Service.recognized(stamp) == .occupationDue, decision.automatic,
           let date = decision.entry.year, abs(year - date) <= 1, face.contains(" on "),
           priceNumerals(face, in: stamp.textOnStamp), evidence.agreesOnSpacing(decision.entry),
           evidence.agreesOnGauge(decision.entry), scores.count == 2, entries.count == scores.count,
           let best = scores.first(where: { $0.entry.key == decision.entry.key }),
           let other = scores.first(where: { $0.entry.key != decision.entry.key }),
           best.vision <= 110, best.lines <= 180, other.vision >= best.vision + 60,
           other.lines >= best.lines - 10, other.entry.candidate.number.hasPrefix(image.number),
           other.entry.candidate.number.count > image.number.count,
           other.entry.candidate.number.dropFirst(image.number.count).allSatisfy(\.isLetter),
           StampCatalog.words(other.entry.variety).contains("inverted"),
           !StampCatalog.words(decision.entry.variety).contains("inverted") {
            selected = image.number
        }
        if single, eligible, selected == nil, original != image.number, let year, let evidence,
           !evidence.incompatible(decision.entry),
           verifiedPricePair(scores[0], stamp: stamp, face: face, original: String(original),
                             year: year, evidence: evidence, catalogFace: catalogFace) {
            selected = image.number
        }
        if eligible, selected != nil, let year, let evidence, !evidence.incompatible(decision.entry),
           datedOverprint(decision, stamp: stamp, face: face, original: String(original), year: year,
                          text: text, scores: scores, entries: entries, evidence: evidence) {
            selected = image.number
        }
        if choice == nil && selected != image.number { return text }
        var candidates = choices
        candidates.removeAll { $0.number == image.number }
        candidates.insert(image, at: selected != nil && selected != image.number && !candidates.isEmpty ? 1 : 0)
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: selected,
                          candidates: Array(candidates.prefix(5)), visualNumber: image.number)
    }

    private static func hasReliableValue(_ face: String) -> Bool {
        !face.isEmpty && !face.contains("?")
    }
}
