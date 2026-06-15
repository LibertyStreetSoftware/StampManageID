import Foundation

struct IdentificationResult {
    let identifications: [StampIdentification]
    let rawResponse: String

    var identification: StampIdentification {
        identifications.first ?? StampIdentification()
    }

    var hasMultipleIdentifications: Bool {
        identifications.count > 1
    }

    init(identification: StampIdentification, rawResponse: String) {
        self.identifications = [identification]
        self.rawResponse = rawResponse
    }

    init(identifications: [StampIdentification], rawResponse: String) {
        self.identifications = identifications.isEmpty ? [StampIdentification()] : identifications
        self.rawResponse = rawResponse
    }
}
