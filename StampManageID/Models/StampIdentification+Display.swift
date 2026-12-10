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
    let id = UUID()
    let label: String
    let value: String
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
            StampFieldRow(label: "Scott # (Est.)", value: {
                let trimmed = scottNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !trimmed.isEmpty else { return "" }
                return trimmed.hasSuffix("?") ? trimmed : "\(trimmed) ?"
            }()),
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
            StampFieldRow(label: "Rarity", value: rarity == 0 ? "" : String(localized: "\(rarity)/10")),
            StampFieldRow(label: "Historical Notes", value: localizedValue(for: "historical_notes", fallback: historicalNotes)),
            StampFieldRow(label: "Interesting Facts", value: localizedValue(for: "interesting_facts", fallback: interestingFacts)),
            StampFieldRow(label: "Personal Notes", value: personalNotes),
            StampFieldRow(label: "Condition", value: localizedValue(for: "condition", fallback: condition)),
            StampFieldRow(label: "Postal Stationery", value: isPostalStationery ? String(localized: "Yes") : String(localized: "No")),
            StampFieldRow(label: "Issuer Type", value: localizedValue(for: "issuer_type", fallback: issuerType))
        ].filter { !$0.value.isEmpty }
    }
}
