import Foundation

enum CurrencyValueService {
    private struct ExchangeRate: Decodable {
        let quote: String
        let rate: Decimal
    }

    private struct CachedRates: Codable {
        let fetchedAt: Date
        let usdRates: [String: Decimal]
    }

    private static let cacheKey = "currencyValueExchangeRatesV2"
    private static let cacheLifetime: TimeInterval = 12 * 60 * 60

    static var deviceCurrencyCode: String {
        Locale.autoupdatingCurrent.currency?.identifier ?? "USD"
    }

    static var deviceRegionCode: String {
        Locale.autoupdatingCurrent.region?.identifier.uppercased() ?? "US"
    }

    static func refreshExchangeRatesIfNeeded() async throws {
        if let cached = cachedRates, Date().timeIntervalSince(cached.fetchedAt) < cacheLifetime {
            return
        }

        guard let url = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD") else { return }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let rates = try JSONDecoder().decode([ExchangeRate].self, from: data)
        var usdRates = Dictionary(uniqueKeysWithValues: rates.map { ($0.quote.uppercased(), $0.rate) })
        usdRates["USD"] = 1
        let cache = CachedRates(fetchedAt: Date(), usdRates: usdRates)
        UserDefaults.standard.set(try JSONEncoder().encode(cache), forKey: cacheKey)
    }

    static func localizedEstimatedValue(_ text: String) -> String {
        guard let parsed = parsedValue(from: text), !parsed.amounts.isEmpty else { return text }
        let targetCode = deviceCurrencyCode

        guard let convertedAmounts = convertedAmounts(
            parsed.amounts,
            from: parsed.currencyCode,
            to: targetCode
        ) else {
            return text
        }

        return convertedAmounts
            .map { formattedCurrency($0, currencyCode: targetCode) }
            .joined(separator: convertedAmounts.count > 1 ? " – " : "")
    }

    static func decimalValue(from text: String) -> Decimal {
        convertedDecimalValues(from: text).first ?? .zero
    }

    static func highDecimalValue(from text: String) -> Decimal {
        convertedDecimalValues(from: text).max() ?? .zero
    }

    static func formattedCurrency(_ value: Decimal) -> String {
        formattedCurrency(value, currencyCode: deviceCurrencyCode)
    }

    private static var cachedRates: CachedRates? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(CachedRates.self, from: data)
    }

    private static func convertedDecimalValues(from text: String) -> [Decimal] {
        guard let parsed = parsedValue(from: text) else { return [] }
        return convertedAmounts(parsed.amounts, from: parsed.currencyCode, to: deviceCurrencyCode) ?? []
    }

    private static func convertedAmounts(_ amounts: [Decimal], from sourceCode: String, to targetCode: String) -> [Decimal]? {
        guard sourceCode != targetCode else { return amounts }
        guard let rates = cachedRates?.usdRates,
              let sourceRate = rates[sourceCode], sourceRate != 0,
              let targetRate = rates[targetCode] else {
            return nil
        }

        return amounts.map { amount in
            amount / sourceRate * targetRate
        }
    }

    private static func formattedCurrency(_ value: Decimal, currencyCode: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .autoupdatingCurrent
        formatter.currencyCode = currencyCode
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter.string(from: value as NSDecimalNumber) ?? "\(value) \(currencyCode)"
    }

    private static func parsedValue(from text: String) -> (amounts: [Decimal], currencyCode: String)? {
        let amounts = numericTokens(in: text).compactMap(decimalValue(from:))
        guard !amounts.isEmpty else { return nil }
        return (amounts, detectedCurrencyCode(in: text))
    }

    private static func detectedCurrencyCode(in text: String) -> String {
        let uppercaseText = text.uppercased()
        let cachedCodes = cachedRates.map { Array($0.usdRates.keys) } ?? []
        let knownCodes = Set(cachedCodes)
            .union(["USD", "CAD", "GBP", "EUR", "AUD", "NZD", "JPY", "CNY", "CHF"])

        if let code = knownCodes.first(where: { uppercaseText.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }) {
            return code
        }
        if uppercaseText.contains("CA$") || uppercaseText.contains("C$") { return "CAD" }
        if uppercaseText.contains("A$") { return "AUD" }
        if uppercaseText.contains("NZ$") { return "NZD" }
        if text.contains("£") { return "GBP" }
        if text.contains("€") { return "EUR" }
        if text.contains("¥") { return "JPY" }
        if text.contains("$") { return "USD" }

        // Values saved before currency-aware identification were generated in USD.
        return "USD"
    }

    private static func numericTokens(in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            guard let tokenRange = Range(match.range, in: text) else { return nil }
            return String(text[tokenRange])
        }
    }

    private static func decimalValue(from token: String) -> Decimal? {
        let commaIndex = token.lastIndex(of: ",")
        let periodIndex = token.lastIndex(of: ".")
        var normalized = token

        if let commaIndex, let periodIndex {
            let decimalSeparator = commaIndex > periodIndex ? "," : "."
            let thousandsSeparator = decimalSeparator == "," ? "." : ","
            normalized = normalized.replacingOccurrences(of: thousandsSeparator, with: "")
            normalized = normalized.replacingOccurrences(of: decimalSeparator, with: ".")
        } else if let commaIndex {
            let fractionalDigits = token.distance(from: token.index(after: commaIndex), to: token.endIndex)
            normalized = fractionalDigits <= 2
                ? token.replacingOccurrences(of: ",", with: ".")
                : token.replacingOccurrences(of: ",", with: "")
        } else if let periodIndex {
            let fractionalDigits = token.distance(from: token.index(after: periodIndex), to: token.endIndex)
            if fractionalDigits == 3 {
                normalized = token.replacingOccurrences(of: ".", with: "")
            }
        }

        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }
}
