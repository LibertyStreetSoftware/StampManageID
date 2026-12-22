import Foundation

func localizedTopicName(_ topic: String) -> String {
    let canonicalName = topic.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !canonicalName.isEmpty else { return "" }

    return Bundle.main.localizedString(
        forKey: canonicalName,
        value: canonicalName,
        table: "Topics"
    )
}

struct StampFieldRow: Identifiable, Hashable {
    var id: String { label }
    let label: String
    let value: String
    var confidence: ScottConfidence? = nil
    var rarity: Int? = nil
}

/// Evidence for the number currently on screen, including after a collector
/// chooses a different candidate. This does not change the catalog decision.
struct ScottConfidence: Hashable {
    enum Level { case high, moderate, low }
    enum Reason: Hashable {
        case photoAndCatalog, photoOnly, catalogOnly, possible
        case checkPerforations, checkPrinting, similarIssue(String)
        case differentPhoto(String), differentRecommendation(String), valueConflict, uncertainMarking, insufficient
    }

    let number: String
    let reason: Reason
    let listing: ScottMatch.Candidate?

    var level: Level {
        switch reason {
        case .photoAndCatalog: return .high
        case .photoOnly, .catalogOnly, .possible, .checkPerforations, .checkPrinting, .similarIssue: return .moderate
        case .differentPhoto, .differentRecommendation, .valueConflict, .uncertainMarking, .insufficient: return .low
        }
    }

    // Preserve prefixes, suffixes and their case. A base design and a
    // specific printing can share an image while having different numbers.
    static func clean(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "#?")))
    }

    init?(number raw: String?, match: ScottMatch?) {
        number = Self.clean(raw)
        guard !number.isEmpty else { return nil }
        let selected = number
        listing = match?.candidates.first { Self.clean($0.number) == selected }
        guard let match else {
            reason = .insufficient
            return
        }
        let photo = Self.clean(match.visualNumber)
        let recommendation = Self.clean(match.recommendedNumber)
        // The conflict belongs to the original estimate, even if the
        // catalog has since supplied a replacement with the right value.
        if match.hasDenominationConflict && number == Self.clean(match.originalNumber) {
            reason = .valueConflict
        } else if listing != nil && match.needsPerforationCheck {
            reason = .checkPerforations
        } else if listing != nil && match.needsVarietyCheck {
            reason = .checkPrinting
        } else if !photo.isEmpty && photo != number {
            reason = .differentPhoto(photo)
        } else if !recommendation.isEmpty && recommendation != number {
            reason = .differentRecommendation(recommendation)
        } else if number == match.uncertainMarkingNumber {
            reason = .uncertainMarking
        } else if let listing {
            if let twin = match.candidates.first(where: { Self.similar($0, to: listing) }) {
                reason = .similarIssue(twin.number)
            } else if photo == number && recommendation == number && !match.isPhotoOverride {
                reason = .photoAndCatalog
            } else if photo == number {
                reason = .photoOnly
            } else if recommendation == number {
                reason = .catalogOnly
            } else {
                reason = .possible
            }
        } else {
            reason = .insufficient
        }
    }

    private static func similar(_ other: ScottMatch.Candidate, to listing: ScottMatch.Candidate) -> Bool {
        guard !other.number.isEmpty, other.number != listing.number else { return false }
        if !listing.description.isEmpty, !listing.denomination.isEmpty,
           other.description == listing.description, other.denomination == listing.denomination { return true }
        // Preserve letter prefixes such as C or 2LJ. Only a trailing letter
        // after the numeric part can represent a printing of the same issue.
        func base(_ code: String) -> Substring {
            guard let lastDigit = code.lastIndex(where: \.isNumber),
                  code[code.index(after: lastDigit)...].allSatisfy(\.isLetter) else { return code[...] }
            return code[...lastDigit]
        }
        return base(other.number) == base(listing.number)
    }
}

extension ScottMatch {
    /// Keep the original selectable even on a value conflict, but never
    /// duplicate a catalog row just because the estimate included "#" or "?".
    var separateOriginalNumber: String? {
        let number = ScottConfidence.clean(originalNumber)
        guard !number.isEmpty, !candidates.contains(where: { ScottConfidence.clean($0.number) == number })
        else { return nil }
        return number
    }

    /// Only replace a low estimate with a unique, stronger alternative.
    /// Don't feed this preference back into the evidence for a rating.
    var strongerCandidate: Candidate? {
        guard recommendedNumber == nil, !needsVarietyCheck, !needsPerforationCheck,
              uncertainMarkingNumber == nil,
              ScottConfidence(number: originalNumber, match: self)?.level == .low else { return nil }

        // Without a catalog recommendation a candidate can be at most moderate.
        let better = candidates.filter { ScottConfidence(number: $0.number, match: self)?.level == .moderate }
        return better.count == 1 ? better[0] : nil
    }
}

extension HingeCondition {
    var localizedTitle: String {
        switch self {
        case .neverHinged: return String(localized: "Never Hinged")
        case .lightlyHinged: return String(localized: "Lightly Hinged")
        case .partiallyHinged: return String(localized: "Partially Hinged")
        case .hinged: return String(localized: "Hinged")
        case .heavilyHinged: return String(localized: "Heavily Hinged")
        case .hingeRemnant: return String(localized: "Hinge Remnant")
        case .disturbedGum: return String(localized: "Disturbed Gum")
        case .partialGum: return String(localized: "Partial Gum")
        case .noGum: return String(localized: "No Gum")
        case .unclear: return String(localized: "Inconclusive")
        }
    }
}

extension StampIdentification {
    func localizedValue(for field: String, fallback: String) -> String {
        let languageCode = Locale.autoupdatingCurrent.language.languageCode?.identifier ?? "en"
        guard languageCode != "en" else { return fallback }
        return localizations[languageCode]?[field].flatMap { $0.isEmpty ? nil : $0 } ?? fallback
    }

    var displayCountry: String { localizedValue(for: "country", fallback: country) }

    var displayTitle: String {
        let localizedShortDescription = localizedValue(for: "short_desc", fallback: shortDesc)
        if !localizedShortDescription.isEmpty { return localizedShortDescription }
        return [year, displayCountry, localizedValue(for: "design_subject", fallback: designSubject)]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var displayCategory: String {
        if stampCategory.isEmpty {
            return localizedValue(for: "category", fallback: category)
        }
        return localizedValue(for: "stamp_category", fallback: stampCategory)
    }

    var canonicalDisplayCategory: String { stampCategory.isEmpty ? category : stampCategory }

    var subtitle: String {
        [displayCountry, displayCategory, localizedValue(for: "denomination", fallback: denomination)]
            .filter { !$0.isEmpty }
            .joined(separator: " - ")
    }

    var topics: [String] {
        [topic1, topic2, topic3].filter { !$0.isEmpty }
    }

    var localizedTopics: [String] {
        topics.map(localizedTopicName)
    }

    var fieldRows: [StampFieldRow] {
        [
            StampFieldRow(label: "Country", value: displayCountry),
            StampFieldRow(label: "Scott # (Est.)", value: ScottConfidence.clean(scottNumber),
                          confidence: ScottConfidence(number: scottNumber, match: scottMatch)),
            StampFieldRow(label: "Michel #", value: michelNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
            StampFieldRow(label: "Gibbons #", value: gibbonsNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
            StampFieldRow(label: "Stamp Category", value: localizedValue(for: "stamp_category", fallback: stampCategory)),
            StampFieldRow(label: "Category", value: localizedValue(for: "category", fallback: category)),
            StampFieldRow(label: "Denomination", value: localizedValue(for: "denomination", fallback: denomination)),
            StampFieldRow(label: "Year", value: year),
            StampFieldRow(label: "Color", value: localizedValue(for: "color", fallback: color)),
            StampFieldRow(label: "Designers", value: localizedValue(for: "designers", fallback: designers)),
            StampFieldRow(label: "Stamp Size", value: stampSizeMM),
            StampFieldRow(label: "Gum Type", value: localizedValue(for: "gum_type", fallback: gumType)),
            StampFieldRow(label: "Hinge & Gum", value: manualHingeCondition.isEmpty
                          ? hingeCondition?.localizedTitle ?? "" : manualHingeCondition),
            StampFieldRow(label: "Design Subject", value: localizedValue(for: "design_subject", fallback: designSubject)),
            StampFieldRow(label: "Format", value: localizedValue(for: "format", fallback: format)),
            StampFieldRow(label: "Perforation", value: perforation),
            StampFieldRow(label: "Watermark", value: watermark),
            StampFieldRow(label: "Printing Method", value: localizedValue(for: "printing_method", fallback: printingMethod)),
            StampFieldRow(label: "Used", value: isUsed ? String(localized: "Yes") : String(localized: "No")),
            StampFieldRow(label: "Cancel Type", value: localizedValue(for: "cancel_type", fallback: cancelType)),
            StampFieldRow(label: "Centering", value: localizedValue(for: "centering", fallback: centering)),
            StampFieldRow(label: "Faults", value: localizedValue(for: "faults", fallback: faults)),
            StampFieldRow(label: "Grading Service", value: gradingService),
            StampFieldRow(label: "Certification #", value: certificationNumber),
            StampFieldRow(label: "Condition Notes", value: localizedValue(for: "condition_comments", fallback: conditionComments)),
            StampFieldRow(label: "Plate Number", value: plateNumber),
            StampFieldRow(label: "Variety", value: localizedValue(for: "variety", fallback: variety)),
            StampFieldRow(label: "Text on Stamp", value: textOnStamp),
            StampFieldRow(label: "Asking Price", value: askingPrice),
            StampFieldRow(label: "Estimated Value", value: CurrencyValueService.localizedEstimatedValue(estimatedValue)),
            StampFieldRow(label: "Short Description", value: localizedValue(for: "short_desc", fallback: shortDesc)),
            StampFieldRow(label: "Rarity", value: rarity == 0 ? "" : String(localized: "\(rarity)/10"),
                          rarity: rarity),
            StampFieldRow(label: "Historical Notes", value: localizedValue(for: "historical_notes", fallback: historicalNotes)),
            StampFieldRow(label: "Interesting Facts", value: localizedValue(for: "interesting_facts", fallback: interestingFacts)),
            StampFieldRow(label: "Personal Notes", value: personalNotes),
            StampFieldRow(label: "Condition", value: localizedValue(for: "condition", fallback: condition)),
            StampFieldRow(label: "Postal Stationery", value: isPostalStationery ? String(localized: "Yes") : String(localized: "No")),
            StampFieldRow(label: "Issuer Type", value: localizedValue(for: "issuer_type", fallback: issuerType))
        ].filter { !$0.value.isEmpty }
    }
}
