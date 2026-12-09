import Foundation

/// The notch's glance cards, its Ask page's stream parsing, and the command
/// bar's money conversion: the pure parts, no network.
enum NotchGlanceTests {
    static func run(expect: (Bool, String) -> Void) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
            utc.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
        }

        // Currency
        let us = (decimal: ".", grouping: ",")
        func parse(_ s: String, local: String? = "EUR") -> CommandBarCurrency.Query? {
            CommandBarCurrency.parse(s, localCurrency: local, decimalSeparator: us.decimal, groupingSeparator: us.grouping)
        }
        expect(parse("100 usd to eur") == .init(amount: 100, from: "USD", to: "EUR"), "codes convert with 'to'")
        expect(parse("40usd in IQD") == .init(amount: 40, from: "USD", to: "IQD"), "a code stuck to the number reads")
        expect(parse("$40") == .init(amount: 40, from: "USD", to: "EUR"), "a symbol alone converts to this Mac's currency")
        expect(parse("€ 1,250.5 to £") == .init(amount: 1250.5, from: "EUR", to: "GBP"), "symbols on both sides")
        expect(parse("100 euros to dollars") == .init(amount: 100, from: "EUR", to: "USD"), "names read")
        expect(parse("100 usd") == nil, "a bare code needs a target")
        expect(parse("100 all") == nil, "a code that is also a word is not a conversion")
        expect(parse("$40", local: "USD") == nil, "same currency both sides is nothing")
        expect(parse("5 pounds to kg") == nil, "a weight is not money")
        expect(parse("usd to eur") == nil && parse("1password") == nil, "no amount, no conversion")
        expect(parse("100 qqq to eur") == nil, "an unknown code is not money")
        let rates = ["USD": 1.0, "EUR": 0.9, "IQD": 1310]
        expect(abs((CommandBarCurrency.convert(.init(amount: 10, from: "EUR", to: "USD"), rates: rates) ?? 0) - 11.111) < 0.01,
               "conversion goes through the base")
        expect(CommandBarCurrency.convert(.init(amount: 1, from: "USD", to: "JPY"), rates: rates) == nil,
               "a missing rate gives no answer")
        expect(CommandBarCurrency.format(1310, code: "IQD", locale: Locale(identifier: "en_US")).contains("1,310"),
               "the answer is formatted as money")
    }
}
