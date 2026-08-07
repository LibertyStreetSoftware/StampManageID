import Foundation

func localizedTopicName(_ topic: String) -> String {
    let canonicalName = topic.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !canonicalName.isEmpty else { return "" }

    return Bundle.main.localizedString(
        forKey: "Topic.\(canonicalName)",
        value: canonicalName,
        table: nil
    )
}

struct StampFieldRow: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let value: String
}

extension StampIdentification {
    var displayTitle: String {
        if !shortDesc.isEmpty { return shortDesc }
        return [year, country, designSubject].filter { !$0.isEmpty }.joined(separator: " ")
    }

    var displayCategory: String {
        stampCategory.isEmpty ? category : stampCategory
    }

    var subtitle: String {
        [country, displayCategory, denomination].filter { !$0.isEmpty }.joined(separator: " - ")
    }

    var topics: [String] {
        [topic1, topic2, topic3].filter { !$0.isEmpty }
    }

    var localizedTopics: [String] {
        topics.map(localizedTopicName)
    }

    var fieldRows: [StampFieldRow] {
        [
            StampFieldRow(label: "Country", value: country),
            StampFieldRow(label: "Stamp Category", value: stampCategory),
            StampFieldRow(label: "Category", value: category),
            StampFieldRow(label: "Denomination", value: denomination),
            StampFieldRow(label: "Year", value: year),
            StampFieldRow(label: "Color", value: color),
            StampFieldRow(label: "Designers", value: designers),
            StampFieldRow(label: "Stamp Size", value: stampSizeMM),
            StampFieldRow(label: "Gum Type", value: gumType),
            StampFieldRow(label: "Design Subject", value: designSubject),
            StampFieldRow(label: "Format", value: format),
            StampFieldRow(label: "Perforation", value: perforation),
            StampFieldRow(label: "Watermark", value: watermark),
            StampFieldRow(label: "Printing Method", value: printingMethod),
            StampFieldRow(label: "Used", value: isUsed ? String(localized: "Yes") : String(localized: "No")),
            StampFieldRow(label: "Cancel Type", value: cancelType),
            StampFieldRow(label: "Centering", value: centering),
            StampFieldRow(label: "Faults", value: faults),
            StampFieldRow(label: "Grading Service", value: gradingService),
            StampFieldRow(label: "Certification #", value: certificationNumber),
            StampFieldRow(label: "Condition Notes", value: conditionComments),
            StampFieldRow(label: "Plate Number", value: plateNumber),
            StampFieldRow(label: "Variety", value: variety),
            StampFieldRow(label: "Text on Stamp", value: textOnStamp),
            StampFieldRow(label: "Asking Price", value: askingPrice),
            StampFieldRow(label: "Estimated Value", value: estimatedValue),
            StampFieldRow(label: "Short Description", value: shortDesc),
            StampFieldRow(label: "Rarity", value: rarity == 0 ? "" : String(localized: "\(rarity)/10")),
            StampFieldRow(label: "Historical Notes", value: historicalNotes),
            StampFieldRow(label: "Interesting Facts", value: interestingFacts),
            StampFieldRow(label: "Condition", value: condition),
            StampFieldRow(label: "Postal Stationery", value: isPostalStationery ? String(localized: "Yes") : String(localized: "No")),
            StampFieldRow(label: "Issuer Type", value: issuerType)
        ].filter { !$0.value.isEmpty }
    }
}
