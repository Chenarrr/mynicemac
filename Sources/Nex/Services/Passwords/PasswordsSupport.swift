import CryptoKit
import Foundation

/// Bitwarden's encrypted string: `"<type>.<iv>|<ciphertext>|<mac>"`, every
/// part base64. Type 2 is AES-256-CBC with an HMAC-SHA256 over iv and
/// ciphertext, which is what every field in a modern vault uses.
struct EncString: Equatable {
    let type: Int
    let iv: Data
    let ciphertext: Data
    let mac: Data?

    static let aesCBC256HmacSHA256 = 2

    init(type: Int, iv: Data, ciphertext: Data, mac: Data?) {
        self.type = type
        self.iv = iv
        self.ciphertext = ciphertext
        self.mac = mac
    }

    init?(parsing text: String) {
        guard let dot = text.firstIndex(of: "."),
              let type = Int(text[..<dot]) else { return nil }
        let parts = text[text.index(after: dot)...].split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let iv = Data(base64Encoded: String(parts[0])),
              let ciphertext = Data(base64Encoded: String(parts[1]))
        else { return nil }
        var mac: Data?
        if parts.count == 3 {
            guard let parsed = Data(base64Encoded: String(parts[2])) else { return nil }
            mac = parsed
        }
        guard type != Self.aesCBC256HmacSHA256 || mac != nil else { return nil }
        self.init(type: type, iv: iv, ciphertext: ciphertext, mac: mac)
    }

    var serialized: String {
        var text = "\(type).\(iv.base64EncodedString())|\(ciphertext.base64EncodedString())"
        if let mac { text += "|\(mac.base64EncodedString())" }
        return text
    }
}

/// How a saved URI is compared with the page in front, Bitwarden's numbering.
enum URIMatchType: Int, Codable {
    case domain = 0, host = 1, startsWith = 2, exact = 3, regex = 4, never = 5
}

/// Decides which saved logins belong to the app or site in front.
enum PasswordsURIMatcher {
    /// Whether one saved URI covers `target`. `nil` match means the account
    /// default, which Bitwarden treats as the base domain.
    static func matches(uri: String, match: URIMatchType?, target: URL) -> Bool {
        let match = match ?? .domain
        let text = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        switch match {
        case .never:
            return false
        case .regex:
            guard let expression = regex(for: text) else { return false }
            let string = target.absoluteString
            return expression.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil
        case .startsWith:
            return target.absoluteString.lowercased().hasPrefix(normalizedWeb(text)?.absoluteString.lowercased() ?? text.lowercased())
        case .exact:
            guard let saved = normalizedWeb(text) else { return false }
            return trimmedSlash(saved.absoluteString).lowercased() == trimmedSlash(target.absoluteString).lowercased()
        case .host:
            guard let saved = normalizedWeb(text), let savedHost = saved.host?.lowercased(),
                  let targetHost = target.host?.lowercased() else { return false }
            return savedHost == targetHost && port(of: saved) == port(of: target)
        case .domain:
            guard let saved = normalizedWeb(text), let savedHost = saved.host?.lowercased(),
                  let targetHost = target.host?.lowercased() else { return false }
            return baseDomain(of: savedHost) == baseDomain(of: targetHost)
        }
    }

    /// `example.co.uk` from `login.example.co.uk`. A short list of second
    /// level names under two-letter countries covers the common cases;
    /// addresses and single labels compare whole.
    static func baseDomain(of host: String) -> String {
        let trimmed = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = trimmed.split(separator: ".").map(String.init)
        guard labels.count > 2, !isIPAddress(trimmed) else { return trimmed }
        let last = labels[labels.count - 1]
        let secondLast = labels[labels.count - 2]
        let countryCode = last.count == 2
        let publicSecondLevels: Set<String> = ["co", "com", "org", "net", "gov", "edu", "ac", "or", "ne"]
        if countryCode, publicSecondLevels.contains(secondLast) {
            return labels.suffix(3).joined(separator: ".")
        }
        return labels.suffix(2).joined(separator: ".")
    }

    /// How well a login fits the page in front: matching URIs count most, a
    /// name that reads like the app counts a little, nothing counts zero.
    static func score(name: String,
                      uris: [(uri: String, match: URIMatchType?)],
                      appName: String?,
                      url: URL?) -> Int {
        var score = 0
        if let url {
            for entry in uris where matches(uri: entry.uri, match: entry.match, target: url) {
                score += 10
                break
            }
        }
        if let appName = appName?.lowercased(), appName.count >= 3 {
            if name.lowercased().contains(appName) { score += 3 }
            for entry in uris where entry.uri.lowercased().contains(appName) {
                score += 2
                break
            }
        }
        return score
    }

    // MARK: helpers

    private static func normalizedWeb(_ text: String) -> URL? {
        let candidate = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: candidate), url.host != nil else { return nil }
        return url
    }

    private static func port(of url: URL) -> Int {
        if let port = url.port { return port }
        return url.scheme?.lowercased() == "http" ? 80 : 443
    }

    private static func trimmedSlash(_ text: String) -> String {
        text.hasSuffix("/") ? String(text.dropLast()) : text
    }

    private static func isIPAddress(_ host: String) -> Bool {
        host.allSatisfy { $0.isNumber || $0 == "." } || host.contains(":")
    }

    private static let regexLock = NSLock()
    nonisolated(unsafe) private static var regexCache: [String: NSRegularExpression] = [:]

    private static func regex(for pattern: String) -> NSRegularExpression? {
        regexLock.lock()
        defer { regexLock.unlock() }
        if let cached = regexCache[pattern] { return cached }
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        regexCache[pattern] = expression
        return expression
    }
}

/// When the vault locks on its own.
enum PasswordsLockPolicy {
    enum Event { case screenLocked, willSleep }

    /// `timeoutMinutes` 0 means never on time alone. A picker on screen is
    /// someone using the vault, whatever the clock says.
    static func shouldLock(lastActivity: Date, now: Date, timeoutMinutes: Int, panelVisible: Bool = false) -> Bool {
        guard timeoutMinutes > 0, !panelVisible else { return false }
        return now.timeIntervalSince(lastActivity) >= TimeInterval(timeoutMinutes) * 60
    }

    static func locks(on event: Event, lockOnSleep: Bool, lockOnScreenLock: Bool) -> Bool {
        switch event {
        case .screenLocked: lockOnScreenLock
        case .willSleep: lockOnSleep
        }
    }
}

enum PasswordsClipboardPolicy {
    /// A copied secret leaves the clipboard on its own after this long.
    static let clearAfter: TimeInterval = 30
}

/// RFC 4648 base32, the alphabet authenticator secrets are written in.
enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    private static let values: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, character) in alphabet.enumerated() { map[character] = UInt8(index) }
        return map
    }()

    /// Lowercase, spaces and missing padding are all accepted; anything
    /// outside the alphabet is not.
    static func decode(_ text: String) -> Data? {
        let cleaned = text.uppercased().filter { $0 != "=" && $0 != " " && $0 != "-" }
        var bits = 0
        var buffer: UInt32 = 0
        var output = Data()
        for character in cleaned {
            guard let value = values[character] else { return nil }
            buffer = (buffer << 5) | UInt32(value)
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((buffer >> UInt32(bits)) & 0xFF))
            }
        }
        return output
    }
}

/// RFC 6238 one-time codes, plus the `otpauth://` form Bitwarden stores.
enum TOTPGenerator {
    enum Algorithm: String { case sha1 = "SHA1", sha256 = "SHA256", sha512 = "SHA512" }

    struct Params: Equatable {
        var secret: Data
        var digits: Int = 6
        var period: Int = 30
        var algorithm: Algorithm = .sha1
    }

    /// A bare base32 secret or an `otpauth://totp/...?secret=...` URI.
    static func parse(_ text: String) -> Params? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("otpauth://") else {
            guard let secret = Base32.decode(trimmed), !secret.isEmpty else { return nil }
            return Params(secret: secret)
        }
        guard let components = URLComponents(string: trimmed),
              let items = components.queryItems,
              let secretText = items.first(where: { $0.name.lowercased() == "secret" })?.value,
              let secret = Base32.decode(secretText), !secret.isEmpty
        else { return nil }
        var params = Params(secret: secret)
        if let digits = items.first(where: { $0.name.lowercased() == "digits" })?.value.flatMap(Int.init),
           (6...10).contains(digits) {
            params.digits = digits
        }
        if let period = items.first(where: { $0.name.lowercased() == "period" })?.value.flatMap(Int.init),
           period > 0 {
            params.period = period
        }
        if let algorithm = items.first(where: { $0.name.lowercased() == "algorithm" })?.value
            .flatMap({ Algorithm(rawValue: $0.uppercased()) }) {
            params.algorithm = algorithm
        }
        return params
    }

    static func code(_ params: Params, at date: Date) -> String {
        let counter = UInt64(max(0, date.timeIntervalSince1970)) / UInt64(params.period)
        var message = Data(count: 8)
        for index in 0..<8 {
            message[7 - index] = UInt8((counter >> (8 * UInt64(index))) & 0xFF)
        }
        let key = SymmetricKey(data: params.secret)
        let digest: Data
        switch params.algorithm {
        case .sha1: digest = Data(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: digest = Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: digest = Data(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(digest[digest.count - 1] & 0x0F)
        let truncated = (UInt32(digest[offset] & 0x7F) << 24)
            | (UInt32(digest[offset + 1]) << 16)
            | (UInt32(digest[offset + 2]) << 8)
            | UInt32(digest[offset + 3])
        let modulus = UInt32(pow(10, Double(params.digits)))
        let value = truncated % modulus
        return String(format: "%0\(params.digits)d", value)
    }

    static func secondsRemaining(period: Int, at date: Date) -> Int {
        let elapsed = Int(date.timeIntervalSince1970) % period
        return period - elapsed
    }
}
