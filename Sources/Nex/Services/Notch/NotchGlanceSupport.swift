import Foundation

// Pure helpers behind the notch's glance cards and its Ask page: no AppKit,
// no network, so the test harness can pin each one down.
//
// ponytail: English only, like the rest of what this fork adds.

// MARK: - Moon

/// Tonight's moon, worked out from the date alone: how far into the
/// synodic month it is, how much of it is lit, and what that phase is
/// called. Good to well under a day, which is all a glance needs.
enum MoonPhase {
    /// Mean length of one cycle, new moon to new moon, in days.
    static let synodicMonth = 29.530588853
    /// A new moon to count from: 6 January 2000, 18:14 UTC.
    static let referenceNewMoon = Date(timeIntervalSince1970: 947_182_440)

    enum Name: String, CaseIterable {
        case new = "New moon"
        case waxingCrescent = "Waxing crescent"
        case firstQuarter = "First quarter"
        case waxingGibbous = "Waxing gibbous"
        case full = "Full moon"
        case waningGibbous = "Waning gibbous"
        case lastQuarter = "Last quarter"
        case waningCrescent = "Waning crescent"

        var symbol: String {
            switch self {
            case .new: "moonphase.new.moon"
            case .waxingCrescent: "moonphase.waxing.crescent"
            case .firstQuarter: "moonphase.first.quarter"
            case .waxingGibbous: "moonphase.waxing.gibbous"
            case .full: "moonphase.full.moon"
            case .waningGibbous: "moonphase.waning.gibbous"
            case .lastQuarter: "moonphase.last.quarter"
            case .waningCrescent: "moonphase.waning.crescent"
            }
        }
    }

    /// Days since the last new moon, 0 up to one synodic month.
    static func age(at date: Date) -> Double {
        let days = date.timeIntervalSince(referenceNewMoon) / 86_400
        let age = days.truncatingRemainder(dividingBy: synodicMonth)
        return age < 0 ? age + synodicMonth : age
    }

    /// The lit share of the disc: 0 at new moon, 1 at full.
    static func illumination(at date: Date) -> Double {
        (1 - cos(2 * .pi * age(at: date) / synodicMonth)) / 2
    }

    /// One of the eight named phases, each centred on its moment.
    static func name(at date: Date) -> Name {
        let index = Int((age(at: date) / synodicMonth * 8).rounded()) % 8
        return Name.allCases[index]
    }

    /// Whole days until the next full moon; 0 on the night itself.
    static func daysUntilFull(at date: Date) -> Int {
        let age = age(at: date)
        let full = synodicMonth / 2
        let left = age <= full ? full - age : synodicMonth - age + full
        return Int(left.rounded())
    }
}

// MARK: - Countdown

/// The countdown card's target: a day the person named, or the next New
/// Year's Day while none is set.
enum NotchCountdown {
    struct Target: Equatable {
        let title: String
        let date: Date
    }

    /// `timestamp` 0 means nothing was chosen.
    static func target(title: String?, timestamp: Double, now: Date, calendar: Calendar) -> Target {
        guard timestamp > 0 else {
            return Target(title: "New Year", date: nextNewYear(after: now, calendar: calendar))
        }
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Target(title: name.isEmpty ? "Countdown" : name, date: Date(timeIntervalSince1970: timestamp))
    }

    static func nextNewYear(after now: Date, calendar: Calendar) -> Date {
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
    }

    /// Calendar days from today to the target's day: 0 on the day, negative
    /// once it has gone by.
    static func days(from now: Date, to target: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                to: calendar.startOfDay(for: target)).day ?? 0
    }
}

// MARK: - Water

/// Glasses of water today, kept as "day|count" so a new day starts at zero
/// without anything having to run at midnight.
enum NotchWaterLog {
    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func count(stored: String?, today: String) -> Int {
        guard let stored else { return 0 }
        let parts = stored.split(separator: "|")
        guard parts.count == 2, parts[0] == today, let count = Int(parts[1]) else { return 0 }
        return max(0, count)
    }

    static func encode(count: Int, day: String) -> String { "\(day)|\(max(0, count))" }

    /// Whether a reminder may speak: in waking hours and short of the goal.
    /// The timer that asks restarts with every glass, so the interval itself
    /// needs no check here.
    static func reminderDue(count: Int, goal: Int, hour: Int) -> Bool {
        (8..<22).contains(hour) && count < goal
    }
}

// MARK: - Claude stream

/// What one `data:` line of the Messages API's server-sent events means to
/// the Ask page. Only text is shown; thinking and other blocks pass by.
enum ClaudeStreamEvent: Equatable {
    case text(String)
    /// The message is done, with why it stopped.
    case stop(reason: String?)
    /// A refusal handed the turn to the fallback model; the text so far stays.
    case fallback
    case error(String)
    case other
}

enum ClaudeStream {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    static let model = "claude-opus-5-5"
    /// Server-side refusal fallbacks, routed by category.
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    static let system = """
    You answer questions typed into a small panel at the top of a Mac's screen. \
    Answer directly and briefly: a few sentences or a short list, unless asked for more. \
    Plain text; light Markdown such as **bold** and `code` is fine.
    """

    static func event(fromDataLine line: String) -> ClaudeStreamEvent? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let data = payload.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String else { return nil }
        switch type {
        case "content_block_delta":
            guard let delta = object["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return .other }
            return .text(text)
        case "content_block_start":
            let block = object["content_block"] as? [String: Any]
            return block?["type"] as? String == "fallback" ? .fallback : .other
        case "message_delta":
            let delta = object["delta"] as? [String: Any]
            return .stop(reason: delta?["stop_reason"] as? String)
        case "error":
            let error = object["error"] as? [String: Any]
            return .error(error?["message"] as? String ?? "Claude sent an error.")
        default:
            return .other
        }
    }

    /// The request body: a short system prompt, the conversation as plain
    /// text turns, streamed, at low effort for quick answers.
    static func body(history: [(role: String, text: String)], maxTokens: Int = 16_000) -> Data {
        let object: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "system": system,
            "output_config": ["effort": "low"],
            "fallbacks": "default",
            "messages": history.map { ["role": $0.role, "content": $0.text] },
        ]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    /// The last turns that still make a valid conversation: user and
    /// assistant alternating, starting with the user, ending with the
    /// question being asked. Turns whose answer never came are left out.
    static func history(_ turns: [(role: String, text: String)], limit: Int = 12) -> [(role: String, text: String)] {
        var pairs: [[(role: String, text: String)]] = []
        var index = 0
        while index < turns.count {
            let turn = turns[index]
            if turn.role == "user", index + 1 < turns.count, turns[index + 1].role == "assistant" {
                let answer = turns[index + 1]
                if !answer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pairs.append([turn, answer])
                }
                index += 2
            } else if turn.role == "user", index == turns.count - 1 {
                pairs.append([turn])
                index += 1
            } else {
                index += 1
            }
        }
        return Array(pairs.flatMap { $0 }.suffix(limit))
            .drop { $0.role != "user" }
            .map { $0 }
    }

    /// Words for a request the API turned down.
    static func errorMessage(status: Int, body: Data) -> String {
        switch status {
        case 401, 403: return "The API key was not accepted. Check it in Settings › Notch › Ask Claude."
        case 429: return "Too many requests for this key right now. Try again in a moment."
        case 529: return "Claude is busy right now. Try again in a moment."
        default: break
        }
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let message = (object?["error"] as? [String: Any])?["message"] as? String
        return message.map { "Claude: \($0)" } ?? "Claude answered with HTTP \(status)."
    }
}
