import Foundation

struct StampRecord: Identifiable, Hashable {
    let id: Int
    let recordGUID: String
    let albumID: String
    let albumPage: Int
    let xColumn: Int
    let yRow: Int
    let createdAt: String
    let updatedAt: String
    let obverseImagePath: String
    let reverseImagePath: String
    let identification: StampIdentification
    let rawAIResponse: String
}

struct DailyStampStats: Equatable {
    let stampsEntered: Int
    let dailyValue: Decimal

    static let empty = DailyStampStats(stampsEntered: 0, dailyValue: .zero)
}

struct DailyStampEntry: Identifiable, Equatable {
    let day: Date
    let stampsEntered: Int
    let dailyValue: Decimal

    var id: Date { day }
}

enum StampGrouping: String, CaseIterable, Identifiable {
    case country = "Country"
    case countryAndCategory = "Category"
    case topic = "Topic"

    var id: String { rawValue }
}
