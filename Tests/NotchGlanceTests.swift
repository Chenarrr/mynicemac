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

        // Moon: known phases (UTC). Full moon 2024-04-23, new moon 2024-04-08.
        expect(MoonPhase.name(at: day(2024, 4, 8, 18)) == .new, "a known new moon reads as new")
        expect(MoonPhase.name(at: day(2024, 4, 23, 23)) == .full, "a known full moon reads as full")
        expect(MoonPhase.illumination(at: day(2024, 4, 23, 23)) > 0.97, "a full moon is almost fully lit")
        expect(MoonPhase.illumination(at: day(2024, 4, 8, 18)) < 0.03, "a new moon is almost dark")
        expect(MoonPhase.name(at: day(2024, 4, 15, 19)) == .firstQuarter, "a known first quarter reads as such")
        expect((3...4).contains(MoonPhase.daysUntilFull(at: day(2024, 4, 20))), "days to the next full moon count down")
        expect(MoonPhase.age(at: Date(timeIntervalSince1970: 0)) >= 0, "dates before the reference still give an age")

        // Countdown
        let now = day(2026, 12, 9)
        let newYear = NotchCountdown.target(title: nil, timestamp: 0, now: now, calendar: utc)
        expect(newYear.title == "New Year" && NotchCountdown.days(from: now, to: newYear.date, calendar: utc) == 23,
               "with no date set it counts to the next New Year")
        let trip = NotchCountdown.target(title: "  Trip ", timestamp: day(2026, 12, 20, 0).timeIntervalSince1970,
                                         now: now, calendar: utc)
        expect(trip.title == "Trip" && NotchCountdown.days(from: now, to: trip.date, calendar: utc) == 11,
               "a chosen day counts calendar days, title trimmed")
        expect(NotchCountdown.days(from: now, to: day(2026, 12, 9, 23), calendar: utc) == 0, "later today is today")
        expect(NotchCountdown.days(from: now, to: day(2026, 12, 1), calendar: utc) == -8, "a past day is negative")
        expect(NotchCountdown.target(title: "", timestamp: 1, now: now, calendar: utc).title == "Countdown",
               "an unnamed date still has a title")

        // Water
        let today = NotchWaterLog.dayKey(now, calendar: utc)
        expect(today == "2026-12-09", "the day key is the calendar day")
        expect(NotchWaterLog.count(stored: "2026-12-09|3", today: today) == 3, "today's glasses read back")
        expect(NotchWaterLog.count(stored: "2026-12-08|5", today: today) == 0, "yesterday's glasses start over")
        expect(NotchWaterLog.count(stored: "junk", today: today) == 0 && NotchWaterLog.count(stored: nil, today: today) == 0,
               "a bad or missing log is zero")
        expect(NotchWaterLog.encode(count: 4, day: today) == "2026-12-09|4", "the log encodes day and count")
        expect(NotchWaterLog.reminderDue(count: 2, goal: 8, hour: 14), "short of the goal by day, it reminds")
        expect(!NotchWaterLog.reminderDue(count: 8, goal: 8, hour: 14), "a met goal stays quiet")
        expect(!NotchWaterLog.reminderDue(count: 0, goal: 8, hour: 23) && !NotchWaterLog.reminderDue(count: 0, goal: 8, hour: 7),
               "nights stay quiet")

        // Claude stream
        expect(ClaudeStream.event(fromDataLine: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#)
               == .text("Hi"), "a text delta carries its text")
        expect(ClaudeStream.event(fromDataLine: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"x"}}"#)
               == .other, "thinking is not shown")
        expect(ClaudeStream.event(fromDataLine: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#)
               == .stop(reason: "refusal"), "a refusal stop is seen")
        expect(ClaudeStream.event(fromDataLine: #"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback"}}"#)
               == .fallback, "a fallback block is seen")
        expect(ClaudeStream.event(fromDataLine: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
               == .error("Overloaded"), "a stream error carries its message")
        expect(ClaudeStream.event(fromDataLine: "event: ping") == nil, "event lines are skipped")
        let history = ClaudeStream.history([
            (role: "user", text: "a"), (role: "assistant", text: ""),     // failed: dropped
            (role: "user", text: "b"), (role: "assistant", text: "B"),
            (role: "user", text: "c"),
        ])
        expect(history.map(\.text) == ["b", "B", "c"], "unanswered turns drop and the question comes last")
        let long = (0..<20).flatMap { [(role: "user", text: "q\($0)"), (role: "assistant", text: "a\($0)")] }
            + [(role: "user", text: "now")]
        let trimmed = ClaudeStream.history(long, limit: 6)
        expect(trimmed.first?.role == "user" && trimmed.last?.text == "now" && trimmed.count <= 6,
               "a long conversation keeps its last turns, starting with the person")
        let body = (try? JSONSerialization.jsonObject(with: ClaudeStream.body(history: [(role: "user", text: "hi")]))) as? [String: Any]
        expect(body?["model"] as? String == "claude-opus-5-5" && body?["stream"] as? Bool == true
               && body?["thinking"] == nil && body?["temperature"] == nil,
               "the request streams on Opus 5.5 without sampling or thinking settings")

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
