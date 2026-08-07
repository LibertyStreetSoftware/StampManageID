import Foundation
import UIKit

enum StampIdentificationError: LocalizedError {
    case missingAPIKey
    case missingImage
    case missingPrompt
    case invalidResponse
    case malformedJSON(String)
    case identificationFailed(String)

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
        case .identificationFailed(let message):
            return message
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
        let prompt = try loadPrompt()
        let obverseData = try ImageStorage.jpegData(for: obverse, maxDimension: Self.geminiImageMaxDimension, compressionQuality: Self.geminiJPEGQuality)
        let reverseData = try reverse.map {
            try ImageStorage.jpegData(for: $0, maxDimension: Self.geminiImageMaxDimension, compressionQuality: Self.geminiJPEGQuality)
        }
        return try await identify(prompt: prompt, obverseJPEGData: obverseData, reverseJPEGData: reverseData)
    }

    func identify(obverseImageURL: URL, reverseImageURL: URL? = nil) async throws -> IdentificationResult {
        let prompt = try loadPrompt()
        let obverseData = try ImageStorage.jpegData(from: obverseImageURL, maxDimension: Self.geminiImageMaxDimension, compressionQuality: Self.geminiJPEGQuality)
        let reverseData = try reverseImageURL.map {
            try ImageStorage.jpegData(from: $0, maxDimension: Self.geminiImageMaxDimension, compressionQuality: Self.geminiJPEGQuality)
        }
        return try await identify(prompt: prompt, obverseJPEGData: obverseData, reverseJPEGData: reverseData)
    }

    private func identify(prompt: String, obverseJPEGData: Data, reverseJPEGData: Data?) async throws -> IdentificationResult {
        let bodyFileURL = try GeminiRequestBodyFile.make(
            prompt: prompt,
            obverseJPEGData: obverseJPEGData,
            reverseJPEGData: reverseJPEGData
        )
        defer { try? FileManager.default.removeItem(at: bodyFileURL) }

        let url = URL(string: "https://stamp-ai-worker.libertyst.workers.dev")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer test_secret_123", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyFileURL)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            Self.logIdentificationFailure(
                reason: "HTTP request failed",
                payload: body,
                statusCode: (response as? HTTPURLResponse)?.statusCode
            )
            throw StampIdentificationError.malformedJSON(body)
        }

        let rawText: String
        do {
            rawText = try Self.responseText(from: data)
        } catch {
            Self.logIdentificationFailure(
                reason: "Could not extract response text",
                payload: String(data: data, encoding: .utf8) ?? "<non-UTF8 response body>",
                statusCode: httpResponse.statusCode,
                underlyingError: error
            )
            throw error
        }

        guard let cleanedJSON = Self.extractJSONPayload(from: rawText) else {
            Self.logIdentificationFailure(
                reason: "No valid JSON object or array found in response text",
                payload: rawText,
                statusCode: httpResponse.statusCode
            )
            throw StampIdentificationError.malformedJSON(rawText)
        }

        guard let jsonData = cleanedJSON.data(using: .utf8) else {
            Self.logIdentificationFailure(
                reason: "Extracted JSON payload could not be encoded as UTF-8",
                payload: cleanedJSON,
                statusCode: httpResponse.statusCode
            )
            throw StampIdentificationError.malformedJSON(rawText)
        }

        do {
            let identifications = try Self.decodeIdentifications(from: jsonData)
            return IdentificationResult(identifications: identifications, rawResponse: rawText)
        } catch {
            Self.logIdentificationFailure(
                reason: "JSON payload did not decode into StampIdentification",
                payload: cleanedJSON,
                statusCode: httpResponse.statusCode,
                underlyingError: error
            )
            throw StampIdentificationError.malformedJSON(rawText)
        }
    }

    private func loadPrompt() throws -> String {
        guard let promptURL = Bundle.main.url(forResource: "prompt1", withExtension: "txt"),
              let prompt = try? String(contentsOf: promptURL) else {
            throw StampIdentificationError.missingPrompt
        }
        return Self.prompt(prompt, localizedFor: Locale.autoupdatingCurrent)
    }

    private static func prompt(_ basePrompt: String, localizedFor locale: Locale) -> String {
        let localeIdentifier = locale.identifier
        let languageCode = locale.language.languageCode?.identifier
            ?? Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier }
            ?? "en"
        let englishLanguageName = Locale(identifier: "en").localizedString(forLanguageCode: languageCode) ?? languageCode

        return """
        \(basePrompt.trimmingCharacters(in: .whitespacesAndNewlines))

        Localization Rule:
        The user's current app/device locale is \(localeIdentifier). Return all human-readable string values in \(englishLanguageName). Keep the JSON field names exactly as specified in English. Treat `topic1`, `topic2`, and `topic3` as canonical taxonomy identifiers: return their exact English values from the Official Topic List because the app localizes those values for display. Do not translate text that is physically printed on the stamp; transcribe printed stamp text in `text_on_stamp` exactly as seen. Keep catalog abbreviations, grading abbreviations, measurements, certification numbers, and currency codes in their standard philatelic form.
        """
    }

    private static let geminiImageMaxDimension: CGFloat = 1200
    private static let geminiJPEGQuality: CGFloat = 0.68

    private static func logIdentificationFailure(
        reason: String,
        payload: String,
        statusCode: Int?,
        underlyingError: Error? = nil
    ) {
        print(
            """

            ===== StampManage Identifier Gemini Failure =====
            Timestamp: \(Date())
            Reason: \(reason)
            HTTP Status: \(statusCode.map(String.init) ?? "unknown")
            Underlying Error: \(underlyingError.map { String(describing: $0) } ?? "none")
            Response Character Count: \(payload.count)
            Raw Response:
            \(payload)
            ===== End Gemini Failure =====

            """
        )
    }

    private static func responseText(from data: Data) throws -> String {
        if let geminiResponse = try? JSONDecoder().decode(GeminiResponse.self, from: data),
           let text = geminiResponse.candidates.first?.content.parts.compactMap(\.text).joined(separator: "\n"),
           !text.isEmpty {
            return text
        }

        if let jsonObject = try? JSONSerialization.jsonObject(with: data) {
            if let dictionary = jsonObject as? [String: Any] {
                for key in ["text", "response", "result", "output", "content", "rawResponse"] {
                    if let text = dictionary[key] as? String,
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return text
                    }
                }

                for key in ["stamps", "identifications", "results", "items"] where dictionary[key] != nil {
                    return String(data: data, encoding: .utf8) ?? ""
                }
            }

            if jsonObject is [[String: Any]] {
                return String(data: data, encoding: .utf8) ?? ""
            }
        }

        if let text = String(data: data, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }

        throw StampIdentificationError.invalidResponse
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

        if let repairedPayload = repairTruncatedJSONPayload(from: trimmedText) {
            return repairedPayload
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

    private static func repairTruncatedJSONPayload(from text: String) -> String? {
        guard let firstJSONIndex = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }

        let payloadPrefix = String(text[firstJSONIndex...])
        var stack: [Character] = []
        var isInsideString = false
        var isEscaped = false

        for character in payloadPrefix {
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
            } else if character == "{" {
                stack.append("}")
            } else if character == "[" {
                stack.append("]")
            } else if character == "}" || character == "]" {
                guard stack.last == character else { return nil }
                stack.removeLast()
            }
        }

        guard !isInsideString, !stack.isEmpty, stack.count <= 3 else { return nil }

        let repairedPayload = payloadPrefix + String(stack.reversed())
        guard let data = repairedPayload.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: data),
              jsonObject is [String: Any] || jsonObject is [[String: Any]] else {
            return nil
        }

        print("StampManage Identifier repaired a truncated Gemini JSON payload by appending \(stack.count) closing delimiter(s).")
        return repairedPayload
    }
}

private enum GeminiRequestBodyFile {
    static func make(prompt: String, obverseJPEGData: Data, reverseJPEGData: Data?) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemini-request-\(UUID().uuidString).json")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)

        try write("{\"prompt\":", to: handle)
        let encodedPrompt = try JSONEncoder().encode(trimmedPrompt)
        try handle.write(contentsOf: encodedPrompt)
        try write(",\"image\":", to: handle)
        try writeBase64String(obverseJPEGData, to: handle)

        if let reverseJPEGData {
            try write(",\"reverseImage\":", to: handle)
            try writeBase64String(reverseJPEGData, to: handle)
        }

        try write(",\"contents\":[{\"role\":\"user\",\"parts\":[", to: handle)
        try writeTextPart(trimmedPrompt, to: handle)
        try write(",", to: handle)
        try writeTextPart("Analyze the obverse/front stamp image first.", to: handle)
        try write(",", to: handle)
        try writeImagePart(obverseJPEGData, to: handle)

        if let reverseJPEGData {
            try write(",", to: handle)
            try writeTextPart("Also analyze this reverse/back image for gum, hinge marks, faults, or postal stationery evidence.", to: handle)
            try write(",", to: handle)
            try writeImagePart(reverseJPEGData, to: handle)
        }

        try write("]}],\"generationConfig\":{\"responseMimeType\":\"application/json\"}}", to: handle)
        return url
    }

    private static func writeTextPart(_ text: String, to handle: FileHandle) throws {
        try write("{\"text\":", to: handle)
        let encodedText = try JSONEncoder().encode(text)
        try handle.write(contentsOf: encodedText)
        try write("}", to: handle)
    }

    private static func writeImagePart(_ jpegData: Data, to handle: FileHandle) throws {
        try write("{\"inlineData\":{\"mimeType\":\"image/jpeg\",\"data\":\"", to: handle)
        try writeBase64Data(jpegData, to: handle)
        try write("\"}}", to: handle)
    }

    private static func writeBase64String(_ data: Data, to handle: FileHandle) throws {
        try write("\"", to: handle)
        try writeBase64Data(data, to: handle)
        try write("\"", to: handle)
    }

    private static func writeBase64Data(_ data: Data, to handle: FileHandle) throws {
        try autoreleasepool {
            let base64Data = data.base64EncodedData()
            try handle.write(contentsOf: base64Data)
        }
    }

    private static func write(_ string: String, to handle: FileHandle) throws {
        guard let data = string.data(using: .utf8) else { return }
        try handle.write(contentsOf: data)
    }
}

private struct GeminiContent: Decodable {
    let parts: [GeminiPart]
}

private struct GeminiPart: Decodable {
    var text: String?
}

private struct GeminiResponse: Decodable {
    let candidates: [Candidate]

    struct Candidate: Decodable {
        let content: GeminiContent
    }
}
