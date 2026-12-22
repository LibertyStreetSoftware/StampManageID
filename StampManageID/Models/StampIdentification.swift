import Foundation

struct ScottMatch: Hashable {
    struct Candidate: Hashable, Identifiable {
        let number: String
        let description: String
        let year: String
        let denomination: String
        let perforation: String
        var id: String { number }
    }

    let originalNumber: String?
    let recommendedNumber: String?
    let candidates: [Candidate]
    // The photo may support a review candidate without changing the selected number.
    var visualNumber: String? = nil
    // A correction driven by the image is not an independent second vote.
    var isPhotoOverride = false
    var needsPerforationCheck = false
    var hasDenominationConflict = false
    var needsVarietyCheck = false
    // Bind a warning to the assessed listing, even after a manual edit.
    var uncertainMarkingNumber: String?
}

/// Condition of this copy's reverse, independent of the issue's adhesive type.
enum HingeCondition: String, CaseIterable, Codable {
    case neverHinged = "Never Hinged"
    case lightlyHinged = "Lightly Hinged"
    case partiallyHinged = "Partially Hinged"
    case hinged = "Hinged"
    case heavilyHinged = "Heavily Hinged"
    case hingeRemnant = "Hinge Remnant"
    case disturbedGum = "Disturbed Gum"
    case partialGum = "Partial Gum"
    case noGum = "No Gum"
    case unclear = "Inconclusive"

    init(assessment: ReverseEvidence.Observation?) {
        guard let value = assessment?.confirmed?.trimmingCharacters(in: .whitespacesAndNewlines),
              let match = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(value) == .orderedSame })
        else {
            self = .unclear
            return
        }
        self = match
    }
}

/// Observations from a particular scan, separate from inferred catalog attributes.
struct ReverseEvidence: Decodable, Hashable {
    struct Observation: Decodable, Hashable {
        let value: String
        let confidence: String

        var confirmed: String? {
            guard confidence.lowercased() == "high", !value.isEmpty, value.count <= 80,
                  !value.contains("?") else { return nil }
            return value
        }
    }

    let watermark: Observation?
    let grill: Observation?
    let paper: Observation?
    let printing: Observation?
    let hasConditionIssue: Bool?
    let hingeCondition: Observation?

    private enum CodingKeys: String, CodingKey {
        case watermark, grill, paper, printing
        case hasConditionIssue = "has_condition_issue"
        case hingeCondition = "hinge_condition"
    }
}

struct StampIdentification: Codable, Identifiable, Hashable {
    var id = UUID()
    // Suggestions are transient. Only the selected number belongs in the saved record.
    var scottMatch: ScottMatch?
    // Keep scan evidence out of saved records. A collector can replace a back photo later.
    var reverseEvidence: ReverseEvidence?
    private enum ScanKeys: String, CodingKey {
        case reverseEvidence = "reverse_evidence"
    }
    var isPostalStationery: Bool
    var isBackOfBook: Bool?
    var category: String
    var stampCategory: String
    var country: String
    var issuerType: String
    var scottNumber: String?
    var michelNumber: String?
    var gibbonsNumber: String?
    var denomination: String
    var year: String
    var color: String
    var designSubject: String
    var format: String
    var perforation: String
    var watermark: String
    var printingMethod: String
    var isUsed: Bool
    var cancelType: String
    var centering: String
    var faults: String
    var gradingService: String
    var certificationNumber: String
    var conditionComments: String
    var plateNumber: String
    var variety: String
    var textOnStamp: String
    var askingPrice: String
    var estimatedValue: String
    var shortDesc: String
    var rarity: Int
    var historicalNotes: String
    var interestingFacts: String
    var condition: String
    var designers: String
    var stampSizeMM: String
    var gumType: String
    var hingeCondition: HingeCondition?
    // A collector's description is independent of any back-photo assessment.
    var manualHingeCondition: String
    var topic1: String
    var topic2: String
    var topic3: String
    var personalNotes: String
    var localizations: [String: [String: String]]

    enum CodingKeys: String, CodingKey {
        case isPostalStationery = "is_postal_stationery"
        case isBackOfBook = "is_back_of_book"
        case category
        case stampCategory = "stamp_category"
        case country
        case issuerType = "issuer_type"
        case scottNumber = "scott_number"
        case michelNumber = "michel_number"
        case gibbonsNumber = "gibbons_number"
        case denomination
        case year
        case color
        case designSubject = "design_subject"
        case format
        case perforation
        case watermark
        case printingMethod = "printing_method"
        case isUsed = "is_used"
        case cancelType = "cancel_type"
        case centering
        case faults
        case gradingService = "grading_service"
        case certificationNumber = "certification_number"
        case conditionComments = "condition_comments"
        case plateNumber = "plate_number"
        case variety
        case textOnStamp = "text_on_stamp"
        case askingPrice = "asking_price"
        case estimatedValue = "estimated_value"
        case shortDesc = "short_desc"
        case rarity
        case historicalNotes = "historical_notes"
        case interestingFacts = "interesting_facts"
        case condition
        case designers
        case stampSizeMM = "stamp_size_mm"
        case gumType = "gum_type"
        case hingeCondition = "hinge_condition"
        case manualHingeCondition = "manual_hinge_condition"
        case topic1
        case topic2
        case topic3
        case personalNotes = "personal_notes"
        case localizations
    }

    init(
        isPostalStationery: Bool = false,
        isBackOfBook: Bool? = nil,
        category: String = "",
        stampCategory: String = "",
        country: String = "",
        issuerType: String = "",
        scottNumber: String? = nil,
        michelNumber: String? = nil,
        gibbonsNumber: String? = nil,
        denomination: String = "",
        year: String = "",
        color: String = "",
        designSubject: String = "",
        format: String = "",
        perforation: String = "",
        watermark: String = "",
        printingMethod: String = "",
        isUsed: Bool = false,
        cancelType: String = "",
        centering: String = "",
        faults: String = "",
        gradingService: String = "",
        certificationNumber: String = "",
        conditionComments: String = "",
        plateNumber: String = "",
        variety: String = "",
        textOnStamp: String = "",
        askingPrice: String = "",
        estimatedValue: String = "",
        shortDesc: String = "",
        rarity: Int = 0,
        historicalNotes: String = "",
        interestingFacts: String = "",
        condition: String = "",
        designers: String = "",
        stampSizeMM: String = "",
        gumType: String = "",
        hingeCondition: HingeCondition? = nil,
        manualHingeCondition: String = "",
        topic1: String = "",
        topic2: String = "",
        topic3: String = "",
        personalNotes: String = "",
        localizations: [String: [String: String]] = [:]
    ) {
        self.isPostalStationery = isPostalStationery
        self.isBackOfBook = isBackOfBook
        self.category = category
        self.stampCategory = stampCategory
        self.country = country
        self.issuerType = issuerType
        self.scottNumber = scottNumber
        self.michelNumber = michelNumber
        self.gibbonsNumber = gibbonsNumber
        self.denomination = denomination
        self.year = year
        self.color = color
        self.designSubject = designSubject
        self.format = format
        self.perforation = perforation
        self.watermark = watermark
        self.printingMethod = printingMethod
        self.isUsed = isUsed
        self.cancelType = cancelType
        self.centering = centering
        self.faults = faults
        self.gradingService = gradingService
        self.certificationNumber = certificationNumber
        self.conditionComments = conditionComments
        self.plateNumber = plateNumber
        self.variety = variety
        self.textOnStamp = textOnStamp
        self.askingPrice = askingPrice
        self.estimatedValue = estimatedValue
        self.shortDesc = shortDesc
        self.rarity = rarity
        self.historicalNotes = historicalNotes
        self.interestingFacts = interestingFacts
        self.condition = condition
        self.designers = designers
        self.stampSizeMM = stampSizeMM
        self.gumType = gumType
        self.hingeCondition = hingeCondition
        self.manualHingeCondition = manualHingeCondition
        self.topic1 = topic1
        self.topic2 = topic2
        self.topic3 = topic3
        self.personalNotes = personalNotes
        self.localizations = localizations
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        reverseEvidence = try? decoder.container(keyedBy: ScanKeys.self)
            .decode(ReverseEvidence.self, forKey: .reverseEvidence)
        isPostalStationery = try values.decodeFallbackBool(forKey: .isPostalStationery)
        isBackOfBook = values.decodeOptionalFallbackBool(forKey: .isBackOfBook)
        category = try values.decodeFallbackString(forKey: .category)
        stampCategory = try values.decodeFallbackString(forKey: .stampCategory)
        country = try values.decodeFallbackString(forKey: .country)
        issuerType = try values.decodeFallbackString(forKey: .issuerType)
        scottNumber = values.decodeOptionalFallbackString(forKey: .scottNumber)
        michelNumber = values.decodeOptionalFallbackString(forKey: .michelNumber)
        gibbonsNumber = values.decodeOptionalFallbackString(forKey: .gibbonsNumber)
        denomination = try values.decodeFallbackString(forKey: .denomination)
        year = try values.decodeFallbackString(forKey: .year)
        color = try values.decodeFallbackString(forKey: .color)
        designSubject = try values.decodeFallbackString(forKey: .designSubject)
        format = try values.decodeFallbackString(forKey: .format)
        perforation = try values.decodeFallbackString(forKey: .perforation)
        watermark = try values.decodeFallbackString(forKey: .watermark)
        printingMethod = try values.decodeFallbackString(forKey: .printingMethod)
        isUsed = try values.decodeFallbackBool(forKey: .isUsed)
        cancelType = try values.decodeFallbackString(forKey: .cancelType)
        centering = try values.decodeFallbackString(forKey: .centering)
        faults = try values.decodeFallbackString(forKey: .faults)
        gradingService = try values.decodeFallbackString(forKey: .gradingService)
        certificationNumber = try values.decodeFallbackString(forKey: .certificationNumber)
        conditionComments = try values.decodeFallbackString(forKey: .conditionComments)
        plateNumber = try values.decodeFallbackString(forKey: .plateNumber)
        variety = try values.decodeFallbackString(forKey: .variety)
        textOnStamp = try values.decodeFallbackString(forKey: .textOnStamp)
        askingPrice = try values.decodeFallbackString(forKey: .askingPrice)
        estimatedValue = try values.decodeFallbackString(forKey: .estimatedValue)
        shortDesc = try values.decodeFallbackString(forKey: .shortDesc)
        rarity = try values.decodeFallbackInt(forKey: .rarity)
        historicalNotes = try values.decodeFallbackString(forKey: .historicalNotes)
        interestingFacts = try values.decodeFallbackString(forKey: .interestingFacts)
        condition = try values.decodeFallbackString(forKey: .condition)
        designers = try values.decodeFallbackString(forKey: .designers)
        stampSizeMM = try values.decodeFallbackString(forKey: .stampSizeMM)
        gumType = try values.decodeFallbackString(forKey: .gumType)
        hingeCondition = try? values.decode(HingeCondition.self, forKey: .hingeCondition)
        manualHingeCondition = try values.decodeFallbackString(forKey: .manualHingeCondition)
        topic1 = try values.decodeFallbackString(forKey: .topic1)
        topic2 = try values.decodeFallbackString(forKey: .topic2)
        topic3 = try values.decodeFallbackString(forKey: .topic3)
        personalNotes = try values.decodeFallbackString(forKey: .personalNotes)
        localizations = (try? values.decode([String: [String: String]].self, forKey: .localizations)) ?? [:]
    }

    // Keep the selected catalog match and any fields the collector has edited.
    mutating func applyBackCheck(_ checked: StampIdentification, original: StampIdentification) {
        hingeCondition = checked.hingeCondition ?? .unclear
        let fields: [(String, WritableKeyPath<StampIdentification, String>)] = [
            ("gum_type", \.gumType), ("faults", \.faults), ("condition", \.condition),
            ("condition_comments", \.conditionComments)
        ]
        for (key, path) in fields {
            let value = checked[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, self[keyPath: path] == original[keyPath: path] else { continue }
            // Only a positive finding warrants changing the grade or notes.
            if path != \.gumType && checked.reverseEvidence?.hasConditionIssue != true { continue }
            self[keyPath: path] = value
            for language in Set(localizations.keys).union(checked.localizations.keys) {
                localizations[language, default: [:]][key] = checked.localizations[language]?[key]
            }
        }
    }

    static let mock = StampIdentification(
        category: "General Issue",
        country: "Canada",
        issuerType: "Federal Government",
        denomination: "5 Cents",
        year: "1954",
        color: "Carmine Rose",
        designSubject: "Queen Elizabeth II",
        format: "Single",
        perforation: "12 x 12.5",
        watermark: "",
        printingMethod: "Engraved",
        isUsed: true,
        cancelType: "Circular Date Stamp",
        centering: "F-VF",
        faults: "Minor corner wear",
        conditionComments: "Used-F-VF with bright color and light cancellation.",
        textOnStamp: "CANADA POSTAGE",
        estimatedValue: "$0.25 - $1.00",
        shortDesc: "Canada Queen Elizabeth II definitive issue.",
        rarity: 2,
        historicalNotes: "A common mid-century definitive design from Canada.",
        interestingFacts: "This issue belongs to a long-running definitive series that collectors often study by shade and perforation differences.",
        condition: "Used-F-VF",
        topic1: "Royalty"
    )
}

private extension KeyedDecodingContainer {
    func decodeFallbackString(forKey key: Key) throws -> String {
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return String(value)
        }
        if let value = try? decodeIfPresent(Bool.self, forKey: key) {
            return value ? "true" : "false"
        }
        if let value = try? decodeIfPresent([String].self, forKey: key) {
            return value.joined(separator: ", ")
        }
        return ""
    }

    func decodeOptionalFallbackString(forKey key: Key) -> String? {
        guard contains(key) else { return nil }
        if (try? decodeNil(forKey: key)) == true {
            return nil
        }
        let value = (try? decodeFallbackString(forKey: key))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    func decodeOptionalFallbackBool(forKey key: Key) -> Bool? {
        guard contains(key) else { return nil }
        if (try? decodeNil(forKey: key)) == true {
            return nil
        }
        return try? decodeFallbackBool(forKey: key)
    }

    func decodeFallbackBool(forKey key: Key) throws -> Bool {
        if let value = try? decodeIfPresent(Bool.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return ["true", "yes", "1"].contains(value.lowercased())
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value != 0
        }
        return false
    }

    func decodeFallbackInt(forKey key: Key) throws -> Int {
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(String.self, forKey: key), let number = Int(value) {
            return number
        }
        return 0
    }
}
