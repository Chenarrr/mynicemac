import Foundation

/// Money conversion for the command bar: "100 usd to eur", "$40 in iqd",
/// "250 € to £". The parser is pure; the rates come from a once-a-day
/// download kept on this Mac.
///
/// Strict in the same way as the unit converter: a number, a currency it
/// knows, a word that means "to", and another currency. A symbol alone
/// ("$40", "€12") is enough when this Mac uses another currency, which is
/// then the one shown. Anything else is left to the search.
///
/// ponytail: English only, like the rest of what this fork adds.
enum CommandBarCurrency {
    struct Query: Equatable {
        let amount: Double
        let from: String
        let to: String
    }

    struct Result: Equatable {
        let formatted: String
        let value: Double
        let query: Query
    }

    /// Symbols people type in place of a code. Ambiguous ones mean the
    /// currency most people mean by them.
    static let symbols: [String: String] = [
        "$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "₺": "TRY", "₽": "RUB",
        "₩": "KRW", "₪": "ILS", "₫": "VND", "฿": "THB", "₴": "UAH", "₦": "NGN", "₱": "PHP",
    ]

    /// Names, singular and plural. Units are tried first, so "pounds" in
    /// "5 pounds to kg" is still a weight.
    static let names: [String: String] = [
        "dollar": "USD", "dollars": "USD", "euro": "EUR", "euros": "EUR",
        "pound": "GBP", "pounds": "GBP", "yen": "JPY", "rupee": "INR", "rupees": "INR",
        "lira": "TRY", "liras": "TRY", "ruble": "RUB", "rubles": "RUB", "won": "KRW",
        "franc": "CHF", "francs": "CHF", "yuan": "CNY", "riyal": "SAR", "riyals": "SAR",
        "dirham": "AED", "dirhams": "AED",
    ]

    private static let conversionWords: Set<String> = [
        "to", "in", "into", "as", "em", "para", "pra", "en", "a", "nach", "zu", "à", "su",
        "->", ">", "→", "=",
    ]

    private static let isoCodes = Set(Locale.commonISOCurrencyCodes.map { $0.uppercased() })

    /// The conversion `input` asks for, or nil when it is not one.
    /// `localCurrency` is the currency a bare symbol converts into.
    static func parse(_ input: String,
                      localCurrency: String? = Locale.current.currency?.identifier,
                      decimalSeparator: String = Locale.current.decimalSeparator ?? ".",
                      groupingSeparator: String = Locale.current.groupingSeparator ?? ",") -> Query? {
        let tokens = tokenize(input)
        guard (2...6).contains(tokens.count) else { return nil }

        // "… to EUR": a word that means "to", then the currency, at the end.
        var amountPart = tokens
        var target: String?
        if tokens.count >= 3, conversionWords.contains(tokens[tokens.count - 2]),
           let code = currency(tokens[tokens.count - 1]) {
            amountPart = Array(tokens.dropLast(2))
            target = code
        }

        guard amountPart.count == 2 else { return nil }
        let number: Double
        let sourceToken: String
        if let value = parseNumber(amountPart[0], decimalSeparator: decimalSeparator,
                                   groupingSeparator: groupingSeparator) {
            number = value
            sourceToken = amountPart[1]
        } else if let value = parseNumber(amountPart[1], decimalSeparator: decimalSeparator,
                                          groupingSeparator: groupingSeparator) {
            // "$ 40": only a symbol may stand in front of the number.
            guard symbols[amountPart[0]] != nil else { return nil }
            number = value
            sourceToken = amountPart[0]
        } else {
            return nil
        }
        guard number.isFinite, let source = currency(sourceToken) else { return nil }

        if target == nil {
            // No "to": a symbol converts into this Mac's own currency. A
            // bare code does not, or "100 all" would be Albanian lek.
            guard symbols[sourceToken] != nil, let local = localCurrency?.uppercased(),
                  isoCodes.contains(local) else { return nil }
            target = local
        }
        guard let target, target != source else { return nil }
        return Query(amount: number, from: source, to: target)
    }

    /// Converts with rates quoted per one unit of a common base.
    static func convert(_ query: Query, rates: [String: Double]) -> Double? {
        guard let from = rates[query.from], let to = rates[query.to], from > 0 else { return nil }
        let value = query.amount / from * to
        return value.isFinite ? value : nil
    }

    static func format(_ value: Double, code: String, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = abs(value) >= 1 || value == 0 ? 2 : 4
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f %@", locale: locale, value, code)
    }

    static func result(for input: String, rates: [String: Double], locale: Locale = .current) -> Result? {
        guard let query = parse(input), let value = convert(query, rates: rates) else { return nil }
        return Result(formatted: format(value, code: query.to, locale: locale), value: value, query: query)
    }

    // MARK: Parsing

    private static func currency(_ token: String) -> String? {
        if let code = symbols[token] ?? names[token] { return code }
        let upper = token.uppercased()
        guard upper.count == 3, upper.allSatisfy({ $0.isLetter && $0.isASCII }), isoCodes.contains(upper) else {
            return nil
        }
        return upper
    }

    /// Folded tokens with symbols and numbers pulled apart, so "$40",
    /// "40usd" and "40 USD" all read the same.
    static func tokenize(_ input: String) -> [String] {
        var text = CommandBarSearch.normalized(input)
        for symbol in symbols.keys { text = text.replacingOccurrences(of: symbol, with: " \(symbol) ") }
        var tokens: [String] = []
        for raw in text.split(separator: " ").map(String.init) {
            guard let first = raw.first, first.isNumber || first == "." || first == "," || first == "-" else {
                tokens.append(raw)
                continue
            }
            let digits = raw.prefix { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }
            tokens.append(String(digits))
            let rest = raw.dropFirst(digits.count)
            if !rest.isEmpty { tokens.append(String(rest)) }
        }
        return tokens
    }

    private static func parseNumber(_ token: String, decimalSeparator: String, groupingSeparator: String) -> Double? {
        var normalized = token
        if decimalSeparator != groupingSeparator {
            normalized = normalized.replacingOccurrences(of: groupingSeparator, with: "")
        }
        normalized = normalized.replacingOccurrences(of: decimalSeparator, with: ".")
        guard !normalized.isEmpty, normalized.contains(where: \.isNumber),
              normalized.filter({ $0 == "." }).count <= 1,
              normalized.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" })
        else { return nil }
        return Double(normalized)
    }
}

/// Exchange rates against the US dollar from the open Exchange Rate API
/// (exchangerate-api.com, no key, updated once a day), kept in the
/// preferences so the bar answers instantly and offline. Fetched only after
/// someone types a conversion, then at most every twelve hours.
final class CurrencyRates: @unchecked Sendable {
    static let shared = CurrencyRates()
    static let attribution = "Rates by Exchange Rate API"
    private static let source = URL(string: "https://open.er-api.com/v6/latest/USD")!
    private static let storageKey = "commandBarCurrencyRates"
    private static let freshFor: TimeInterval = 12 * 3600
    /// After a refusal (the API limits by the hour), wait before asking again.
    private static let retryAfter: TimeInterval = 20 * 60

    private let lock = NSLock()
    private var rates: [String: Double] = [:]
    private var updated: Date?
    private var fetching = false
    private var lastAttempt: Date?
    /// Runs on the main thread after fresh rates arrive.
    var onUpdate: (() -> Void)?

    private init() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        rates = saved.rates
        updated = saved.updated
    }

    private struct Saved: Codable {
        let rates: [String: Double]
        let updated: Date
    }

    var snapshot: (rates: [String: Double], updated: Date?) {
        lock.withLock { (rates, updated) }
    }

    /// Starts a download when the rates are missing or old. Cheap to call on
    /// every keystroke: it returns at once while one is under way.
    func refreshIfStale(now: Date = Date()) {
        let start: Bool = lock.withLock {
            if fetching { return false }
            if let updated, now.timeIntervalSince(updated) < Self.freshFor { return false }
            if let lastAttempt, now.timeIntervalSince(lastAttempt) < Self.retryAfter { return false }
            fetching = true
            lastAttempt = now
            return true
        }
        guard start else { return }
        var request = URLRequest(url: Self.source)
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var fresh: [String: Double]?
            if status == 200, let data,
               let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               object["result"] as? String == "success",
               let table = object["rates"] as? [String: Any] {
                fresh = table.compactMapValues { ($0 as? NSNumber)?.doubleValue }
            }
            self.lock.withLock {
                self.fetching = false
                if let fresh, !fresh.isEmpty {
                    self.rates = fresh
                    self.updated = Date()
                }
            }
            guard let fresh, !fresh.isEmpty,
                  let saved = try? JSONEncoder().encode(Saved(rates: fresh, updated: Date())) else { return }
            UserDefaults.standard.set(saved, forKey: Self.storageKey)
            DispatchQueue.main.async { self.onUpdate?() }
        }.resume()
    }
}
