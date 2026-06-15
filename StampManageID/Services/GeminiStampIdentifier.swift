import Foundation
import UIKit

enum StampIdentificationError: LocalizedError {
    case missingAPIKey
    case missingImage
    case missingPrompt
    case invalidResponse
    case malformedJSON(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add your Gemini API key in Settings before identifying a stamp."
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

        let apiKey = "REDACTED_GEMINI_API_KEY"
        //let apiKey = apiKeyProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        //guard !apiKey.isEmpty else {
        //    throw StampIdentificationError.missingAPIKey
        //}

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
        //let gemini_apiKey = "REDACTED_GEMINI_API_KEY"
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

        guard let cleanedJSON = Self.extractJSONPayload(from: rawText) else {
            throw StampIdentificationError.malformedJSON(rawText)
        }

        guard let jsonData = cleanedJSON.data(using: .utf8) else {
            throw StampIdentificationError.malformedJSON(rawText)
        }

        do {
            let identifications = try Self.decodeIdentifications(from: jsonData)
            return IdentificationResult(identifications: identifications, rawResponse: rawText)
        } catch {
            throw StampIdentificationError.malformedJSON(rawText)
        }
    }

    private static func decodeIdentifications(from data: Data) throws -> [StampIdentification] {
        let decoder = JSONDecoder()
        let jsonObject = try JSONSerialization.jsonObject(with: data)

        if jsonObject is [[String: Any]] {
            return try decoder.decode([StampIdentification].self, from: data)
        }

        if let dictionary = jsonObject as? [String: Any] {
            for key in ["stamps", "identifications", "results", "items"] {
                if let stampObjects = dictionary[key] as? [[String: Any]] {
                    let stampData = try JSONSerialization.data(withJSONObject: stampObjects)
                    return try decoder.decode([StampIdentification].self, from: stampData)
                }
            }
        }

        return [try decoder.decode(StampIdentification.self, from: data)]
    }

    private static func extractJSONPayload(from text: String) -> String? {
        let trimmedText = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```JSON", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let data = trimmedText.data(using: .utf8),
           let jsonObject = try? JSONSerialization.jsonObject(with: data),
           jsonObject is [String: Any] || jsonObject is [[String: Any]] {
            return trimmedText
        }

        for delimiter in [(open: Character("{"), close: Character("}")), (open: Character("["), close: Character("]"))] {
            if let payload = extractBalancedJSON(from: trimmedText, openingDelimiter: delimiter.open, closingDelimiter: delimiter.close) {
                return payload
            }
        }

        return nil
    }

    private static func extractBalancedJSON(from text: String, openingDelimiter: Character, closingDelimiter: Character) -> String? {
        var payloadStart: String.Index?
        var depth = 0
        var isInsideString = false
        var isEscaped = false

        for index in text.indices {
            let character = text[index]

            if isInsideString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    isInsideString = false
                }
                continue
            }

            if character == "\"" {
                isInsideString = true
            } else if character == openingDelimiter {
                if depth == 0 {
                    payloadStart = index
                }
                depth += 1
            } else if character == closingDelimiter {
                depth -= 1
                if depth == 0, let payloadStart {
                    let payloadText = String(text[payloadStart...index])
                    if let data = payloadText.data(using: .utf8),
                       let jsonObject = try? JSONSerialization.jsonObject(with: data),
                       jsonObject is [String: Any] || jsonObject is [[String: Any]] {
                        return payloadText
                    }
                }
            }
        }

        return nil
    }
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
