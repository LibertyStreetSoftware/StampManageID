import Foundation

struct StampRecord: Identifiable, Hashable {
    let id: Int
    let createdAt: String
    let updatedAt: String
    let obverseImagePath: String
    let reverseImagePath: String
    let identification: StampIdentification
    let rawAIResponse: String
}

enum StampGrouping: String, CaseIterable, Identifiable {
    case country = "Country"
    case countryAndCategory = "Country & Type"
    case topic = "Topic"

    var id: String { rawValue }
}

