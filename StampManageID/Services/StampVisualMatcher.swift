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

    struct Hit {
        let key: UInt32
        let vision: Int
        let lines: Int
        var distance: Int { vision + lines }
    }

    // Counting scores have a small fixed range. Keep the cut-off and just
    // enough ties (in row-key order), without sorting or copying the index.
    private struct Cutoff {
        let score: Int
        var ties: Int

        init(_ histogram: [Int], limit: Int) {
            var left = limit
            for (value, frequency) in histogram.enumerated() {
                if left <= frequency {
                    score = value
                    ties = left
                    return
                }
                left -= frequency
            }
            score = histogram.count
            ties = 0
        }

        mutating func accepts(_ value: Int) -> Bool {
            if value != score { return value < score }
            guard ties > 0 else { return false }
            ties -= 1
            return true
        }
    }

    @inline(__always)
    private func bestDistance(_ lines: Bits, in crops: UnsafeBufferPointer<Bits>) -> Int {
        guard let start = crops.baseAddress else { return 513 }
        var i = 0, best = 513
        while i < crops.count {
            let distance = StampVisualMatcher.distance(start[i], lines)
            if distance < best { best = distance }
            i &+= 1
        }
        return best
    }

    // Search every indexed picture before applying issuer, date or price
    // filters. Use a second shortlist for strong Vision hits with poor framing.
    func nearest(vision: Bits, previews: [Bits], windows: [Bits]) -> [Hit] {
        guard !previews.isEmpty, !windows.isEmpty, !Task.isCancelled else { return [] }
        return data.withUnsafeBytes { bytes in
            let start = Self.headerSize + count * 4
            var scores = [SIMD2<UInt16>](repeating: .zero, count: count)
            var combined = [Int](repeating: 0, count: 1025)
            var visual = [Int](repeating: 0, count: 513)
            previews.withUnsafeBufferPointer { crops in
                for i in 0..<count {
                    if i.isMultiple(of: 4096), Task.isCancelled { return }
                    let offset = start + 128 * i
                    let value = StampVisualMatcher.distance(vision, bytes.loadUnaligned(fromByteOffset: offset, as: Bits.self))
                    let lines = bytes.loadUnaligned(fromByteOffset: offset + 64, as: Bits.self)
                    let best = bestDistance(lines, in: crops)
                    scores[i] = SIMD2(UInt16(value), UInt16(value + best))
                    combined[value + best] += 1
                    visual[value] += 1
                }
            }
            guard !Task.isCancelled else { return [] }
            var joint = Cutoff(combined, limit: 512)
            var appearance = Cutoff(visual, limit: 128)
            var hits = [Hit]()
            hits.reserveCapacity(640)
            windows.withUnsafeBufferPointer { crops in
                for i in scores.indices {
                    let value = Int(scores[i].x)
                    // Advance both tie counts even when the lists overlap.
                    let byVision = appearance.accepts(value)
                    guard joint.accepts(Int(scores[i].y)) || byVision else { continue }
                    if Task.isCancelled { return }
                    let lines = bytes.loadUnaligned(fromByteOffset: start + 128 * i + 64, as: Bits.self)
                    let best = bestDistance(lines, in: crops)
                    let key = bytes.loadUnaligned(fromByteOffset: Self.headerSize + 4 * i, as: UInt32.self)
                    hits.append(Hit(key: key, vision: value, lines: best))
                }
            }
            guard !Task.isCancelled else { return [] }
            hits.sort { ($0.distance, $0.vision, $0.key) < ($1.distance, $1.vision, $1.key) }
            return hits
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
        case frenchOccupation = "1N", croatianDue = "2LJ", serbianDue = "2NJ"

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
            if (issuer == ["hungary"] || issuer == ["hungary", "french", "occupation"]),
               year == 1919, frenchOccupation.acceptsBase(number),
               legend.isSuperset(of: ["magyar", "occupation", "francaise"]),
               marking.isSuperset(of: ["occupation", "francaise"]) {
                return .frenchOccupation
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
            if StampCatalog.serbianOccupationDue(stamp) { return .serbianDue }
            if category == "occupation" {
                if clearMarking(stamp) { return occupation(stamp, number: number) }
                // Two explicitly named markings can be described as a double
                // overprint. Keep doubled impressions and uncertain text blocked.
                guard stamp.variety.lowercased().hasPrefix("double overprint:"),
                      occupation(stamp, number: number) == .baranya,
                      StampCatalog.words(stamp.textOnStamp).contains("koztarsasag"),
                      StampCatalog.words(stamp.variety).isSuperset(of: ["koztarsasag", "diagonal", "plus"]) else { return nil }
                var marks = stamp
                marks.variety = String(stamp.variety.dropFirst("double overprint:".count))
                return clearMarking(marks) ? .baranya : nil
            }
            if StampCatalog.italianOccupationDue(stamp), clearMarking(stamp) {
                return .occupationDue
            }
            if category == "postage due", StampCatalog.croatiaSlavonia(stamp),
               clearMarking(stamp), StampCatalog.words(stamp.textOnStamp).contains("magyar"),
               StampCatalog.words(stamp.variety).contains("overprint"),
               (number.hasPrefix("1LJ") && number.dropFirst(3).first?.isNumber == true
                    && number.dropFirst(3).allSatisfy(\.isNumber)) || croatianDue.acceptsBase(number) {
                return .croatianDue
            }
            guard let service = Service(rawValue: String(number.prefix(1))), service.acceptsBase(number),
                  clearMarking(stamp, allowSurtax: (service == .semiPostal || service == .airPost)
                    && stamp.denomination.contains("+")) else { return nil }
            let words = StampCatalog.words(stamp.textOnStamp)
            let air = !words.isDisjoint(with: ["airmail", "aerienne", "aereo", "aerea"])
                || (words.contains("eesti") && words.isSuperset(of: ["ohu", "post"]))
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
                    && ["SG", "OSGS"].contains { mark in
                        [stamp.textOnStamp, stamp.variety].allSatisfy {
                            $0.uppercased().replacingOccurrences(of: ".", with: "").split { !$0.isLetter }.contains(Substring(mark))
                        }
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
                let colonial = words.isSuperset(of: ["segnatasse", "colonia"])
                    && !words.isDisjoint(with: StampCatalog.words(stamp.country))
                guard category == "postage due", colonial || !words.isDisjoint(with: ["porteado", "percevoir", "taxe", "تاقسه"])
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
            case .berlin, .baranya, .banat, .occupationDue, .croatianDue, .serbianDue, .frenchOccupation: return nil
            }
            return service
        }

        // Ottoman newspaper stamps reuse regular designs. The script alone
        // cannot establish the service. Include these photos for review only.
        static func reviewNewspapers(_ stamp: StampIdentification, issuer: String, year: Int?) -> Bool {
            guard issuer == "Turkey", let year, (1879...1918).contains(year),
                  stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
                  clearMarking(stamp), StampCatalog.words(stamp.designSubject).contains("tughra")
            else { return false }
            let mark = StampCatalog.words(stamp.variety)
            return mark.contains("overprint") && !mark.isDisjoint(with: ["ottoman", "calligraphic", "crescent", "arabic"])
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
        var series = ""
        var appearance = CatalogAppearance()
    }

    struct Score {
        let entry: Entry
        let vision: Int
        let lines: Int
    }

    fileprivate typealias Bits = StampFingerprint.Bits

    @inline(__always)
    fileprivate static func distance(_ a: Bits, _ b: Bits) -> Int {
        // Both layouts are exactly eight UInt64s. Explicit word counts avoid
        // the per-lane SIMD iterator in unoptimized builds. The sum is <= 512.
        typealias Words = (UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64)
        let left = unsafeBitCast(a, to: Words.self)
        let right = unsafeBitCast(b, to: Words.self)
        var total = (left.0 ^ right.0).nonzeroBitCount
        total &+= (left.1 ^ right.1).nonzeroBitCount
        total &+= (left.2 ^ right.2).nonzeroBitCount
        total &+= (left.3 ^ right.3).nonzeroBitCount
        total &+= (left.4 ^ right.4).nonzeroBitCount
        total &+= (left.5 ^ right.5).nonzeroBitCount
        total &+= (left.6 ^ right.6).nonzeroBitCount
        total &+= (left.7 ^ right.7).nonzeroBitCount
        return total
    }

    // Scoped to one front. Reuse the Vision request, crop signatures and
    // exact distances in the normal catalog pass, including concurrent scans.
    struct Search {
        let front: Data
        let vision: StampFingerprint.Bits
        let windows: [StampFingerprint.Bits]
        let hits: [StampVisualIndex.Hit]
        let linesByKey: [UInt32: Int]

        init?(front: Data) {
            guard !front.isEmpty, !Task.isCancelled, let index = StampVisualIndex.bundled,
                  let vision = try? StampFingerprint.vision(front, center: index.center),
                  let samples = try? StampFingerprint.lineSamples(front) else { return nil }
            let matches = index.nearest(vision: vision, previews: samples.previews, windows: samples.windows)
            guard !matches.isEmpty else { return nil }
            self.front = front
            self.vision = vision
            windows = samples.windows
            hits = matches
            linesByKey = Dictionary(matches.map { ($0.key, $0.lines) }, uniquingKeysWith: min)
        }
    }

    static func compare(_ entries: [Entry], index: StampVisualIndex, front: Data,
                        cropped: Bool = false, search: Search? = nil) throws -> [Score] {
        var pictures: [(entry: Entry, vision: Bits, lines: Bits)] = []
        for entry in entries {
            if let pair = index.fingerprints(for: entry.key) {
                var item = entry
                item.appearance = pair.appearance
                pictures.append((item, pair.vision, pair.lines))
            }
        }
        guard !pictures.isEmpty, !Task.isCancelled else { return [] }
        let prepared = !cropped && search?.front == front ? search : nil
        let query = try prepared?.vision ?? StampFingerprint.vision(front, center: index.center)
        let windows = try prepared?.windows ?? StampFingerprint.windows(front, cropped: cropped)
        guard !windows.isEmpty else { return [] }
        // Bound the more expensive alignment search when the amount was unreadable.
        let ranked = pictures.map { ($0.entry, distance($0.vision, query), $0.lines) }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.key < $1.0.key }
        var scores = [Score]()
        for (entry, vision, lines) in ranked.prefix(1024) {
            if Task.isCancelled { return [] }
            var best = prepared?.linesByKey[entry.key] ?? 513
            if best == 513 {
                for crop in windows { best = min(best, distance(lines, crop)) }
            }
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
        case .overprint, .darkType:
            return false // These masks do not distinguish numeral sizes or barred variants.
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

    static func clearMarking(_ stamp: StampIdentification, allowSurtax: Bool = false) -> Bool {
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
                    if object == "bar", words.contains("surcharge"),
                       words.dropFirst(i + 1).starts(with: ["bar", "cancelling"]) { return false }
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

    // A printed date and repeated halfpenny values can confirm a fractional
    // denomination. Keep the fraction intact, including the space in "2 1/2".
    static func datedHalfpence(_ face: String, legend: String, year: Int) -> Bool {
        guard face.hasSuffix(".5d"), let whole = Int(face.dropLast(3)), whole > 0 else { return false }
        guard !legend.contains(where: { "+?%".contains($0) }),
              StampCatalog.words(legend).contains("halfpenny") else { return false }
        var numbers = legend.replacingOccurrences(of: "½", with: " 1/2")
            .split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isNumber) }
        guard numbers.count == 5, let date = numbers.firstIndex(of: Substring(String(year))),
              date.isMultiple(of: 2) else { return false }
        numbers.remove(at: date)
        let value = Substring(String(whole))
        return numbers == [value, "1/2", value, "1/2"]
    }

    // A marked design can be distinctive even when its base stamp shares
    // most of the artwork. Check the actual inscription independently of the
    // estimated date. The caller has already rejected hidden same-issue rivals.
    private static func verifiedOverprint(_ best: Score, rivals: [Score], entries: [Entry],
                                           stamp: StampIdentification, face: String, year: Int,
                                           service: Service?, listed: String?, quoted: String?,
                                           front: Data, evidence: Evidence) -> Bool {
        let target = best.entry
        let mark = StampCatalog.words(stamp.variety)
        guard let issued = target.year, !rivals.isEmpty, !face.isEmpty, !face.contains(" on "),
              !face.contains("?"), !entries.contains(where: { $0.incompletePrice || $0.reviewOnly }),
              listed != face, quoted == nil || quoted == target.candidate.number,
              !mark.isDisjoint(with: ["overprint", "overprinted"]),
              mark.isDisjoint(with: ["surcharge", "surcharged", "probable", "likely", "partial", "unknown",
                                     "unreadable", "unconfirmed", "specimen", "trial", "proof"]),
              !stamp.shortDesc.contains("?"),
              StampCatalog.words(target.variety).isDisjoint(with: ["inverted", "double", "doubled", "omitted"]),
              rivals.allSatisfy({ $0.vision > best.vision }) else { return false }
        let printed = StampCatalog.words(stamp.textOnStamp)
        let label = StampCatalog.words(target.candidate.description)
        let dated = issued == year || StampCatalog.inIssueRange(year, start: issued, issued: target.candidate.year)
        let allPictured = entries.count == rivals.count + 1
        // A foreign post office may use the unchanged British denomination.
        // A LEVANT inscription is different from a local-currency surcharge.
        if service == nil, dated, allPictured, mark.contains("levant"), printed.contains("levant"),
           label.contains("british"), face.hasSuffix("p"), printed.contains("pence"),
           listed == nil || listed?.contains(" on ") == true {
            return priceNumerals(face, in: stamp.textOnStamp) && evidence.agreesOnSpacing(target)
                && best.vision <= 140 && best.lines <= 110
                && rivals.allSatisfy { $0.vision >= best.vision + 40 && $0.lines >= best.lines + 40 }
        }
        guard let listed, listed.first?.isNumber == true, !listed.contains(where: { "+?".contains($0) }),
              !listed.contains(" on ") else { return false }
        // Require the Irish provisional inscription and year as well as
        // independent evidence of several lines of red ink on the front.
        if service == nil, year == issued, allPictured, mark.contains("red"), !mark.contains("black"),
           printed.isSuperset(of: ["rialtas", "heireann"]),
           label.isSuperset(of: ["red", "overprint"]), evidence.agreesOnGauge(target),
           listed.hasSuffix("d"), datedHalfpence(face, legend: stamp.textOnStamp, year: year),
           best.vision <= 145, best.lines <= 180, rivals.allSatisfy({ rival in
               rival.vision >= best.vision + 20 && !(rival.entry.year == year &&
                   StampCatalog.words(rival.entry.candidate.description).contains("red"))
           }) {
            return StampInk.hasRedLettering(front, multiline: true)
        }
        guard priceNumerals(face, in: stamp.textOnStamp), evidence.agreesOnSpacing(target),
              best.lines <= 125, rivals.allSatisfy({ $0.lines >= best.lines + 30 }) else { return false }
        // An official marking is already required by Service.recognized.
        // Require a named design in the lettering and a unique issue year.
        if service == .official, year == issued, label.contains("overprinted"),
           mark.contains("official"), best.vision <= 175,
           entries.allSatisfy({ $0.key == target.key || $0.year != issued }),
           rivals.allSatisfy({ $0.vision >= best.vision + 20 && $0.lines >= best.lines + 60 }) {
            let design = StampCatalog.words(stamp.designSubject).subtracting(StampCatalog.words(stamp.country))
            return design.count >= 2 && design.isSubset(of: printed)
        }
        // A transferred portrait can be dated as the original issue. Require
        // the literal territory, two subject words, ink and both edge checks.
        let territory = StampCatalog.words(stamp.country)
        let subject = label.intersection(StampCatalog.words(stamp.designSubject)).subtracting(territory)
            .subtracting(["overprint", "overprinted", "ovpt", "optd", "ovptd"])
        // A pale image may not yield a measured ink family. In that case
        // require the same named ink and two unusually clear image matches.
        let distinct = evidence.ink == nil && best.vision <= 100 && best.lines <= 100
            && StampInk.family(target.color) != nil && target.color.lowercased() == stamp.color.lowercased()
            && rivals.allSatisfy { $0.vision >= best.vision + 50 && $0.lines >= best.lines + 50 }
        return service == nil && quoted == target.candidate.number && abs(issued - year) <= 15
            && !territory.isEmpty && territory.isSubset(of: printed) && territory.isSubset(of: mark)
            && !label.isDisjoint(with: ["overprint", "overprinted", "ovpt", "optd", "ovptd"])
            && subject.count >= 2 && evidence.agreesOnGauge(target) && (evidence.agreesOnColor(target) || distinct)
            && best.vision <= 150 && rivals.allSatisfy { $0.vision >= best.vision + 5 }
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
        if verifiedOverprint(best, rivals: rivals, entries: entries, stamp: stamp, face: face,
                              year: year, service: service, listed: listed, quoted: quoted,
                              front: front, evidence: evidence) { return target }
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

    // A decimal price can be printed without the leading zero. Require the
    // two distinct cents values and reject extra numerals except a full date
    // from the underlying design. A year or a cancellation is not a price.
    static func decimalSurcharge(_ face: String, legend: String, year: Int) -> Bool {
        let parts = face.components(separatedBy: " on ")
        guard year >= 1840, parts.count == 2, parts[0] != parts[1], !legend.contains(where: { "+?%".contains($0) }),
              parts.allSatisfy({ $0.count == 3 && $0.last == "c" && $0.prefix(2).allSatisfy(\.isNumber) })
        else { return false }
        var amounts = [String]()
        for token in legend.split(whereSeparator: { $0.isWhitespace || $0 == "/" }) where token.contains(where: \.isNumber) {
            let fields = token.split(separator: "-", omittingEmptySubsequences: false)
            if fields.count == 3, let date = Int(fields[0]), (1840...year).contains(date),
               let month = Int(fields[1]), (1...12).contains(month),
               let day = Int(fields[2]), (1...31).contains(day) { continue }
            guard token.count == 3, token.first == ".", token.dropFirst().allSatisfy(\.isNumber) else { return false }
            amounts.append(String(token.dropFirst()) + "c")
        }
        return amounts == parts
    }

    // Verify a clearly read overprint against the catalog description and
    // both image comparisons. Use all entries for ambiguity checks, even
    // when the catalog lacks a photograph or a measurement for a rival.
    private static func supportedOverprint(_ decision: Decision, stamp: StampIdentification, face: String,
                                          original: String, year: Int, text: ScottMatch?, front: Data,
                                          entries: [Entry], scores: [Score], evidence: Evidence,
                                          catalogFace: (String) -> String?) -> Bool {
        let target = decision.entry
        let number = target.candidate.number
        guard decision.automatic, !original.isEmpty, original != number, let issued = target.year, issued >= 1840,
              abs(issued - year) <= 5, evidence.observedEdge == .perforated, clearMarking(stamp),
              !face.contains("+"), scores.count > 1,
              let best = scores.first(where: { $0.entry.key == target.key }),
              best.vision <= 170, best.lines <= 135, !entries.contains(where: { $0.incompletePrice }),
              let listed = catalogFace(original), listed.first?.isNumber == true,
              !listed.contains(where: { "?+".contains($0) }) else { return false }
        let mark = StampCatalog.words(stamp.variety)
        let label = StampCatalog.words(target.candidate.description)
        let printed = StampCatalog.words(stamp.textOnStamp)
        let service = Service.recognized(stamp)
        guard mark.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable"]),
              StampCatalog.words(target.variety).isDisjoint(with: ["inverted", "doubled", "double", "omitted"])
        else { return false }
        if let service {
            guard service.acceptsBase(original), service.acceptsBase(number) else { return false }
        } else {
            guard stamp.isBackOfBook == false, original.allSatisfy(\.isNumber), number.allSatisfy(\.isNumber),
                  ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()) else { return false }
        }
        let others = entries.filter { $0.key != target.key }
        let rivals = scores.filter { $0.entry.key != target.key }
        let pictured = Set(rivals.map { $0.entry.key })
        for other in others {
            let alternate = other.candidate.number
            if alternate.hasPrefix(number) && alternate.dropFirst(number.count).allSatisfy(\.isLetter) { return false }
            if !pictured.contains(other.key) && (alternate == original || other.year == issued ||
                other.candidate.description == target.candidate.description) { return false }
        }
        func leads(vision: Int, lines: Int) -> Bool {
            rivals.allSatisfy { $0.vision >= best.vision + vision && $0.lines >= best.lines + lines }
        }
        if face.contains(" on ") {
            // A dated base can predate the surcharge. No inference from the
            // date alone or from a common base stamp without distinct artwork.
            return service == nil && listed != face && issued == year && entries.count == scores.count
                && best.vision <= 115 && best.lines <= 115 && leads(vision: 60, lines: 60)
                && evidence.agreesOnSpacing(target) && label.contains(where: { $0.hasPrefix("surch") })
                && (mark.contains("surcharge") || mark.contains("surcharged")
                    || (stamp.variety.lowercased().contains(" on ") && stamp.shortDesc.lowercased().contains("surcharg")))
                && decimalSurcharge(face, legend: stamp.textOnStamp, year: issued)
        }
        guard !mark.isDisjoint(with: ["overprint", "overprinted"]) else { return false }
        let amount = face.prefix(while: \.isNumber)
        if service == .airPost {
            // A new authority can be printed across an older commemorative.
            // Require its literal multi-word legend even when dates differ.
            let authority = label.subtracting(["overprinted", "overprint", "ovpt", "ovptd"])
            let numbers = stamp.textOnStamp.split { !$0.isNumber }.map { String($0) }
            return listed != face && issued >= year && issued - year <= 3 && face == amount + "fr"
                && !amount.isEmpty && numbers.contains(String(amount))
                && numbers.allSatisfy { $0 == amount || ($0.count == 4 && (1840...issued).contains(Int($0) ?? 0)) }
                && label.contains("overprinted") && authority.count >= 2
                && authority.isSubset(of: printed) && authority.isSubset(of: mark)
                && text?.candidates.contains(where: { $0.number == number }) == true
                && others.allSatisfy { !authority.isSubset(of: StampCatalog.words($0.candidate.description)) }
                && best.lines <= 120 && best.vision <= 155 && leads(vision: 25, lines: 60)
        }
        guard evidence.agreesOnSpacing(target) else { return false }
        if service == .official {
            if listed != face {
                return year == issued && scores.count == entries.count && leads(vision: -5, lines: 40)
                    && text?.candidates.first?.number == number && priceNumerals(face, in: stamp.textOnStamp)
                    && label.isSuperset(of: ["official", "overprinted"]) && mark.contains("official")
                    && printed.contains("official") && others.allSatisfy { $0.year != issued }
            }
            // A dated official overprint can reuse the same value and design.
            // Require the original photo, a visible day and year, and an
            // overprint on the catalog row. Reject a tie on the base design.
            let dates = stamp.variety.split { !$0.isNumber }.compactMap { Int($0) }
            let digits = stamp.textOnStamp.split { !$0.isNumber }.map {
                $0.compactMap(\.wholeNumberValue).map(String.init).joined()
            }
            return dates.count == 2 && (1...31).contains(dates[0]) && dates[1] == year
                && (0...1).contains(issued - year) && !amount.isEmpty
                && face.count > amount.count && face.dropFirst(amount.count).allSatisfy(\.isLetter)
                && String(amount) != String(dates[0]) && String(amount) != String(year)
                && Set(digits) == [String(amount), String(dates[0]), String(year)]
                && StampCatalog.words(target.variety).contains("ovpt")
                && rivals.contains { $0.entry.candidate.number == original && $0.entry.year.map { $0 < year } == true }
                && leads(vision: 60, lines: 20) && best.vision <= 110 && others.allSatisfy { $0.year != issued }
        }
        guard listed != face else { return false }
        if service == .frenchOccupation {
            return year == issued && scores.count == entries.count && mark.contains("red")
                && printed.contains("filler") && priceNumerals(face, in: stamp.textOnStamp)
                && leads(vision: 15, lines: 30)
                && label.contains("red") && target.color.hasSuffix("(R)") && StampInk.hasRedLettering(front)
        }
        guard service == nil, evidence.agreesOnGauge(target) else { return false }
        if face.hasSuffix(".5c") {
            // Fractional centesimi on transferred stamps. Check the fraction
            // as one price and require the same colonial marking twice.
            let inscription = mark.intersection(printed)
            let value = String(amount) + " 1/2"
            let line = stamp.textOnStamp.replacingOccurrences(of: " / ", with: " ")
            guard !amount.isEmpty, line.contains(value + " "), line.split(whereSeparator: { !$0.isNumber }) == [amount, "1", "2"],
                  inscription.contains("colonia"), !inscription.isDisjoint(with: StampCatalog.words(stamp.country)),
                  label.contains(where: { $0.hasPrefix("ovpt") }), printed.contains("cent"),
                  let ink = StampInk.family(target.color), StampInk.measure(front) == ink,
                  StampCatalog.colors(stamp.color).contains(where: { StampInk.family($0) == ink }) else { return false }
            return best.vision <= 140 && best.lines <= 115 && scores.count == entries.count && leads(vision: 0, lines: 55)
        }
        // The unoverprinted portrait may have a better text match. A literal
        // inscription and the overprint color can distinguish the two.
        let inks: Set<String> = ["green", "red", "black", "blue", "violet"]
        let ink = mark.intersection(inks)
        let legend = mark.intersection(printed).intersection(label).subtracting(inks)
            .subtracting(["overprint", "overprinted", "ovpt", "ovprt", "surcharge"])
        return year == issued && ink.count == 1 && ink.isSubset(of: label)
            && (label.contains("ovprt") || label.contains("overprinted"))
            && legend.contains(where: { $0.count >= 5 }) && leads(vision: 10, lines: 25)
            && priceNumerals(face, in: stamp.textOnStamp) && !amount.isEmpty
            && others.allSatisfy { $0.year != issued || !legend.isSubset(of: StampCatalog.words($0.candidate.description)) }
    }

    // Two perforations of one design can trade first place between Vision and
    // line matching. Measure their lead over the nearest *different* design.
    static func perforationFamily(_ scores: [Score], entries: [Entry], stamp: StampIdentification, text: ScottMatch?,
                                  conflictingOriginal: Bool, incompatible: (Entry) -> Bool) -> ScottMatch? {
        guard let first = scores.min(by: { $0.vision < $1.vision }), first.vision <= 160 else { return nil }
        let base = String(first.entry.candidate.number.prefix(while: \.isNumber))
        guard !base.isEmpty, let root = scores.first(where: { $0.entry.candidate.number == base }),
              StampCatalog.printedSubject(root.entry.candidate, stamp: stamp) else { return nil }
        let design = root.entry.candidate.description.lowercased()
        guard !["overprint", "ovpt", "ovprt", "surcharg"].contains(where: design.contains) else { return nil }
        // The variety field also holds illustration codes such as A303a.
        // A code alone is compatible with an unmarked listing. Keep different
        // codes and any descriptive variety (overprint, sheet, error) separate.
        func illustrationOnly(_ value: String) -> Bool {
            value.isEmpty || value.range(of: "^A[0-9]{1,4}[a-z]?$", options: .regularExpression) != nil
        }
        let family = scores.filter { score in
            let entry = score.entry
            let item = entry.candidate
            return StampCatalog.sameIssue(base, item.number) && item.number.count <= base.count + 1
                && item.description.lowercased() == design && item.denomination == root.entry.candidate.denomination
                && illustrationOnly(entry.variety) && !entry.incompletePrice && !entry.reviewOnly && !entry.edgeConflict
                && StampCatalog.edge(item.perforation) == .perforated && StampCatalog.gauge(item.perforation) != nil
                && score.vision <= 160 && score.lines <= 150 && !incompatible(entry)
        }
        let keys = Set(family.map { $0.entry.key })
        let candidates = family.map { $0.entry.candidate }.sorted { $0.number < $1.number }
        guard (2...5).contains(family.count), keys.contains(root.entry.key),
              Set(family.map(\.entry.variety).filter { !$0.isEmpty }).count <= 1,
              Set(candidates.map { $0.number.lowercased() }).count == family.count,
              Set(candidates.compactMap { StampCatalog.gauge($0.perforation) }).count == family.count,
              let lines = family.map(\.lines).min(), let vision = family.map(\.vision).min() else { return nil }
        let others = scores.filter { !keys.contains($0.entry.key) }
        guard let otherVision = others.map(\.vision).min(), let otherLines = others.map(\.lines).min() else { return nil }
        let gaps = (otherVision - vision, otherLines - lines)
        guard min(gaps.0, gaps.1) >= 10, max(gaps.0, gaps.1) >= 40 else { return nil }
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let numbers = Set(candidates.map { $0.number.lowercased() })
        guard conflictingOriginal || original.isEmpty || numbers.contains(original.lowercased()),
              text?.recommendedNumber.map({ numbers.contains($0.lowercased()) }) ?? true else { return nil }
        // Missing photos cannot count as a win over another listing of the design.
        let scored = Set(scores.map { $0.entry.key })
        guard !entries.contains(where: {
            !scored.contains($0.key) && $0.candidate.description.lowercased() == design
        }) else { return nil }
        // A photo supports the design, not a particular printing. Retain a
        // proposed suffix for review without certifying it from the image.
        let keepSuffix = original != base && numbers.contains(original.lowercased())
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: keepSuffix ? nil : base,
                          candidates: candidates, visualNumber: base, needsPerforationCheck: true)
    }

    // A decimal such as 2f25 is one amount. A separate "2 Fcs" can
    // identify the base. Never split the new amount to manufacture a base.
    static func printedFrancPair(_ price: String, stamp: StampIdentification) -> String? {
        guard price.hasSuffix("fr"), price.count <= 10,
              clearMarking(stamp), stamp.variety.count < 300, stamp.textOnStamp.count < 500,
              !StampCatalog.words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]) else { return nil }
        let parts = price.dropLast(2).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[1].count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let printed = parts[0] + "f" + parts[1] + (parts[1].count == 1 ? "0" : "")
        let fields = stamp.variety.lowercased().components(separatedBy: " on ")
        guard fields.count == 2, fields[0].split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(Substring(printed)),
              let raw = fields[1].split(whereSeparator: { !$0.isNumber }).first,
              (1...3).contains(raw.count), raw.first != "0" else { return nil }
        let base = String(raw)
        let pair = price + " on " + base + "fr"
        let legend = stamp.textOnStamp.lowercased()
            .replacingOccurrences(of: #"\bfcs?\b"#, with: "fr", options: .regularExpression)
        guard fields[1].hasPrefix(base), legend.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(Substring(printed)),
              confirmsValues(pair, legend: stamp.variety), confirmsSpacedValues(pair, legend: legend, variety: ""),
              [stamp.variety, legend].allSatisfy({ $0.split { !$0.isNumber }.count == 3 })
        else { return nil }
        return pair
    }

    // The description and legend must agree on both currency units
    // and numbers. A period can be a thousands separator, not a decimal.
    static func repeatedThousands(_ face: String, stamp: StampIdentification) -> Bool {
        let fields = stamp.variety.lowercased().components(separatedBy: " on ")
        guard fields.count == 2, fields[1].first?.isNumber == true, clearMarking(stamp), permitsDarkSurcharge(stamp.variety),
              StampCatalog.words(fields[0]).contains("black"), fields[0].contains("surcharg") else { return false }
        return [stamp.variety, stamp.textOnStamp].allSatisfy { text in
            let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
            let fields = words.filter { $0 == "bs" || $0.contains(where: \.isNumber) }
            return fields.count == 5 && fields.first == "bs" && fields.last == "bs"
                && printedSurcharge(face, legend: text)
        }
    }

    // Confirm both sides of a surcharge in the actual inscription. A decimal
    // comma and a thousands separator have different roles. Only accept the
    // specified pair, without guessing amounts from a date or a partial price.
    static func printedSurcharge(_ face: String, legend: String, endingIn year: Int? = nil) -> Bool {
        let parts = face.components(separatedBy: " on ")
        guard parts.count == 2, parts[0] != parts[1], !legend.contains(where: { "?+%".contains($0) }),
              parts.allSatisfy({ $0.last == "b" && Int($0.dropLast()).map { $0 > 0 } == true }) else { return false }
        let fields = legend.replacingOccurrences(of: " / ", with: " ").split { !$0.isNumber && !".,/".contains($0) }
        let numbers = fields.filter { $0.contains(where: \.isNumber) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) }
        let values = parts.map { String($0.dropLast()) }
        if let year {
            // The event dates are separate from the two currency amounts.
            guard numbers.count == 4, numbers[0].count == 4, let start = Int(numbers[0]),
                  start < year, numbers[1] == String(year) else { return false }
            let range = legend.filter { !$0.isWhitespace }
            guard range.contains(numbers[0] + "-" + numbers[1]) || range.contains(numbers[0] + "–" + numbers[1])
            else { return false }
            return zip(numbers.suffix(2), values.reversed()).allSatisfy { observed, expected in
                observed == expected + ",00" || observed == expected + ".00"
            }
        }
        guard numbers.count == 2, values[0].count > 3, values[0].count <= 6,
              numbers[1] == values[1] else { return false }
        let groups = numbers[0].split(omittingEmptySubsequences: false) { $0 == "," || $0 == "." }
        return groups.count == 2 && groups[1].count == 3 && groups.joined() == values[0]
    }

    // The global search includes many stamps of other denominations printed
    // from the same plate. A clear winner within the exact price group can
    // still be supported by lettering even when another value ranks first.
    private static func supportedMarking(_ search: Search, entries: [Entry], scores: [Score],
                                         stamp: StampIdentification, face: String, year: Int,
                                         result: ScottMatch?, evidence: Evidence,
                                         index: StampVisualIndex, front: Data,
                                         catalogFace: (String) -> String?) -> Entry? {
        guard result?.recommendedNumber == nil, !stamp.variety.isEmpty, hasReliableValue(face),
              !face.contains("+"), result?.needsVarietyCheck != true, result?.needsPerforationCheck != true,
              !scores.isEmpty, clearMarking(stamp),
              let best = scores.min(by: { $0.vision + $0.lines < $1.vision + $1.lines }),
              let issued = best.entry.year, best.vision <= 165, best.lines <= 145,
              !best.entry.incompletePrice, !best.entry.edgeConflict, !evidence.incompatible(best.entry),
              let first = search.hits.first else { return nil }
        let target = best.entry
        let item = target.candidate
        let original = (stamp.scottNumber ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " #"))
        let number = item.number
        let mark = StampCatalog.words(stamp.variety)
        let label = StampCatalog.words(item.description)
        let legend = StampCatalog.words(stamp.textOnStamp)
        let others = scores.filter { $0.entry.key != target.key }
        guard !original.isEmpty, !number.isEmpty, original != number, number.last?.isNumber == true,
              result?.visualNumber == nil || result?.visualNumber == number,
              !mark.isDisjoint(with: ["overprint", "overprinted", "surcharge", "surcharged"]),
              mark.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable", "unofficial", "obscured"]),
              legend.isDisjoint(with: ["unreadable", "illegible", "uncertain", "obscured"]),
              StampCatalog.words(item.description + " " + target.variety).isDisjoint(with:
                ["inverted", "double", "omitted", "error", "pair", "reprint", "specimen"]),
              let listed = catalogFace(original), !listed.isEmpty, !listed.contains("?"),
              !StampCatalog.sameIssue(original, number) else { return nil }
        let top = first.key == target.key
        let close = search.hits.prefix(3).contains { $0.key == target.key && $0.distance <= first.distance + 20 }
        let complete = scores.count == entries.count
        func leads(_ margin: Int) -> Bool {
            others.allSatisfy { $0.vision + $0.lines >= best.vision + best.lines + margin }
        }
        let service = Service.recognized(stamp)
        if Service.requiresRestriction(stamp) {
            guard let service, service.acceptsBase(number), complete, !others.isEmpty,
                  entries.allSatisfy({ service.accepts($0.candidate.number) }) else { return nil }
            // Distinguish the original postal inscription from the name
            // added by an occupying administration. Both must be visible.
            if service == .banat, close, issued == year, best.vision <= 130, best.lines <= 125,
               listed != face, leads(70), evidence.agreesOnGauge(target), evidence.agreesOnSpacing(target),
               legend.isSuperset(of: ["magyar", "posta", "banat", "bacska"]),
               !legend.contains("koztarsasag"), mark.isSuperset(of: ["banat", "bacska"]),
               StampCatalog.words(target.variety).isSuperset(of: ["magyar", "posta"]),
               stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).contains(Substring(String(year))),
               priceNumerals(face, in: stamp.textOnStamp.replacingOccurrences(of: String(year), with: " ")) {
                return target
            }
            // Official initials alone recur across different issues. Require
            // the complete local inscription and separate wins on both images.
            if service == .official, service.acceptsBase(original), top, abs(year - issued) <= 12,
               best.vision <= 145, best.lines <= 110,
               others.allSatisfy({ $0.vision >= best.vision + 15 && $0.lines >= best.lines + 25 }),
               stamp.country.lowercased() == "sudan", mark.contains("official"),
               mark.isDisjoint(with: ["red", "blue", "violet", "green"]), label.contains("black"),
               StampCatalog.words(stamp.designSubject).contains("camel"),
               [item.description, stamp.variety, stamp.textOnStamp].allSatisfy({
                   $0.uppercased().replacingOccurrences(of: ".", with: "").split { !$0.isLetter }.contains("SG")
               }), legend.isSuperset(of: ["sudan", "milliemes", "بريد", "السودان"]),
               priceNumerals(face, in: stamp.textOnStamp),
               StampCatalog.colors(stamp.color).isSuperset(of: ["green", "brown"]) {
                return target
            }
            return nil
        }
        guard stamp.isBackOfBook == false, original.allSatisfy(\.isNumber), number.allSatisfy(\.isNumber),
              evidence.observedEdge == .perforated, result?.visualNumber == number else { return nil }
        if face.contains(" on ") {
            guard !mark.isDisjoint(with: ["surcharge", "surcharged"]),
                  issued >= 1840, abs(issued - year) <= 5, best.lines <= 115, close, leads(45),
                  stamp.stampCategory.lowercased() == "general issues" else { return nil }
            let siblings = entries.filter { $0.candidate.number != number && StampCatalog.sameIssue($0.candidate.number, number) }
            // A dated design can predate the surcharge. Require a distinctive
            // name in all three sources, both prices and matching dark ink.
            let dates = stamp.textOnStamp.split(whereSeparator: { !$0.isNumber }).filter { $0.count == 4 }
            if top, listed != face, best.vision <= 130, best.lines <= 95, leads(100),
               permitsDarkSurcharge(stamp.variety),
               dates.count == 1, let date = dates.first, let printed = Int(String(date)),
               (1840...issued).contains(printed), !face.contains(String(printed)),
               label.intersection(legend).intersection(StampCatalog.words(stamp.designSubject))
                .contains(where: { $0.count >= 5 && !["surcharge", "surcharged", "overprint"].contains($0) }),
               priceNumerals(face, in: stamp.textOnStamp.replacingOccurrences(of: String(printed), with: " ")),
               entries.allSatisfy({ candidate in
                   scores.contains { $0.entry.key == candidate.key } || siblings.contains { $0.key == candidate.key }
               }), index.surcharge(for: target.key)?.agreesWithDarkInk(in: front) == true {
                return target
            }
            guard siblings.isEmpty, year == issued, label.contains("surcharged"),
                  priceNumerals(face, in: stamp.textOnStamp) else { return nil }
            // Newspaper provisionals bear both the old service and the new
            // postage legend. Other prices on this frame can look identical.
            if entries.count == 1, listed != face, best.vision <= 135,
               label.contains("newspaper"), mark.contains("newspaper"),
               legend.isSuperset(of: ["avisporto", "postfrim", "danmark", "øre"]),
               face.components(separatedBy: " on ").allSatisfy({ $0.hasSuffix("o") }),
               priceNumerals(face, in: stamp.variety) { return target }
            // An ornamented replacement numeral and two strikeouts. A
            // missing same-year listing or a close base design blocks it.
            if top, best.lines <= 100, evidence.agreesOnSpacing(target), evidence.agreesOnColor(target),
               item.description.contains("#"), mark.isSuperset(of: ["ornaments", "bars"]),
               entries.filter({ $0.year == year }).count == 1,
               entries.allSatisfy({ entry in scores.contains { $0.entry.key == entry.key } || entry.year != year }),
               listed != face || others.contains(where: { $0.entry.candidate.number == original
                   && $0.lines > best.lines + 60 && $0.vision > best.vision + 60 }) {
                return target
            }
        } else if close, year == issued, listed == face, evidence.agreesOnSpacing(target),
                  mark.contains("overprint") || mark.contains("overprinted"),
                  let rival = others.first(where: { $0.entry.candidate.number == original }),
                  rival.entry.year == issued, leads(35), rival.lines >= best.lines + 20,
                  rival.vision >= best.vision + 10, label.contains("arched"),
                  priceNumerals(face, in: stamp.textOnStamp) {
            // A companion issue adds a date at the foot of the same design.
            // The shorter marking must be positively read, not inferred
            // from a missing date or a cancel hiding the lower inscription.
            let shared = label.intersection(mark).intersection(legend).filter { $0.count >= 5 }
            let other = rival.entry.candidate.description
            if shared.count >= 2, other.hasPrefix(item.description + " & "),
               other.lowercased().contains("bottom"), other.contains(String(issued)),
               !stamp.variety.contains(String(issued)), mark.isDisjoint(with: ["bottom", "zog", "red", "blue"]),
               !legend.contains("zog"),
               legend.contains("qindar") { return target }
        }
        return nil
    }

    // In "black surcharge on 35 aurar carmine red", the final color
    // describes the base. Only split when the added ink is explicit.
    static func permitsDarkSurcharge(_ variety: String) -> Bool {
        let colors: Set<String> = ["red", "blue", "violet", "green", "purple", "orange", "yellow", "brown", "carmine"]
        if StampCatalog.words(variety).isDisjoint(with: colors) { return true }
        let parts = variety.lowercased().components(separatedBy: " on ")
        guard parts.count == 2, parts[1].first?.isNumber == true else { return false }
        let added = StampCatalog.words(parts[0])
        return added.contains("black") && added.isDisjoint(with: colors)
            && !added.isDisjoint(with: ["surcharge", "surcharged"])
            && StampCatalog.words(parts[1]).isDisjoint(with: ["overprint", "surcharge", "ink", "bars"])
    }

    // A fallback for photographed overprints. Require agreement between
    // the worldwide ranking and the exact denomination and service group.
    // Keep existing decisions, uncertain markings and suffixes out of it.
    private static func corroboratedPhoto(_ search: Search, pool: [Entry], scores: [Score],
                                          stamp: StampIdentification, face: String, year: Int,
                                          evidence: Evidence, text: ScottMatch?, result: ScottMatch?,
                                          catalogFace: (String) -> String?) -> Entry? {
        let charity = face.contains("+")
        // Avoid a second catalog lookup for ordinary issues and weak photos.
        guard charity || stamp.variety.localizedCaseInsensitiveContains("overprint")
                || stamp.variety.localizedCaseInsensitiveContains("surcharg") else { return nil }
        let service = Service.recognized(stamp)
        if charity && service != .semiPostal { return nil }
        guard result?.needsPerforationCheck != true,
              let first = search.hits.first, search.hits.count > 1,
              let best = scores.first(where: { $0.entry.key == first.key })
                ?? (charity ? scores.first(where: { $0.entry.key == search.hits[1].key }) : nil),
              best.vision <= 155, best.lines <= 150, evidence.observedEdge == .perforated,
              let issued = best.entry.year, abs(year - issued) <= 2,
              clearMarking(stamp, allowSurtax: charity), !best.entry.reviewOnly,
              !best.entry.incompletePrice, !best.entry.edgeConflict, !evidence.incompatible(best.entry),
              let original = stamp.scottNumber?.trimmingCharacters(in: CharacterSet(charactersIn: " #")),
              !original.isEmpty, hasReliableValue(face) else { return nil }
        let target = best.entry
        let number = target.candidate.number
        guard number != original, !number.isEmpty, result?.visualNumber == nil || result?.visualNumber == number,
              charity || !pool.contains(where: { $0.candidate.number == original }),
              let listed = catalogFace(original), !listed.isEmpty, !listed.contains("?"),
              listed != face || charity else { return nil }
        let label = StampCatalog.words(target.candidate.description)
        let printed = StampCatalog.words(stamp.textOnStamp)
        let mark = StampCatalog.words(stamp.variety)
        let subject = StampCatalog.words(stamp.designSubject)
        let catalogMark = StampCatalog.words(target.variety + " " + target.candidate.description)
        guard catalogMark.isDisjoint(with: ["inverted", "double", "omitted", "error", "imperforate"]),
              mark.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable", "unofficial"]),
              !pool.contains(where: { other in
                  other.key != target.key && other.candidate.number.hasPrefix(number)
                      && other.candidate.number.dropFirst(number.count).allSatisfy(\.isLetter)
              }) else { return nil }
        if let service {
            guard service.acceptsBase(number), service.acceptsBase(original)
                || (service == .croatianDue && original.hasPrefix("1LJ")),
                pool.allSatisfy({ service.accepts($0.candidate.number) }) else { return nil }
        } else {
            guard stamp.isBackOfBook == false, !Service.requiresRestriction(stamp),
                  number.allSatisfy(\.isNumber), original.allSatisfy(\.isNumber) else { return nil }
        }
        let rivals = scores.filter { $0.entry.key != target.key }
        let quoted = text?.candidates.first?.number == number
        let suggested = result?.visualNumber == number
        func separated(by gap: Int) -> Bool {
            !rivals.isEmpty && pool.count == scores.count && rivals.allSatisfy {
                $0.vision >= best.vision + gap && $0.lines >= best.lines + gap
            }
        }
        if charity {
            // The unmarked base can come first. Require the two printed
            // values, the catalog's named subject, and a clear lead over
            // every other charity stamp at this price, including the estimate.
            let amounts = face.split(separator: "+")
            let halves = stamp.textOnStamp.split(separator: "+")
            let design = label.subtracting(["surcharged", "overprinted"])
            guard suggested, quoted, best.vision <= 125, best.lines <= 125, separated(by: 40),
                  amounts.count == 2, halves.count == 2, label.contains("surcharged"),
                  amounts.allSatisfy({ !$0.isEmpty && $0.first?.isNumber == true && $0.last?.isLetter == true }),
                  design.count >= 2, design.isSubset(of: subject),
                  StampCatalog.colors(target.color).isSubset(of: StampCatalog.colors(stamp.color)),
                  !target.color.isEmpty, let gauge = evidence.gauge,
                  let expected = StampCatalog.gauge(target.candidate.perforation),
                  abs(gauge.lowerBound - expected.lowerBound) <= 0.5,
                  abs(gauge.upperBound - expected.upperBound) <= 0.5,
                  StampInk.supports(.redSides, in: search.front),
                  pool.allSatisfy({ $0.key == target.key ||
                      !design.isSubset(of: StampCatalog.words($0.candidate.description)) }) else { return nil }
            return zip(halves, amounts).allSatisfy { field, amount in
                field.split { !$0.isNumber }.contains(amount.prefix(while: \.isNumber))
            } ? target : nil
        }
        guard best.entry.key == first.key, search.hits[1].distance > first.distance,
              !mark.isDisjoint(with: ["overprint", "overprinted", "surcharge", "surcharged"]) else { return nil }
        if face.contains(" on ") {
            let parts = face.components(separatedBy: " on ")
            guard suggested, parts.count == 2, !parts.contains(listed),
                  !mark.isDisjoint(with: ["surcharge", "surcharged"]), separated(by: 30),
                  stamp.textOnStamp.lowercased().split(whereSeparator: { !$0.isLetter }).contains("bs")
            else { return nil }
            if service == .airPost {
                // An event name and the end of a printed anniversary span
                // distinguish airmail issues sharing the underlying design.
                let event = label.intersection(mark).intersection(printed).subtracting(StampCatalog.words(stamp.country))
                guard quoted, issued == year, !listed.contains(" on "), printed.contains("aereo"),
                      event.contains(where: { $0.count >= 5 && !["airmail", "surcharge", "overprint"].contains($0) }),
                      !rivals.contains(where: { !$0.entry.incompletePrice }),
                      printedSurcharge(face, legend: stamp.textOnStamp, endingIn: issued),
                      StampInk.supports(.redLines, in: search.front) else { return nil }
                return target
            }
            let design = label.subtracting(["designs", "design", "surcharged", "black", "dark", "red"])
            let observed = subject.contains("gateway") ? subject.union(["gate"]) : subject
            guard service == nil, label.contains("surcharged"), label.contains("black"), mark.contains("black"),
                  !mark.contains("red"), design.count >= 2,
                  design.isSubset(of: observed),
                  pool.allSatisfy({ $0.key == target.key || abs(($0.year ?? issued) - issued) > 5 }),
                  printedSurcharge(face, legend: stamp.textOnStamp) else { return nil }
            return target
        }
        guard issued == year, evidence.agreesOnGauge(target),
              !listed.contains(" on "), !listed.contains("+"),
              !mark.isDisjoint(with: ["overprint", "overprinted"]) else { return nil }
        switch service {
        case .croatianDue:
            return pool.count == 1 && label.isSuperset(of: ["hungary", "due", "overprint"])
                && printed.isSuperset(of: ["hrvatska", "magyar", "filler"])
                && subject.contains("numeral") && mark.contains("blue")
                && StampCatalog.colors(stamp.color).isSuperset(of: ["green", "red", "blue"])
                && priceNumerals(face, in: stamp.textOnStamp) ? target : nil
        case .serbianDue:
            // Other printings without photos can have the same design.
            // Require a distinct year and color for every such competitor.
            guard suggested, quoted, mark.contains("black"), !mark.contains("red"),
                  evidence.agreesOnColor(target), best.lines <= 100, priceNumerals(face, in: stamp.textOnStamp),
                  mark.contains("diagonal"), StampInk.supports(.darkFalling, in: search.front),
                  pool.allSatisfy({ $0.key == target.key || ($0.year != nil && $0.year != issued
                      && !StampCatalog.colors($0.color).isEmpty
                      && !StampCatalog.colors($0.color).isSubset(of: StampCatalog.colors(stamp.color))) })
            else { return nil }
            return target
        case .berlin:
            return suggested && label.isSuperset(of: ["berlin", "black"]) && mark.contains("black")
                && !mark.contains("red") && printed.isSuperset(of: ["deutsche", "post", "berlin"])
                && priceNumerals(face, in: stamp.textOnStamp) && pool.count == scores.count
                && !rivals.isEmpty && rivals.allSatisfy({ $0.entry.year != nil && $0.entry.year != issued && $0.lines >= best.lines + 25 })
                && StampInk.supports(.darkRising, in: search.front)
                ? target : nil
        case nil:
            // A visible overprint year can distinguish an annual reissue
            // from the identical original bearing an earlier date.
            let date = Substring(String(issued))
            let fields = stamp.textOnStamp.split { !$0.isNumber }
            let amount = face.prefix(while: \.isNumber)
            guard suggested, evidence.agreesOnColor(target), best.vision <= 110, best.lines <= 100,
                  ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
                  !amount.isEmpty, amount.count < face.count, face.dropFirst(amount.count).allSatisfy(\.isLetter),
                  fields.contains(amount), fields.contains(date), fields.allSatisfy({
                      $0 == amount || $0 == date || ($0.count == 4 && Int($0) == issued - 1)
                  }), target.variety.lowercased().contains("overprinted"),
                  target.variety.split(whereSeparator: { !$0.isNumber }).contains(date),
                  stamp.variety.split(whereSeparator: { !$0.isNumber }).contains(date),
                  separated(by: 10), !rivals.contains(where: { $0.entry.year == year
                    && $0.entry.variety.lowercased().contains("overprint") }) else { return nil }
            return target
        default: return nil
        }
    }

    // Reconsider only a photo already offered for review. Require the complete
    // price group, including unpictured rivals, and preserve supported estimates.
    private static func markedAlternative(_ match: ScottMatch, search: Search, scores: [Score], pool: [Entry],
                                          stamp: StampIdentification, face: String, year: Int, evidence: Evidence,
                                          index: StampVisualIndex, catalogFace: (String) -> String?) -> Entry? {
        guard match.recommendedNumber == nil, !match.needsVarietyCheck, !match.needsPerforationCheck,
              face.contains(" on ") || face.contains("+") || face.hasSuffix("sh"),
              let number = match.visualNumber, !number.isEmpty, number.last?.isNumber == true,
              let best = scores.first(where: { $0.entry.candidate.number == number }),
              let issued = best.entry.year, !best.entry.reviewOnly, !best.entry.incompletePrice,
              !best.entry.edgeConflict, !evidence.incompatible(best.entry), evidence.observedEdge == .perforated,
              best.lines <= 150, best.vision <= 180, pool.count == scores.count,
              clearMarking(stamp, allowSurtax: face.contains("+")) else { return nil }
        let target = best.entry
        let original = ScottConfidence.clean(stamp.scottNumber)
        let rivals = scores.filter { $0.entry.key != target.key }
        let marking = StampCatalog.words(stamp.variety)
        let legend = StampCatalog.words(stamp.textOnStamp)
        let label = StampCatalog.words(target.candidate.description + " " + target.variety)
        guard !original.isEmpty, original != number,
              marking.isDisjoint(with: ["likely", "probable", "partial", "unknown", "unreadable", "obscured"]),
              legend.isDisjoint(with: ["unreadable", "illegible", "uncertain", "obscured"]),
              label.isDisjoint(with: ["inverted", "double", "omitted", "error", "reprint", "specimen", "pair"]),
              rivals.allSatisfy({ other in
                  let code = other.entry.candidate.number
                  return code != original && !(code.hasPrefix(number) && code.dropFirst(number.count).allSatisfy(\.isLetter))
                      && other.vision + other.lines >= best.vision + best.lines + 40
              }) else { return nil }
        let listed = catalogFace(original)
        guard listed != face, listed?.isEmpty != true, listed?.contains("?") != true else { return nil }
        let nearby = search.hits.prefix(5).contains { $0.key == target.key }
        if Service.requiresRestriction(stamp) {
            guard let service = Service.recognized(stamp), service.acceptsBase(original), service.acceptsBase(number),
                  let listed, pool.allSatisfy({ service.accepts($0.candidate.number) }),
                  issued == year, nearby, best.lines <= 110,
                  !marking.isDisjoint(with: ["overprinted", "overprint"]) else { return nil }
            switch service {
            case .official:
                // "OFFICIAL" occurs on many designs. Require two readings
                // of the amount and a decisive lead on the printed lines.
                guard !listed.contains(" on "), !listed.contains("+"), legend.contains("official"),
                      marking.contains("official"),
                      confirmsShillings(face, legend: stamp.textOnStamp),
                      evidence.agreesOnColor(target), !rivals.isEmpty,
                      rivals.allSatisfy({ $0.lines >= best.lines + 50 && $0.entry.year != year })
                else { return nil }
                return target
            case .semiPostal:
                // A dated charity overprint must show postage, supplement and
                // the anniversary years, with no competing issue at this price.
                guard rivals.isEmpty, search.hits.first?.key == target.key,
                      search.hits.dropFirst().first.map({ $0.distance >= best.vision + best.lines + 40 }) == true,
                      best.vision <= 150, listed.contains("+"), label.isSuperset(of: ["surcharged", "black"]),
                      marking.contains("black"), StampInk.family(target.color) == .warm,
                      StampInk.measure(search.front) == .warm,
                      datedSupplement(face, legend: stamp.textOnStamp, year: issued) else { return nil }
                return target
            default: return nil
            }
        }

        let amounts = face.components(separatedBy: " on ")
        // A guessed number may be ordinary postage at the new price.
        // Accept a unique two-price listing only with a matching ink
        // pattern and strong global support for the underlying design.
        if amounts.count == 2, let listed, !listed.contains("+"),
           listed != amounts[1], !Service.requiresRestriction(stamp),
           stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
           original.allSatisfy(\.isNumber), number.allSatisfy(\.isNumber),
           !StampCatalog.sameIssue(original, number), nearby,
           rivals.allSatisfy({ $0.entry.incompletePrice }),
           let signature = index.surcharge(for: target.key) {
            if !listed.contains(" on "), abs(issued - year) <= 2, best.lines <= 120, best.vision <= 155,
               search.hits.first?.key == target.key,
               search.hits.dropFirst().first.map({ $0.distance >= best.vision + best.lines + 30 }) == true,
               label.isSuperset(of: ["surcharged", "black"]),
               repeatedThousands(face, stamp: stamp), signature.hasSimilarType(in: search.front) {
                return target
            }
            // Several postage dues share this frame with different values.
            // The frame alone is insufficient. Require the specific new
            // value twice, the old value twice, and a lead on Vision.
            if abs(issued - year) <= 12, best.vision <= 100, best.lines <= 130,
               listed.components(separatedBy: " on ").allSatisfy({ !amounts.contains($0) }),
               label.isSuperset(of: ["dues", "overprinted"]),
               legend.isSuperset(of: ["recouvrements", "valeurs"]),
               stamp.textOnStamp.lowercased().split(whereSeparator: { !$0.isLetter }).contains("postes"),
               marking.contains("recouvrements"), permitsDarkSurcharge(stamp.variety),
               printedFrancPair(amounts[0], stamp: stamp) == face,
               search.hits.prefix(5).allSatisfy({ $0.key == target.key || $0.vision >= best.vision + 4 }),
               signature.hasSimilarType(in: search.front) {
                return target
            }
        }
        guard stamp.isBackOfBook == false, original.allSatisfy(\.isNumber), number.allSatisfy(\.isNumber),
              stamp.stampCategory.lowercased() == "general issues", amounts.count == 2,
              amounts[0] != amounts[1], !face.contains("+"), !StampCatalog.sameIssue(original, number),
              !marking.isDisjoint(with: ["surcharge", "surcharged"]),
              listed.map({ !amounts.contains($0) }) ?? true else { return nil }
        // Decimal francs can be printed with the unit between the digits.
        // The underlying design often predates the new value by several years.
        if face.contains("."), nearby, rivals.isEmpty, abs(issued - year) <= (listed == nil ? 5 : 10),
           evidence.agreesOnSpacing(target), permitsDarkSurcharge(stamp.variety),
           confirmsSpacedValues(face, legend: stamp.textOnStamp, variety: stamp.variety),
           index.surcharge(for: target.key)?.agreesWithDarkInk(in: search.front) == true {
            return target
        }
        guard listed != nil, abs(issued - year) <= 5, evidence.agreesOnGauge(target),
              priceNumerals(face, in: stamp.textOnStamp),
              !label.isDisjoint(with: ["surcharge", "surcharged"]) else { return nil }
        // For a portrait reused at other values, require the named subject,
        // both prices in both readings, and physical corroboration.
        if evidence.agreesOnColor(target), priceNumerals(face, in: stamp.variety),
           label.intersection(StampCatalog.words(stamp.designSubject))
            .contains(where: { $0.count >= 5 && !$0.hasPrefix("surcharg") }),
           (nearby && rivals.isEmpty && evidence.agreesOnSpacing(target))
            || (abs(issued - year) <= 1 && permitsDarkSurcharge(stamp.variety)
                && index.surcharge(for: target.key)?.agreesWithDarkInk(in: search.front) == true) {
            return target
        }
        // A former official converted to ordinary postage has two service
        // inscriptions. Do not accept a misread base of a different color.
        if issued == year, label.contains("official"), marking.contains("official"),
           legend.isSuperset(of: ["tjeneste", "postfrim", "danmark", "øre"]),
           amounts.allSatisfy({ $0.hasSuffix("o") }),
           rivals.allSatisfy({ $0.entry.incompletePrice }),
           !target.color.isEmpty, StampCatalog.colors(target.color) == StampCatalog.colors(stamp.color) {
            return target
        }
        return nil
    }

    static func confirmsShillings(_ face: String, legend: String) -> Bool {
        guard face.hasSuffix("sh"), priceNumerals(face, in: legend) else { return false }
        let words = legend.lowercased().split { !$0.isLetter && !$0.isNumber }
        let units = words.indices.filter { words[$0] == "shilling" || words[$0] == "shillings" }
        guard units.count == 1, let i = units.first, i > 0,
              words.contains(face.dropLast()) else { return false }
        return writtenPrice(face, legend: words[(i - 1)...i].joined(separator: " "))
    }

    static func datedSupplement(_ face: String, legend: String, year: Int) -> Bool {
        let amounts = face.components(separatedBy: "+")
        let fields = legend.lowercased().components(separatedBy: "+")
        guard amounts.count == 2, fields.count == 2, year >= 1841,
              !legend.contains(where: { "?%/".contains($0) }) else { return false }
        let words = fields[0].split { $0.isWhitespace || $0 == "." }
        let dates = Array(words.suffix(6))
        guard dates.count == 6, let day = Int(dates[0]), (1...31).contains(day),
              dates[1].count >= 3, dates[1].allSatisfy(\.isLetter),
              dates[0] == dates[3], dates[1] == dates[4],
              Int(dates[2]) == year - 1, Int(dates[5]) == year else { return false }
        let prices = words.dropLast(6).filter { $0.contains(where: \.isNumber) }
        let supplement = fields[1].split(whereSeparator: \.isWhitespace)
        guard supplement.count == 1 || (supplement.count == 2 && supplement[1].allSatisfy(\.isLetter))
        else { return false }
        return prices == [Substring(amounts[0])] && supplement.joined() == amounts[1]
    }

    // Austrian overprint varieties can reuse both price and underlying
    // German design. Require the vertical bars themselves, a matching gauge
    // and a clear advantage over the competing overprint on that same plate.
    private static func barredPrinting(_ scores: [Score], entries: [Entry], stamp: StampIdentification,
                                       match: ScottMatch, face: String, year: Int, front: Data,
                                       evidence: Evidence) -> Entry? {
        guard stamp.country.lowercased() == "austria", stamp.isBackOfBook == false,
              stamp.stampCategory.lowercased() == "general issues", face.hasSuffix("m"),
              let original = stamp.scottNumber, !original.isEmpty, original.allSatisfy(\.isNumber),
              let number = match.visualNumber, number.allSatisfy(\.isNumber), number != original,
              let best = scores.first(where: { $0.entry.candidate.number == number }),
              let parent = scores.first(where: { $0.entry.candidate.number == original }),
              best.vision <= 190, best.lines <= 110, best.entry.year == year, parent.entry.year == year,
              !best.entry.incompletePrice, !best.entry.edgeConflict, !parent.entry.incompletePrice,
              best.entry.candidate.description == parent.entry.candidate.description + " in Black",
              best.entry.candidate.description.hasPrefix("Germany No "),
              entries.allSatisfy({ $0.key == best.entry.key || StampCatalog.sameIssue(original, $0.candidate.number)
                  || !$0.candidate.description.hasPrefix("Germany No ") }),
              scores.allSatisfy({ $0.entry.key == best.entry.key ||
                  ($0.vision >= best.vision + 25 && $0.lines >= best.lines + 45) }),
              evidence.agreesOnGauge(best.entry), !evidence.agreesOnGauge(parent.entry),
              !evidence.incompatible(best.entry), clearMarking(stamp),
              priceNumerals(face, in: stamp.textOnStamp),
              StampCatalog.words(stamp.textOnStamp).isSuperset(of: ["deutsches", "reich", "osterreich"])
        else { return nil }
        let mark = StampCatalog.words(stamp.variety)
        guard mark.isSuperset(of: ["vertical", "bars", "overprint", "osterreich"]),
              mark.isDisjoint(with: ["red", "blue", "diagonal", "partial", "likely"]),
              StampInk.pairedTriples(in: front) else { return nil }
        return best.entry
    }


    // The base and its lettered variety share a face value. Never infer an
    // omitted hyphen from transcription or a closer picture alone.
    private static func missingHyphen(_ match: ScottMatch, search: Search, scores: [Score],
                                      stamp: StampIdentification, face: String, year: Int,
                                      evidence: Evidence) -> ScottMatch? {
        let prefix = "0.5d on "
        guard let number = match.visualNumber, number.last?.isLetter == true,
              let base = match.recommendedNumber, base == ScottConfidence.clean(stamp.scottNumber),
              !base.isEmpty, base.allSatisfy(\.isNumber), number.dropLast() == base,
              !match.needsVarietyCheck, !match.needsPerforationCheck, !match.hasDenominationConflict,
              stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
              face.hasPrefix(prefix), face.hasSuffix("d"),
              let amount = Int(face.dropFirst(prefix.count).dropLast()), (1...12).contains(amount),
              let target = scores.first(where: { $0.entry.candidate.number == number }),
              target.entry.variety.lowercased() == "missing hyphen",
              target.entry.key == search.hits.first?.key,
              target.vision <= 145, target.lines <= 125 else { return nil }
        let prices = ["one penny", "two pence", "three pence", "four pence", "five pence", "six pence",
                      "seven pence", "eight pence", "nine pence", "ten pence", "eleven pence", "twelve pence"]
        let legend = stamp.textOnStamp.lowercased()
        let mark = stamp.variety.lowercased()
        guard clearMarking(stamp), legend.contains("half penny"), legend.contains(prices[amount - 1]),
              !legend.contains(where: { "-‐‑–—?".contains($0) }), mark.contains("surcharg"),
              !mark.contains("half-"), !mark.contains("hyphen"),
              StampCatalog.words(mark).isDisjoint(with: ["partial", "obscured", "double", "inverted", "uncertain"]),
              Set(match.candidates.map(\.number)) == [base, number] else { return nil }
        let pair = scores.filter { !$0.entry.reviewOnly }
        guard pair.count == 2, let parent = pair.first(where: { $0.entry.candidate.number == base }),
              pair.contains(where: { $0.entry.key == target.entry.key }),
              pair.allSatisfy({ score in
                  let entry = score.entry
                  return entry.year == year && !entry.edgeConflict && !entry.incompletePrice
                      && !evidence.incompatible(entry) && evidence.agreesOnGauge(entry)
                      && evidence.agreesOnColor(entry)
              }), parent.vision > target.vision, parent.lines >= target.lines + 15,
              StampInk.confirmsMissingHyphen(search.front) else { return nil }
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: number,
                          candidates: [target.entry.candidate, parent.entry.candidate],
                          visualNumber: number, isPhotoOverride: true)
    }

    // Resolve the ink on a repeated design independently of the base
    // artwork. A measured band alone cannot supply either the text or value.
    private static func diagonalInkChoice(_ scores: [Score], entries: [Entry], stamp: StampIdentification,
                                          face: String, year: Int, front: Data, evidence: Evidence,
                                          catalogFace: (String) -> String?) -> Entry? {
        guard scores.count > 1, let original = stamp.scottNumber,
              evidence.observedEdge == .perforated, clearMarking(stamp),
              !face.contains(" on "), !face.contains("+"), priceNumerals(face, in: stamp.textOnStamp),
              let listed = catalogFace(original), listed.first?.isNumber == true,
              !listed.contains(" on "), !listed.contains("+") else { return nil }
        let mark = StampCatalog.words(stamp.variety)
        let printed = StampCatalog.words(stamp.textOnStamp)
        let colors = mark.intersection(["red", "black", "blue", "green", "brown", "violet", "purple", "orange", "carmine"])
        guard mark.contains("overprint"), mark.isDisjoint(with: ["horizontal", "vertical"]), colors.count == 1, let name = colors.first,
              let ink = StampInk.DiagonalInk(rawValue: name),
              mark.isDisjoint(with: ["surcharge", "surcharged", "likely", "probable", "partial", "unknown"]) else { return nil }
        let berlin = Service.recognized(stamp) == .berlin
        if berlin {
            guard Service.berlin.acceptsBase(original), mark.contains("berlin"),
                  printed.isSuperset(of: ["berlin", "deutsche", "post"]),
                  printedPrice(face, legend: stamp.textOnStamp)
                    || (face.hasSuffix("m") && printed.contains("mark")) else { return nil }
        } else {
            guard ink == .red, stamp.isBackOfBook == false, !Service.requiresRestriction(stamp), stamp.stampCategory.lowercased() == "general issues",
                  original.allSatisfy(\.isNumber), listed != face else { return nil }
        }
        let matches = entries.filter { entry in
            guard entry.year == year, !entry.incompletePrice, !entry.reviewOnly else { return false }
            let label = StampCatalog.words(entry.candidate.description + " " + entry.series)
            guard label.intersection(["black", "red"]) == [name] else { return false }
            if berlin {
                return label.contains("berlin") || label.isSuperset(of: ["overprinted", "diagonally"])
            }
            return !label.isDisjoint(with: ["ovprt", "ovpt", "overprinted"])
                && mark.intersection(printed).intersection(label).contains { $0.count >= 5 && $0 != "overprint" }
        }
        guard matches.count == 1, let entry = matches.first, !entry.edgeConflict,
              let best = scores.first(where: { $0.entry.key == entry.key }), !evidence.incompatible(best.entry),
              let measured = StampInk.risingInk(in: front), measured == ink else { return nil }
        let number = entry.candidate.number
        let others = scores.filter { $0.entry.key != entry.key }
        // Do not infer a suffix or ignore an unpictured contemporary.
        guard entries.allSatisfy({ other in
            if other.key == entry.key { return true }
            let code = other.candidate.number
            if code.hasPrefix(number), code.dropFirst(number.count).allSatisfy(\.isLetter) { return false }
            return other.year != year || others.contains { $0.entry.key == other.key }
        }) else { return nil }
        if berlin {
            guard Service.berlin.acceptsBase(number), evidence.agreesOnGauge(best.entry) else { return nil }
            if original == number {
                // Retain an already matching number when the closest design
                // is nearly tied and the marking explicitly supports it.
                guard best.vision <= 180, best.lines <= 160,
                      others.allSatisfy({ $0.vision >= best.vision - 12 && $0.lines >= best.lines - 16 })
                else { return nil }
            } else {
                guard listed != face, evidence.agreesOnSpacing(best.entry), best.vision <= 155, best.lines <= 130,
                      others.allSatisfy({ $0.vision >= best.vision + 10 && $0.lines >= best.lines + 10 })
                else { return nil }
            }
        } else {
            guard number.allSatisfy(\.isNumber), !entry.color.isEmpty,
                  StampCatalog.colors(entry.color) == StampCatalog.colors(stamp.color),
                  evidence.agreesOnSpacing(best.entry), best.vision <= 140, best.lines <= 130,
                  others.allSatisfy({ $0.vision >= best.vision + 10 && $0.lines >= best.lines + 10 })
            else { return nil }
        }
        return best.entry
    }

    // The later definitive or the unsurcharged base may win the unrestricted
    // image comparison. Require an unambiguous pair of prices and an actual
    // transcription of the change before preferring a close surcharge.
    private static func transcribedSurcharge(_ search: Search, stamp: StampIdentification, face: String,
                                             scores: [Score], entries: [Entry], year: Int,
                                             evidence: Evidence, catalogFace: (String) -> String?) -> Entry? {
        let prices = face.components(separatedBy: " on ")
        let original = ScottConfidence.clean(stamp.scottNumber)
        guard prices.count == 2, prices[0] != prices[1], clearMarking(stamp),
              stamp.isBackOfBook == false, !original.isEmpty, original.allSatisfy(\.isNumber),
              ["general issues", "commemorative"].contains(stamp.stampCategory.lowercased()),
              !StampCatalog.words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]),
              entries.filter({ !$0.incompletePrice }).count == 1,
              let picture = scores.first(where: { !$0.entry.incompletePrice }),
              !picture.entry.edgeConflict, !evidence.incompatible(picture.entry),
              picture.entry.candidate.number.allSatisfy(\.isNumber),
              picture.entry.candidate.description.lowercased().contains("surcharg"),
              let issued = picture.entry.year, picture.vision <= 170, picture.lines <= 105,
              let rank = search.hits.prefix(2).firstIndex(where: { $0.key == picture.entry.key }),
              search.hits.count >= 2 else { return nil }
        let candidate = picture.entry.candidate.number
        if original != candidate {
            guard let previous = catalogFace(original), !previous.isEmpty, previous != face,
                  previous != prices[0], !previous.contains("?") else { return nil }
        }
        let legend = stamp.textOnStamp.lowercased()
        let digits = legend.split { !$0.isNumber }.map(String.init)
        let amounts = prices.map { String($0.prefix(while: \.isNumber)) }
        guard amounts.allSatisfy({ Int($0).map { $0 > 0 } == true }) else { return nil }
        let margin = search.hits[1].distance - search.hits[0].distance
        if prices[0] == amounts[0] + "p", prices[1] == amounts[1] + "sh" {
            // A slash and dash denote whole shillings, not a fraction. The
            // repeated transcription must preserve the old price as well.
            let tokens = legend.split(whereSeparator: \.isWhitespace)
            let old = amounts[1] + "/-"
            let detail = stamp.variety.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "/" && $0 != "-" }
            guard year == issued, picture.vision <= 140, picture.lines <= 90,
                  rank == 0 || margin <= 18, digits.sorted() == amounts.sorted(),
                  tokens.contains(Substring(prices[0])), tokens.contains(Substring(old)),
                  detail.contains(Substring(prices[0])),
                  detail.contains(Substring(old)) || detail.contains(Substring(amounts[1] + "s"))
            else { return nil }
        } else {
            guard rank == 0, margin >= 35 else { return nil }
            if prices[0] == amounts[0] + "fo" && prices[1] == amounts[1] + "fo" {
                // A dated design can predate the issue. Its original year is
                // useful only when both values and the obliteration agree.
                guard abs(year - issued) <= 10, digits.count == 3, digits.prefix(2).elementsEqual(amounts),
                      let date = Int(digits[2]), (0...2).contains(issued - date),
                      legend.contains("forint"), StampCatalog.words(stamp.variety).contains("bars"),
                      priceNumerals(face, in: stamp.variety),
                      StampVisualIndex.bundled?.surcharge(for: picture.entry.key)?.kind == .redType
                else { return nil }
            } else if prices[0] == amounts[0] + "i" && prices[1] == amounts[1] + "s" {
                // Peruvian intis over soles. Dates and decree numbers can
                // occur elsewhere in the legend, so bind each to its label.
                let tokens = markTokens(legend)
                guard abs(issued - year) <= 1, margin >= 50, tokens.contains("habilitado"),
                      zip(tokens, tokens.dropFirst()).contains(where: { $0 == "i" && $1 == amounts[0] }),
                      zip(tokens, tokens.dropFirst()).contains(where: { $0 == "correos" && $1 == amounts[1] })
                else { return nil }
            } else { return nil }
        }
        return picture.entry
    }

    // On a numeral or harvest design the plain stamp can win both broad
    // comparisons. Verify the arrangement of black ink on the actual front.
    private static func occupationInk(_ front: Data, posthorns: Bool) -> Bool {
        let side = 144
        guard let pixels = StampInk.thumbnail(front, side: side) else { return false }
        var ink = [Bool](repeating: false, count: side * side)
        var rows = [Int](repeating: 0, count: 8)
        var diagonal = [Int](repeating: 0, count: 6)
        var date = 0, lowerText = 0, corner = 0
        for y in 16..<128 {
            for x in 16..<128 {
                let i = (y * side + x) * 4
                let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
                guard max(r, g, b) < 100, max(r, g, b) - min(r, g, b) < 50 else { continue }
                ink[y * side + x] = true
                rows[(y - 16) / 14] += 1
                if (24..<120).contains(x), abs(x + y - 143) <= 18 {
                    diagonal[(x - 24) / 16] += 1
                } else if (35...62).contains(y), (50...93).contains(x) { date += 1 }
                else if (78...115).contains(y), (82...115).contains(x) { lowerText += 1 }
                else if y <= 50, x <= 43 { corner += 1 }
            }
        }
        let count = rows.reduce(0, +)
        if !posthorns {
            // Require the diagonal inscription and separate horizontal ink
            // for the date above and territory below. Avoid corner surcharges.
            return diagonal.allSatisfy { $0 >= 25 } && diagonal.reduce(0, +) * 2 >= count
                && date >= 40 && lowerText >= 70 && corner < 20
        }
        // The network repeats roughly three times across the stamp. Each
        // successive row is displaced by half a repeat. A band or cancel
        // cannot establish that pattern from a single strip across the middle.
        guard (800...3400).contains(count), rows.allSatisfy({ $0 * 16 >= count }) else { return false }
        func overlaps(_ dx: Int, _ dy: Int) -> Bool {
            var pairs = 0
            for y in max(16, 16 - dy)..<min(128, 128 - dy) {
                for x in 16..<(128 - dx) where ink[y * side + x] && ink[(y + dy) * side + x + dx] {
                    pairs += 1
                }
            }
            return pairs * 5 >= count
        }
        for pitch in 42...52 where (-2...2).contains(where: { overlaps(pitch, $0) }) {
            if (24...34).contains(where: { overlaps(pitch / 2, $0) }) { return true }
        }
        return false
    }

    private static func occupationPattern(_ scores: [Score], entries: [Entry], stamp: StampIdentification,
                                          front: Data, face: String, year: Int, evidence: Evidence,
                                          catalogFace: (String) -> String?) -> Decision? {
        let original = ScottConfidence.clean(stamp.scottNumber)
        guard stamp.stampCategory.lowercased() == "occupation", !original.isEmpty,
              (year == 1948 || year == 1919), evidence.observedEdge == .perforated,
              let listed = catalogFace(original), !listed.isEmpty, listed != face,
              !listed.contains("?"), !listed.contains(" on ") else { return nil }
        let posthorns = year == 1948
        let mark = StampCatalog.words(stamp.variety)
        let legend = StampCatalog.words(stamp.textOnStamp)
        let choices: [Entry]
        if posthorns {
            guard stamp.country.lowercased() == "germany", stamp.isBackOfBook == false,
                  original.allSatisfy(\.isNumber), face.hasSuffix("pf"), listed.hasSuffix("pf"),
                  printedPrice(face, legend: stamp.textOnStamp), clearMarking(stamp),
                  legend.isSuperset(of: ["deutsche", "post"]), !legend.contains("berlin"),
                  mark.isSuperset(of: ["posthorn", "overprint"]),
                  mark.isDisjoint(with: ["surcharge", "surcharged", "berlin"]),
                  StampCatalog.words(stamp.designSubject).contains("numeral"),
                  evidence.gauge == 14...14 else { return nil }
            choices = entries.filter { $0.year == year && $0.candidate.description.lowercased().contains("numeral issue")
                && $0.candidate.description.lowercased().contains("type \"b\"") }
        } else {
            guard Service.recognized(stamp) == .baranya, !Service.baranya.accepts(original),
                  printedPrice(face, legend: stamp.textOnStamp, year: year),
                  legend.contains("koztarsasag"), mark.contains("koztarsasag"),
                  mark.isDisjoint(with: ["surcharge", "surcharged", "red"]),
                  stamp.isUsed == false else { return nil }
            choices = entries.filter { $0.year == year && Service.baranya.accepts($0.candidate.number)
                && StampCatalog.words($0.variety).contains("koztarsasag") }
        }
        guard choices.count == 1, let chosen = choices.first,
              chosen.candidate.number.last?.isNumber == true, !chosen.reviewOnly,
              !chosen.incompletePrice, !chosen.edgeConflict,
              let score = scores.first(where: { $0.entry.key == chosen.key }),
              score.vision <= 175, score.lines <= 190,
              scores.allSatisfy({ $0.vision + 35 >= score.vision && $0.lines + 50 >= score.lines }),
              !evidence.incompatible(score.entry), evidence.agreesOnColor(score.entry),
              posthorns || evidence.agreesOnGauge(score.entry),
              occupationInk(front, posthorns: posthorns) else { return nil }
        // A reported band instead of the measured network is a disagreement.
        // Surface the network for review but never auto-select it in that case.
        let network = !mark.isDisjoint(with: ["netzaufdruck", "network"])
            && mark.isDisjoint(with: ["band", "bandaufdruck"])
        return Decision(entry: chosen, automatic: !posthorns || network)
    }

    static func resolve(_ pool: [Entry], front: Data, stamp: StampIdentification, face: String,
                        year: Int?, text: ScottMatch?, printedValue: Bool = false, conflictingOriginal: Bool = false,
                        search: Search? = nil,
                        catalogFace: (String) -> String?) -> ScottMatch? {
        guard let index = StampVisualIndex.bundled,
              let all = try? compare(pool, index: index, front: front, search: search), !all.isEmpty else { return text }
        // A repeated denomination can look like its unsurcharged base.
        // Do not discard an original number that the extra group supports.
        if let original = stamp.scottNumber?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")),
           let protected = pool.first(where: { $0.reviewOnly && $0.incompletePrice &&
               $0.candidate.number.caseInsensitiveCompare(original) == .orderedSame }),
           face.first?.isNumber == true, !face.contains(" on "), !face.contains("+") {
            let others = (text?.candidates ?? []).filter { $0.number != protected.candidate.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: nil,
                              candidates: [protected.candidate] + others.prefix(4))
        }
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
        let evidence = !scores.isEmpty && index.hasAppearance && hasReliableValue(face)
            ? Evidence(stamp: stamp, front: front, year: year) : nil
        if printedValue, let evidence, let family = perforationFamily(all, entries: pool, stamp: stamp, text: text,
            conflictingOriginal: conflictingOriginal, incompatible: evidence.incompatible) {
            return family
        }
        var result = scores.isEmpty ? text : resolveExact(entries, scores: scores, index: index,
            front: front, stamp: stamp, face: face, year: year, text: text, evidence: evidence, catalogFace: catalogFace)
        if let evidence, let year, text?.recommendedNumber == nil, result?.recommendedNumber == nil,
           result?.needsPerforationCheck != true, result?.needsVarietyCheck != true,
           result?.uncertainMarkingNumber == nil,
           let winner = occupationPattern(scores, entries: entries, stamp: stamp, front: front,
                                          face: face, year: year, evidence: evidence, catalogFace: catalogFace) {
            let item = winner.entry.candidate
            let others = (result?.candidates ?? []).filter { $0.number != item.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: winner.automatic ? item.number : nil,
                              candidates: [item] + others.prefix(4), visualNumber: item.number, isPhotoOverride: true)
        }
        // An exact picture of the simpler Baranya issue can still disagree
        // with the second inscription. Do not count that as independent support.
        if year == 1919, let number = result?.recommendedNumber ?? stamp.scottNumber,
           Service.baranya.accepts(number), Service.recognized(stamp) == .baranya,
           StampCatalog.words(stamp.variety).contains("koztarsasag"),
           StampCatalog.words(stamp.textOnStamp).contains("koztarsasag"),
           let selected = entries.first(where: { $0.candidate.number == number }),
           !StampCatalog.words(selected.variety).contains("koztarsasag") {
            result?.uncertainMarkingNumber = number
            return result
        }
        if face.contains(" on "), let search, let year, let evidence,
           result?.recommendedNumber == nil, result?.needsPerforationCheck != true,
           result?.needsVarietyCheck != true, result?.uncertainMarkingNumber == nil,
           let winner = transcribedSurcharge(search, stamp: stamp, face: face, scores: scores,
                                             entries: entries, year: year, evidence: evidence, catalogFace: catalogFace) {
            let item = winner.candidate
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item], visualNumber: item.number, isPhotoOverride: true)
        }
        if let result, let search, let year, let evidence,
           let variant = missingHyphen(result, search: search, scores: all, stamp: stamp, face: face,
                                       year: year, evidence: evidence) {
            return variant
        }
        if let evidence, let year, text?.recommendedNumber == nil, result?.recommendedNumber == nil,
           result?.needsPerforationCheck != true, result?.needsVarietyCheck != true,
           stamp.variety.localizedCaseInsensitiveContains("overprint") {
            let barred = result.flatMap {
                barredPrinting(scores, entries: entries, stamp: stamp, match: $0, face: face,
                               year: year, front: front, evidence: evidence)
            }
            if let winner = barred ?? diagonalInkChoice(scores, entries: entries, stamp: stamp, face: face,
                                                       year: year, front: front, evidence: evidence, catalogFace: catalogFace) {
                let item = winner.candidate
                let others = (result?.candidates ?? []).filter { $0.number != item.number }
                return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                                  candidates: [item] + others.prefix(4), visualNumber: item.number, isPhotoOverride: true)
            }
        }
        if let search, let year, let evidence,
           let winner = supportedMarking(search, entries: entries, scores: scores, stamp: stamp,
                                         face: face, year: year, result: result, evidence: evidence,
                                         index: index, front: front, catalogFace: catalogFace) {
            let item = winner.candidate
            let others = (result?.candidates ?? []).filter { $0.number != item.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item] + others.prefix(4), visualNumber: item.number)
        }
        if let result, let search, let year, let evidence,
           let winner = markedAlternative(result, search: search, scores: all, pool: pool, stamp: stamp,
                                          face: face, year: year, evidence: evidence, index: index,
                                          catalogFace: catalogFace) {
            let item = winner.candidate
            let others = result.candidates.filter { $0.number != item.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item] + others.prefix(4), visualNumber: item.number,
                              isPhotoOverride: true)
        }
        // A price-matched photo with contradictory physical evidence or a
        // weak text tie on the same design cannot confirm the surcharge.
        if face.contains(" on "), let evidence, let match = result,
           let number = match.recommendedNumber ?? stamp.scottNumber,
           let selected = scores.first(where: { $0.entry.candidate.number == number }),
           match.visualNumber == nil || match.visualNumber == number {
            let weakTie = match.visualNumber == nil && match.recommendedNumber != nil
                && scores.contains { other in
                    other.entry.key != selected.entry.key
                        && other.entry.candidate.description == selected.entry.candidate.description
                        && other.vision < selected.vision && other.lines < selected.lines
                }
            if weakTie || selected.entry.edgeConflict || evidence.incompatible(selected.entry) {
                result?.uncertainMarkingNumber = number
            }
        }
        if let search, let year, let evidence, result?.recommendedNumber == nil,
           let winner = corroboratedPhoto(search, pool: pool, scores: all, stamp: stamp, face: face,
                                          year: year, evidence: evidence, text: text, result: result,
                                          catalogFace: catalogFace) {
            let item = winner.candidate
            let others = (result?.candidates ?? []).filter { $0.number != item.number }
            return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: item.number,
                              candidates: [item] + others.prefix(4), visualNumber: item.number)
        }
        if let result, let search, let evidence, text?.recommendedNumber == nil,
           let confirmed = printedAlternative(result, search: search, scores: scores, pool: pool,
                                              stamp: stamp, face: face, evidence: evidence, catalogFace: catalogFace) {
            return confirmed
        }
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
                                     year: Int?, text: ScottMatch?, evidence: Evidence?,
                                     catalogFace: (String) -> String?) -> ScottMatch? {
        let initial = choose(scores, year: year, hasFace: !face.isEmpty, textNumber: text?.recommendedNumber)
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
        if eligible, selected == nil, let year, let evidence, !evidence.incompatible(decision.entry),
           supportedOverprint(decision, stamp: stamp, face: face, original: String(original), year: year,
                              text: text, front: front, entries: entries, scores: scores,
                              evidence: evidence, catalogFace: catalogFace) {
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

extension StampVisualMatcher {
    // Compare the two transcriptions to the catalog's overprint, never to
    // arbitrary text about the underlying stamp. Preserve order and numerals.
    private static func markTokens(_ text: String) -> [Substring] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isNumber && !$0.isLetter }
    }

    static func confirmsInscription(_ description: String, stamp: StampIdentification) -> Bool {
        let label = markTokens(description)
        guard let start = label.lastIndex(where: { $0 == "overprinted" || $0 == "ovpt" }) else { return false }
        let phrase = Array(label.suffix(from: start + 1))
        guard (3...10).contains(phrase.count), phrase.allSatisfy({ $0.count <= 32 }) else { return false }
        let legend = markTokens(stamp.textOnStamp)
        let mark = markTokens(stamp.variety)
        guard legend.count >= phrase.count, mark.count >= phrase.count else { return false }

        func agrees(_ observed: ArraySlice<Substring>) -> Bool {
            var changed = false
            var anchor = false
            for (word, read) in zip(phrase, observed) {
                if word == read {
                    if word.count >= 6 && word.allSatisfy(\.isLetter) { anchor = true }
                    continue
                }
                // One insertion, deletion or substitution in one longer word.
                // Never approximate a date, price, Roman numeral or short code.
                guard !changed, (5...32).contains(read.count), word.count >= 5, abs(word.count - read.count) <= 1,
                      word.allSatisfy(\.isLetter), read.allSatisfy(\.isLetter),
                      !word.allSatisfy({ "ivxlcdm".contains($0) }), !read.allSatisfy({ "ivxlcdm".contains($0) })
                else { return false }
                let shared = zip(word, read).prefix { $0 == $1 }.count
                let tail = max(word.count, read.count) - shared - 1
                guard word.suffix(tail) == read.suffix(tail) else { return false }
                changed = true
            }
            return anchor
        }

        for i in 0...(mark.count - phrase.count) {
            let observed = mark[i..<(i + phrase.count)]
            if agrees(observed), legend.indices.contains(where: { legend[$0...].starts(with: observed) }) {
                return true
            }
        }
        return false
    }

    // The currency sign can be attached only to the original value. Require
    // both exact decimal prices, including their order, in both readings.
    static func decimalPricePair(_ face: String, stamp: StampIdentification, issued: Int) -> Bool {
        let parts = face.components(separatedBy: " on ")
        guard parts.count == 2, parts[0] != parts[1],
              parts.allSatisfy({ $0.hasSuffix("s") }),
              stamp.textOnStamp.uppercased().contains("S/"),
              !StampCatalog.words(stamp.denomination).isDisjoint(with: ["sol", "soles"]) else { return false }
        func prices(_ text: String, allowDate: Bool) -> Bool {
            guard !text.contains(where: { "?%+$£€".contains($0) }) else { return false }
            var values = [String]()
            var dated = false
            for token in text.split(whereSeparator: \.isWhitespace) where token.contains(where: \.isNumber) {
                let field = token.uppercased()
                if allowDate, !dated, let split = field.lastIndex(of: "-"),
                   field[..<split].count >= 3, field[..<split].allSatisfy(\.isLetter),
                   field.suffix(from: field.index(after: split)).count == 4,
                   let year = Int(field.suffix(from: field.index(after: split))), year >= 1800, year < issued {
                    dated = true
                    continue
                }
                let hasSign = field.hasPrefix("S/")
                guard !allowDate || hasSign == (values.count == 1) else { return false }
                let digits = field.dropFirst(hasSign ? 2 : 0).split(
                    omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "," })
                guard digits.count == 2, digits[1].count == 2, !digits[0].isEmpty,
                      digits.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return false }
                let fraction = digits[1].last == "0" ? digits[1].dropLast() : digits[1]
                let decimal = fraction == "0" ? "" : "." + String(fraction)
                values.append(String(digits[0]) + decimal + "s")
            }
            return values == parts
        }
        return prices(stamp.textOnStamp, allowDate: true) && prices(stamp.variety, allowDate: false)
    }

    // Some old British issues spell out the surcharge and print only the
    // original price in digits. Never infer a missing base from a lone word.
    static func writtenPencePair(_ face: String, stamp: StampIdentification) -> Bool {
        let parts = face.components(separatedBy: " on ")
        let names = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        guard parts.count == 2, parts[0] != parts[1],
              let unit = parts[0].last, unit == "d" || unit == "p", parts[1].last == unit,
              let newPrice = Int(parts[0].dropLast()), let base = Int(parts[1].dropLast()),
              (1...12).contains(newPrice), (1...12).contains(base) else { return false }
        func amounts(_ text: String) -> [Int] {
            guard !text.contains(where: { "?+%£$".contains($0) }) else { return [] }
            let tokens = markTokens(text)
            var result = [Int]()
            for (i, token) in tokens.enumerated() {
                if let n = names.firstIndex(of: String(token)).map({ $0 + 1 }) ?? Int(token) {
                    guard i + 1 < tokens.count, tokens[i + 1] == (n == 1 ? "penny" : "pence") else { return [] }
                    result.append(n)
                } else if token.last == "d", let n = Int(token.dropLast()) {
                    result.append(n)
                } else if token.contains(where: \.isNumber) ||
                            ["half", "halfpenny", "quarter", "shilling", "shillings", "pound", "pounds"].contains(token) {
                    return []
                }
            }
            return result
        }
        let legend = amounts(stamp.textOnStamp)
        return (legend == [newPrice] || legend == [base, newPrice]) && amounts(stamp.variety) == [newPrice, base]
    }

    // A circa date is useful only as a sanity check, never as an exact issue date.
    private static func approximateYear(_ text: String) -> Int? {
        let fields = markTokens(text)
        guard fields.count == 2, ["c", "ca", "circa"].contains(fields[0]), fields[1].count == 4 else { return nil }
        return Int(fields[1])
    }

    // A dated HABILITADA marking can share almost all of its artwork with
    // the unsurcharged design. Require blue or green ink inside the frame,
    // away from the original inscription and the perforations.
    private static func hasInteriorInk(_ data: Data, blue: Bool) -> Bool {
        let side = 160
        guard let rgba = StampInk.thumbnail(data, side: side) else { return false }
        var cells = [Int](repeating: 0, count: 36)
        for y in 32..<128 {
            for x in 32..<128 {
                let offset = (side * y + x) * 4
                let r = Int(rgba[offset]), g = Int(rgba[offset + 1]), b = Int(rgba[offset + 2])
                let marked = blue ? b - r >= 52 && b - g >= 25 && g < 150
                                  : g - max(b, r) >= 15 && g - r >= 23 && g < 200
                if marked { cells[(y / 16 - 2) * 6 + x / 16 - 2] += 1 }
            }
        }
        // Scattered noise and a solid area of the base color are inconclusive.
        return (180...1400).contains(cells.reduce(0, +)) && (6...20).contains(cells.filter { $0 >= 7 }.count)
    }

    // Match the new and original prices in the lettering independently of
    // the denomination field. An airmail surcharge can have other listings
    // at the new price alone. Keep them as rivals even without photographs.
    private static func spanishAirSurcharge(_ best: Score, search: Search, pool: [Entry], scores: [Score],
                                            stamp: StampIdentification, face: String, listed: String?,
                                            evidence: Evidence, catalogFace: (String) -> String?) -> Bool {
        let entry = best.entry
        let prices = face.components(separatedBy: " on ")
        guard prices.count == 2, prices[0] != prices[1],
              let listed, listed != prices[0], !listed.contains(" on "),
              let issued = entry.year, let year = evidence.year, abs(year - issued) <= 3,
              best.vision <= 150, best.lines <= 130,
              pool.allSatisfy({ other in
                  other.key == entry.key || (other.incompletePrice && !other.reviewOnly &&
                      scores.contains { $0.entry.key == other.key &&
                          $0.vision >= best.vision + 20 && $0.lines >= best.lines + 30 })
              }),
              !StampCatalog.words(stamp.variety).isDisjoint(with: ["surcharge", "surcharged"]),
              let first = search.hits.first, first.key == entry.key || first.distance >= 140 else { return false }
        let printed = StampCatalog.words(stamp.textOnStamp)
        let description = entry.candidate.description
        let tokens = markTokens(stamp.textOnStamp)
        let digits = tokens.filter { $0.contains(where: \.isNumber) }
        guard printed.contains("aereo"), !printed.isDisjoint(with: StampCatalog.words(stamp.country)) else { return false }

        if prices.allSatisfy({ $0.hasSuffix("c") && Int($0.dropLast()).map { $0 > 0 } == true }) {
            // The new price and year are printed together. CT or CTS labels
            // the original value, which can precede or follow the new one.
            let old = prices[1].dropLast()
            guard year == issued, best.lines <= 115,
                  description.lowercased().hasPrefix("surcharge on "),
                  let base = description.split(separator: " ").last, Service.airPost.acceptsBase(String(base)),
                  catalogFace(String(base)) == prices[1],
                  let i = tokens.firstIndex(of: "habilitada"),
                  tokens.dropFirst(i + 1).starts(with: [Substring(prices[0]), Substring(String(issued))]),
                  digits.count == 3, zip(tokens, tokens.dropFirst()).contains(where: {
                      $0 == old && ($1 == "ct" || $1 == "cts")
                  }) else { return false }
            let blue = entry.color.lowercased().hasSuffix("(bl)")
            guard blue || entry.color.lowercased().hasSuffix("(g)"),
                  StampCatalog.colors(stamp.color + " " + stamp.variety).contains(blue ? "blue" : "green")
            else { return false }
            return hasInteriorInk(search.front, blue: blue)
        }

        // The raised centavos can be transcribed as separate digits, e.g.
        // 5 60 PESOS. Accept only the exact printed value following AEREO.
        let subject = StampCatalog.words(description).intersection(printed)
        guard prices.allSatisfy({ $0.hasSuffix("p") }), first.key == entry.key,
              stamp.textOnStamp.range(of: #"[0-9]\s*[^0-9\s.,]\s*[0-9]"#, options: .regularExpression) == nil,
              search.hits.dropFirst().first.map({ $0.distance >= first.distance + 20 }) == true,
              evidence.agreesOnSpacing(entry), evidence.agreesOnGauge(entry),
              subject.intersection(StampCatalog.words(stamp.designSubject)).count >= 2,
              entry.variety.lowercased().contains("surch"),
              !StampCatalog.colors(entry.color).isDisjoint(with: StampCatalog.colors(stamp.color)),
              let i = tokens.firstIndex(of: "aereo"), i >= 2,
              let j = tokens.firstIndex(of: "pesos"), j > 0, j < i,
              tokens[j - 1] == prices[1].dropLast(), prices[1].dropLast().allSatisfy(\.isNumber),
              let end = tokens.dropFirst(i + 1).firstIndex(of: "pesos") else { return false }
        let amount = tokens[(i + 1)..<end]
        guard (1...2).contains(amount.count), digits.count == amount.count + 1,
              amount.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              amount.count == 1 || amount.last?.count == 2 else { return false }
        return StampCatalog.denomination(amount.joined(separator: ".") + " pesos",
                                         issuer: stamp.country, oldPence: false) == prices[0]
    }

    // A surcharge can be much newer than its artwork. Use an exact two-price
    // catalog entry, even without a reliable issue year, only if it stands
    // alone including unpictured listings for the same service.
    private static func independentlyPriced(_ best: Score, search: Search, stamp: StampIdentification,
                                            face: String, listed: String?, evidence: Evidence) -> Bool {
        let target = best.entry
        let prices = face.components(separatedBy: " on ")
        let legend = StampCatalog.words(stamp.textOnStamp)
        let mark = StampCatalog.words(stamp.variety)
        let subject = StampCatalog.words(stamp.designSubject)
        let design = StampCatalog.words(target.candidate.description)
        guard prices.count == 2, !mark.isDisjoint(with: ["surcharge", "surcharged"]),
              let first = search.hits.first,
              !StampCatalog.colors(target.color).subtracting(["light", "dark", "bright", "brt", "pale", "deep"])
                .isDisjoint(with: StampCatalog.colors(stamp.color)),
              !subject.isDisjoint(with: design) else { return false }
        if let listed, listed.components(separatedBy: " on ").contains(where: prices.contains) { return false }

        if Service.recognized(stamp) == .airPost {
            guard let issued = target.year, let year = evidence.year ?? approximateYear(stamp.year),
                  abs(issued - year) <= 10,
                  first.key == target.key, search.hits.dropFirst().first.map({ $0.distance - first.distance >= 20 }) == true,
                  best.lines <= 90, best.vision <= 140, listed != nil, design.contains("surcharged"),
                  legend.contains("aereo"), !legend.isDisjoint(with: StampCatalog.words(stamp.country)),
                  subject.intersection(design).contains(where: { $0.count >= 5 }),
                  mark.contains("red"), !mark.contains("black") else { return false }
            return decimalPricePair(face, stamp: stamp, issued: issued)
        }
        guard target.year == nil, evidence.agreesOnGauge(target), !design.isEmpty, design.isSubset(of: subject),
              search.hits.prefix(2).contains(where: { $0.key == target.key && $0.distance <= first.distance + 10 }),
              best.lines <= 140, best.vision <= 160, mark.contains("black"),
              StampCatalog.words(target.variety).contains("ovpt") else { return false }
        return writtenPencePair(face, stamp: stamp)
    }

    // A two-year validity overprint can share its artwork with a different
    // perforation. Require the dates and amount in the inscription plus an
    // independent measurement of both edges. Present the rival for checking.
    private static func validityPrinting(_ best: Score, pool: [Entry], stamp: StampIdentification,
                                         face: String, year: Int, evidence: Evidence) -> Entry? {
        let item = best.entry.candidate
        let legend = markTokens(stamp.textOnStamp)
        let mark = markTokens(stamp.variety)
        let amount = face.dropLast()
        let design = StampCatalog.words(item.description)
        let years = [String(format: "%02d", year % 100), String(format: "%02d", (year + 1) % 100)]
        guard face.last == "a", !amount.isEmpty, amount.allSatisfy(\.isNumber),
              legend.contains("aur"), mark.contains("black"), legend.contains("gildi"), mark.contains("gildi"),
              permitsDarkSurcharge(stamp.variety),
              mark.filter({ $0.contains(where: \.isNumber) }).map(String.init) == years,
              best.lines <= 105, evidence.agreesOnSpacing(best.entry),
              let gauge = StampCatalog.gauge(item.perforation),
              let ink = StampInk.family(best.entry.color), best.entry.appearance.ink == ink,
              StampCatalog.colors(best.entry.color).isSubset(of: StampCatalog.colors(stamp.color)),
              StampCatalog.words(stamp.designSubject).contains(where: { word in
                  design.contains(word) || design.contains(word + "s")
              })
        else { return nil }
        let digits = legend.filter { $0.contains(where: \.isNumber) }
        guard (1...2).contains(digits.filter({ $0 == amount }).count),
              digits.filter({ $0 != amount }).map(String.init) == years else { return nil }
        let family = pool.filter {
            $0.year == year && $0.candidate.description == item.description && $0.candidate.number.allSatisfy(\.isNumber)
                && $0.color.lowercased() == best.entry.color.lowercased() && $0.candidate.denomination == item.denomination
        }
        guard family.count == 2, let other = family.first(where: { $0.key != best.entry.key }),
              let otherGauge = StampCatalog.gauge(other.candidate.perforation),
              !gauge.overlaps(otherGauge), !evidence.agreesOnGauge(other) else { return nil }
        return other
    }

    // Only reconsider a photo already selected by the local resolver. Do not
    // count that selection as independent text support for High confidence.
    private static func printedAlternative(_ match: ScottMatch, search: Search, scores: [Score], pool: [Entry],
                                           stamp: StampIdentification, face: String, evidence: Evidence,
                                           catalogFace: (String) -> String?) -> ScottMatch? {
        let original = ScottConfidence.clean(stamp.scottNumber)
        guard match.recommendedNumber == nil, !match.needsPerforationCheck, !match.needsVarietyCheck,
              let number = match.visualNumber, !number.isEmpty, !original.isEmpty, number != original,
              let best = scores.first(where: { $0.entry.candidate.number == number }),
              !best.entry.reviewOnly, !best.entry.incompletePrice, !best.entry.edgeConflict,
              best.vision <= 165, best.lines <= 140, !evidence.incompatible(best.entry),
              evidence.observedEdge == .perforated, !face.contains("+"), clearMarking(stamp),
              stamp.variety.count <= 300, stamp.textOnStamp.count <= 500,
              let observed = evidence.gauge, let gauge = StampCatalog.gauge(best.entry.candidate.perforation),
              observed.lowerBound <= gauge.upperBound + 0.5, gauge.lowerBound <= observed.upperBound + 0.5,
              StampCatalog.words(stamp.variety + " " + stamp.textOnStamp).isDisjoint(with:
                ["likely", "probable", "partial", "unknown", "unreadable", "obscured", "diagonal"]),
              StampCatalog.words(best.entry.candidate.description + " " + best.entry.variety).isDisjoint(with:
                ["double", "inverted", "omitted", "error", "reprint", "specimen", "pair"]) else { return nil }
        let air = Service.recognized(stamp) == .airPost
        if air {
            guard Service.airPost.acceptsBase(number), Service.airPost.acceptsBase(original) else { return nil }
        } else {
            guard stamp.isBackOfBook == false, stamp.stampCategory.lowercased() == "general issues",
                  number.allSatisfy(\.isNumber), original.allSatisfy(\.isNumber) else { return nil }
        }
        let listed = catalogFace(original)
        guard catalogFace(number) == face, listed?.isEmpty != true,
              listed?.contains(where: { "?+".contains($0) }) != true else { return nil }
        let item = best.entry.candidate
        var others = match.candidates.filter { $0.number != number }
        var checkGauge = false
        if face.contains(" on ") {
            let confirmed = pool.count == 1 && independentlyPriced(best, search: search, stamp: stamp,
                face: face, listed: listed, evidence: evidence)
            guard confirmed || (air && spanishAirSurcharge(best, search: search, pool: pool, scores: scores,
                stamp: stamp, face: face, listed: listed, evidence: evidence, catalogFace: catalogFace)) else { return nil }
        } else {
            guard let year = evidence.year, best.entry.year == year, listed != nil,
                  let first = search.hits.first, first.key == best.entry.key,
                  search.hits.dropFirst().first.map({ $0.distance >= first.distance + 20 }) == true,
                  best.lines <= 105, stamp.variety.localizedCaseInsensitiveContains("overprint"),
                  item.description.localizedCaseInsensitiveContains("overprint") else { return nil }
            if !air, let other = validityPrinting(best, pool: pool, stamp: stamp, face: face, year: year, evidence: evidence) {
                guard original != other.candidate.number, let rival = scores.first(where: { $0.entry.key == other.key }),
                      rival.lines >= best.lines + 20, !evidence.agreesOnSpacing(rival.entry),
                      !pool.contains(where: { $0.candidate.number == original &&
                        $0.candidate.description.localizedCaseInsensitiveContains("overprint") }) else { return nil }
                checkGauge = true
                others = [other.candidate]
            } else {
                guard evidence.agreesOnGauge(best.entry),
                      confirmsInscription(item.description, stamp: stamp),
                      !pool.contains(where: { $0.key != best.entry.key &&
                        confirmsInscription($0.candidate.description, stamp: stamp) }) else { return nil }
                let legend = markTokens(stamp.textOnStamp)
                let amount = face.prefix(while: \.isNumber)
                let numerals = legend.filter { $0.contains(where: \.isNumber) }
                // Resolve the adjacent unit with the same issuer-specific
                // aliases used for the price lookup. Never fuzzy-match it.
                guard !amount.isEmpty, amount.count < face.count,
                      zip(legend, legend.dropFirst()).contains(where: { value, unit in
                          value == amount && unit.allSatisfy(\.isLetter)
                            && StampCatalog.denomination("\(value) \(unit)", issuer: stamp.country,
                                                         oldPence: face.hasSuffix("d")) == face
                      }) else { return nil }
                if air {
                    guard listed != face, numerals == [amount], legend.contains("aereo"),
                          !StampCatalog.words(item.description).isDisjoint(with: StampCatalog.words(stamp.designSubject))
                    else { return nil }
                } else {
                    // The underlying stamp may have exactly this price. Require
                    // a printed issue year, the same date in the mark and both
                    // measured edges. Preserve a competing same-year number.
                    guard evidence.agreesOnSpacing(best.entry),
                          numerals.last == amount, numerals.contains(Substring(String(year))),
                          markTokens(stamp.variety).filter({ $0.contains(where: \.isNumber) }) == Array(numerals.dropLast()),
                          !pool.contains(where: { $0.candidate.number == original && $0.year == year })
                    else { return nil }
                }
            }
        }
        return ScottMatch(originalNumber: stamp.scottNumber, recommendedNumber: number,
                          candidates: [item] + others.prefix(4), visualNumber: number,
                          isPhotoOverride: true, needsPerforationCheck: checkGauge)
    }
}
