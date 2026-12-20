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
    struct Entry {
        let key: UInt32
        let candidate: ScottMatch.Candidate
        let year: Int?
        var edgeConflict = false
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

    private static func compare(_ entries: [Entry], index: StampVisualIndex, front: Data) throws -> [Score] {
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
        let windows = try StampFingerprint.windows(front)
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
            case "c": names = ["c", "centesimi", "centimes", "cents"]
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

    static func resolve(_ entries: [Entry], front: Data, stamp: StampIdentification, face: String,
                        year: Int?, text: ScottMatch?, catalogFace: (String) -> String?) -> ScottMatch? {
        guard let index = StampVisualIndex.bundled,
              let scores = try? compare(entries, index: index, front: front), !scores.isEmpty else { return text }
        let initial = choose(scores, year: year, hasFace: !face.isEmpty, textNumber: text?.recommendedNumber)
        let evidence = index.hasAppearance && hasReliableValue(face)
            ? Evidence(stamp: stamp, front: front, year: year) : nil
        let choice: Decision?
        if let evidence {
            choice = evidence.decision(scores, fallback: initial, text: text?.recommendedNumber)
        } else {
            choice = initial
        }
        guard let decision = choice else { return text }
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
        let ordinary = (!current.isEmpty || fillBlank) && current.allSatisfy(\.isNumber) && original.allSatisfy(\.isNumber)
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
        var selected = text?.recommendedNumber
        if eligible && decision.automatic && ordinary && !image.description.lowercased().contains("overprint") {
            selected = image.number
        } else if eligible, let evidence, !evidence.incompatible(decision.entry),
                  (confirmedSurcharge(decision, entries: entries, scores: scores, stamp: stamp, face: face,
                                      original: String(original), year: year, text: text, evidence: evidence,
                                      front: front, index: index, catalogFace: catalogFace)
                   || confirmedCorrection(decision, entries: entries, scores: scores, stamp: stamp, face: face,
                                      year: year, text: text, original: String(original),
                                      inkAgrees: evidence.agreesOnColor(decision.entry), catalogFace: catalogFace)) {
            selected = image.number
        }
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
