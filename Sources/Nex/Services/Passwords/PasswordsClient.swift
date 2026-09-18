import Foundation

/// Where the identity and API servers live. Self-hosted Vaultwarden serves
/// both under one host; bitwarden.com splits them across subdomains.
struct PasswordsServer: Equatable {
    let base: URL

    init?(text: String) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { trimmed = "https://vault.bitwarden.com" }
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed), url.host != nil else { return nil }
        base = url
    }

    private var isBitwardenCloud: Bool {
        let host = base.host?.lowercased() ?? ""
        return host == "vault.bitwarden.com" || host == "bitwarden.com" || host == "vault.bitwarden.eu"
    }

    var identity: URL {
        guard isBitwardenCloud else { return base.appendingPathComponent("identity") }
        return URL(string: base.host!.hasSuffix(".eu") ? "https://identity.bitwarden.eu" : "https://identity.bitwarden.com")!
    }

    var api: URL {
        guard isBitwardenCloud else { return base.appendingPathComponent("api") }
        return URL(string: base.host!.hasSuffix(".eu") ? "https://api.bitwarden.eu" : "https://api.bitwarden.com")!
    }
}

enum TokenResult {
    case success(TokenResponse)
    /// Bitwarden's provider numbers: 0 authenticator, 1 email, 3 YubiKey,
    /// 7 WebAuthn. `emailHint` is the masked address when email is offered.
    case twoFactorRequired(providers: [Int], emailHint: String?)
    case newDeviceOTPRequired
}

struct PasswordGrant {
    var email: String
    var masterPasswordHash: String
    var deviceIdentifier: String
    var twoFactorToken: String?
    var twoFactorProvider: Int?
    var twoFactorRemember: Bool = false
    var newDeviceOTP: String?

    var formBody: String {
        var fields: [(String, String)] = [
            ("grant_type", "password"),
            ("username", email),
            ("password", masterPasswordHash),
            ("scope", "api offline_access"),
            ("client_id", "desktop"),
            ("deviceType", "7"),
            ("deviceIdentifier", deviceIdentifier),
            ("deviceName", "macos"),
        ]
        if let twoFactorToken, let twoFactorProvider {
            fields.append(("twoFactorToken", twoFactorToken))
            fields.append(("twoFactorProvider", String(twoFactorProvider)))
            fields.append(("twoFactorRemember", twoFactorRemember ? "1" : "0"))
        }
        if let newDeviceOTP { fields.append(("newDeviceOtp", newDeviceOTP)) }
        return PasswordsClient.formEncode(fields)
    }
}

/// The Bitwarden API, as one stateless value: the store owns tokens and
/// scheduling, this only speaks the protocol.
struct PasswordsClient {
    var session: URLSession = .shared
    let server: PasswordsServer

    static let clientVersion = "2025.1.0"

    func prelogin(email: String) async throws -> KDFParams {
        var request = jsonRequest(server.identity.appendingPathComponent("accounts/prelogin"))
        request.httpBody = try JSONSerialization.data(withJSONObject: ["email": email])
        let (data, response) = try await perform(request)
        guard response.statusCode == 200 else { throw PasswordsError.http(response.statusCode) }
        guard let parsed = try? PasswordsJSON.decoder().decode(PreloginResponse.self, from: data) else {
            throw PasswordsError.malformedResponse
        }
        return parsed.params
    }

    func passwordLogin(_ grant: PasswordGrant) async throws -> TokenResult {
        var request = formRequest(server.identity.appendingPathComponent("connect/token"))
        request.setValue(Self.base64URL(grant.email), forHTTPHeaderField: "Auth-Email")
        request.httpBody = Data(grant.formBody.utf8)
        let (data, response) = try await perform(request)
        switch response.statusCode {
        case 200:
            guard let token = try? PasswordsJSON.decoder().decode(TokenResponse.self, from: data) else {
                throw PasswordsError.malformedResponse
            }
            return .success(token)
        case 400:
            return try Self.interpretGrantFailure(data)
        case 401, 403:
            throw PasswordsError.unauthorized
        default:
            throw PasswordsError.http(response.statusCode)
        }
    }

    /// Asks for the emailed code when email is one of several second factors
    /// (the server sends it on its own only when it is the sole one).
    func sendEmailTwoFactor(email: String, masterPasswordHash: String, deviceIdentifier: String) async throws {
        var request = jsonRequest(server.api.appendingPathComponent("two-factor/send-email-login"))
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": email,
            "masterPasswordHash": masterPasswordHash,
            "deviceIdentifier": deviceIdentifier,
        ])
        let (_, response) = try await perform(request)
        guard (200..<300).contains(response.statusCode) else { throw PasswordsError.http(response.statusCode) }
    }

    /// Makes the account on the server. The protected key is the fresh user
    /// key encrypted under the stretched master key, so the server never
    /// sees anything it could open.
    func register(email: String, name: String, masterPasswordHash: String,
                  protectedKey: String, kdf: KDFParams) async throws {
        var request = jsonRequest(server.identity.appendingPathComponent("accounts/register"))
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": email,
            "name": name,
            "masterPasswordHash": masterPasswordHash,
            "masterPasswordHint": NSNull(),
            "key": protectedKey,
            "kdf": kdf.kdf,
            "kdfIterations": kdf.iterations,
            "keys": NSNull(),
        ] as [String: Any])
        let (data, response) = try await perform(request)
        guard (200..<300).contains(response.statusCode) else {
            let body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
            let message = (body?["message"] ?? body?["Message"]) as? String
                ?? ((body?["errorModel"] ?? body?["ErrorModel"]) as? [String: Any])?["Message"] as? String
            throw PasswordsError.invalidGrant(message ?? "The server refused the new account (\(response.statusCode)).")
        }
    }

    func refresh(refreshToken: String) async throws -> TokenResponse {
        var request = formRequest(server.identity.appendingPathComponent("connect/token"))
        request.httpBody = Data(Self.formEncode([
            ("grant_type", "refresh_token"),
            ("client_id", "desktop"),
            ("refresh_token", refreshToken),
        ]).utf8)
        let (data, response) = try await perform(request)
        switch response.statusCode {
        case 200:
            guard let token = try? PasswordsJSON.decoder().decode(TokenResponse.self, from: data) else {
                throw PasswordsError.malformedResponse
            }
            return token
        case 400, 401:
            throw PasswordsError.unauthorized
        default:
            throw PasswordsError.http(response.statusCode)
        }
    }

    /// The whole vault, still encrypted, byte for byte as the server sent
    /// it: that is what the cache on disk holds.
    func sync(accessToken: String) async throws -> Data {
        var components = URLComponents(url: server.api.appendingPathComponent("sync"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "excludeDomains", value: "true")]
        var request = jsonRequest(components.url!, method: "GET")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await perform(request)
        switch response.statusCode {
        case 200: return data
        case 401: throw PasswordsError.unauthorized
        default: throw PasswordsError.http(response.statusCode)
        }
    }

    func createCipher(_ body: CipherRequest, accessToken: String) async throws {
        var request = jsonRequest(server.api.appendingPathComponent("ciphers"))
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)
        let (_, response) = try await perform(request)
        switch response.statusCode {
        case 200, 201: return
        case 401: throw PasswordsError.unauthorized
        default: throw PasswordsError.http(response.statusCode)
        }
    }

    // MARK: - Requests

    private func jsonRequest(_ url: URL, method: String = "POST") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyCommonHeaders(&request)
        return request
    }

    private func formRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        applyCommonHeaders(&request)
        return request
    }

    /// The headers a desktop client sends, so the server's device list shows
    /// something sensible.
    private func applyCommonHeaders(_ request: inout URLRequest) {
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("7", forHTTPHeaderField: "Device-Type")
        request.setValue("desktop", forHTTPHeaderField: "Bitwarden-Client-Name")
        request.setValue(Self.clientVersion, forHTTPHeaderField: "Bitwarden-Client-Version")
        request.setValue("Nex/\(AppInfo.version) (macOS)", forHTTPHeaderField: "User-Agent")
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PasswordsError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw PasswordsError.malformedResponse }
        return (data, http)
    }

    // MARK: - Pure helpers

    /// A 400 on the token endpoint carries the reason as JSON: a second factor
    /// still to come, a new device to confirm, or a wrong password.
    static func interpretGrantFailure(_ data: Data) throws -> TokenResult {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PasswordsError.invalidGrant("")
        }
        let lower = Dictionary(uniqueKeysWithValues: object.map { ($0.key.lowercased(), $0.value) })
        if let providers = lower["twofactorproviders"] as? [Any] {
            let numbers = providers.compactMap { value -> Int? in
                if let number = value as? Int { return number }
                if let text = value as? String { return Int(text) }
                return nil
            }
            var hint: String?
            if let details = lower["twofactorproviders2"] as? [String: Any],
               let email = details["1"] as? [String: Any] {
                hint = (email["Email"] ?? email["email"]) as? String
            }
            return .twoFactorRequired(providers: numbers, emailHint: hint)
        }
        let description = (lower["error_description"] as? String)
            ?? ((lower["errormodel"] as? [String: Any])?["Message"] as? String)
            ?? ""
        if description.lowercased().contains("new device") {
            return .newDeviceOTPRequired
        }
        throw PasswordsError.invalidGrant(description)
    }

    static func formEncode(_ fields: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }

    static func base64URL(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
