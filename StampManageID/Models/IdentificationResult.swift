import Foundation
import UIKit

struct IdentificationResult {
    let identifications: [StampIdentification]
    let rawResponse: String
    let obverseImageURLs: [URL?]

    var identification: StampIdentification {
        identifications.first ?? StampIdentification()
    }

    var hasMultipleIdentifications: Bool {
        identifications.count > 1
    }

    init(identification: StampIdentification, rawResponse: String, obverseImageURL: URL? = nil) {
        self.identifications = [identification]
        self.rawResponse = rawResponse
        self.obverseImageURLs = [obverseImageURL]
    }

    init(identifications: [StampIdentification], rawResponse: String, obverseImageURLs: [URL?] = []) {
        let resolvedIdentifications = identifications.isEmpty ? [StampIdentification()] : identifications
        self.identifications = resolvedIdentifications
        self.rawResponse = rawResponse

        if obverseImageURLs.isEmpty {
            self.obverseImageURLs = Array(repeating: nil, count: resolvedIdentifications.count)
        } else if obverseImageURLs.count < resolvedIdentifications.count {
            self.obverseImageURLs = obverseImageURLs + Array(repeating: nil, count: resolvedIdentifications.count - obverseImageURLs.count)
        } else {
            self.obverseImageURLs = Array(obverseImageURLs.prefix(resolvedIdentifications.count))
        }
    }

    func obverseImageURL(at index: Int) -> URL? {
        guard obverseImageURLs.indices.contains(index) else { return nil }
        return obverseImageURLs[index]
    }

    func obverseImage(at index: Int) -> UIImage? {
        guard let url = obverseImageURL(at: index) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
