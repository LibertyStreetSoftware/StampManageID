import Foundation
import UIKit

enum StampIdentificationError: LocalizedError {
    case missingImage
    case missingPrompt
    case invalidResponse
    case malformedJSON(String)

    var errorDescription: String? {
        switch self {
        case .missingImage:
            return "Please add a front image of the stamp before identifying it."
        case .missingPrompt:
            return "The identification prompt could not be loaded."
        case .invalidResponse:
            return "Gemini returned a response the app could not read."
        case .malformedJSON:
            return "Gemini returned text that was not valid JSON."
        }
    }
}

final class GeminiStampIdentifier {
    private let apiKeyProvider: () -> String

    init(apiKeyProvider: @escaping () -> String = { KeychainStore.read("gemini_api_key") }) {
        self.apiKeyProvider = apiKeyProvider
    }

    func identify(obverse: UIImage?, reverse: UIImage?) async throws -> IdentificationResult {
        guard let obverse else { throw StampIdentificationError.missingImage }

        let apiKey = apiKeyProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            return IdentificationResult(
                identification: .mock,
                rawResponse: Self.mockRawResponse
            )
        }

        guard let promptURL = Bundle.main.url(forResource: "prompt1", withExtension: "txt"),
              let prompt = try? String(contentsOf: promptURL) else {
            throw StampIdentificationError.missingPrompt
        }

        let payload = try GeminiRequest(
            prompt: prompt,
            obverse: obverse,
            reverse: reverse
        )

        let gemini_apiKey = apiKey
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-pro-preview:generateContent?key=\(gemini_apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw StampIdentificationError.malformedJSON(body)
        }

        let geminiResponse = try JSONDecoder().decode(GeminiResponse.self, from: data)
        guard let rawText = geminiResponse.candidates.first?.content.parts.compactMap(\.text).joined(separator: "\n"),
              !rawText.isEmpty else {
            throw StampIdentificationError.invalidResponse
        }

        let cleanedJSON = rawText
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let jsonData = cleanedJSON.data(using: .utf8) else {
            throw StampIdentificationError.malformedJSON(rawText)
        }

        do {
            let identification = try JSONDecoder().decode(StampIdentification.self, from: jsonData)
            return IdentificationResult(identification: identification, rawResponse: rawText)
        } catch {
            throw StampIdentificationError.malformedJSON(rawText)
        }
    }

    private static let mockRawResponse = """
    {
      "is_postal_stationery": false,
      "category": "General Issue",
      "country": "Canada",
      "issuer_type": "Federal Government",
      "denomination": "5 Cents",
      "year": "1954",
      "color": "Carmine Rose",
      "design_subject": "Queen Elizabeth II",
      "format": "Single",
      "perforation": "12 x 12.5",
      "watermark": "",
      "printing_method": "Engraved",
      "is_used": true,
      "cancel_type": "Circular Date Stamp",
      "centering": "F-VF",
      "faults": "Minor corner wear",
      "grading_service": "",
      "certification_number": "",
      "condition_comments": "Used-F-VF with bright color and light cancellation.",
      "plate_number": "",
      "variety": "",
      "text_on_stamp": "CANADA POSTAGE",
      "asking_price": "",
      "estimated_value": "$0.25 - $1.00",
      "short_desc": "Canada Queen Elizabeth II definitive issue.",
      "rarity": 2,
      "historical_notes": "A common mid-century definitive design from Canada.",
      "condition": "Used-F-VF"
    }
    """
}

private struct GeminiRequest: Encodable {
    let contents: [GeminiContent]
    let generationConfig: GeminiGenerationConfig

    init(prompt: String, obverse: UIImage, reverse: UIImage?) throws {
        var parts = [
            GeminiPart(text: prompt),
            GeminiPart(text: "Analyze the obverse/front stamp image first."),
            try GeminiPart(image: obverse)
        ]

        if let reverse {
            parts.append(GeminiPart(text: "Also analyze this reverse/back image for gum, hinge marks, faults, or postal stationery evidence."))
            parts.append(try GeminiPart(image: reverse))
        }

        contents = [GeminiContent(role: "user", parts: parts)]
        generationConfig = GeminiGenerationConfig(responseMimeType: "application/json")
    }
}

private struct GeminiContent: Encodable, Decodable {
    let role: String?
    let parts: [GeminiPart]
}

private struct GeminiPart: Encodable, Decodable {
    var text: String?
    var inlineData: GeminiInlineData?

    enum CodingKeys: String, CodingKey {
        case text
        case inlineData
    }

    init(text: String) {
        self.text = text
        self.inlineData = nil
    }

    init(image: UIImage) throws {
        guard let data = image.jpegData(compressionQuality: 0.86) else {
            throw StampIdentificationError.missingImage
        }
        text = nil
        inlineData = GeminiInlineData(mimeType: "image/jpeg", data: data.base64EncodedString())
    }
}

private struct GeminiInlineData: Encodable, Decodable {
    let mimeType: String
    let data: String

    enum CodingKeys: String, CodingKey {
        case mimeType
        case data
    }
}

private struct GeminiGenerationConfig: Encodable {
    let responseMimeType: String

    enum CodingKeys: String, CodingKey {
        case responseMimeType
    }
}

private struct GeminiResponse: Decodable {
    let candidates: [Candidate]

    struct Candidate: Decodable {
        let content: GeminiContent
    }
}
