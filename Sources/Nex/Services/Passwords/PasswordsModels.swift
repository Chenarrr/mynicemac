import Foundation

/// The slice of Bitwarden's JSON Nex reads. Older Vaultwarden answers in
/// PascalCase and newer servers in camelCase, so the decoder lowercases the
/// first letter of every key before matching.
enum PasswordsJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { path in
            let last = path.last!.stringValue
            guard let first = last.first, first.isUppercase else { return AnyKey(last) }
            return AnyKey(first.lowercased() + last.dropFirst())
        }
        return decoder
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

struct PreloginResponse: Decodable {
    let kdf: Int
    let kdfIterations: Int
    let kdfMemory: Int?
    let kdfParallelism: Int?

    var params: KDFParams {
        KDFParams(kdf: kdf, iterations: kdfIterations, memory: kdfMemory, parallelism: kdfParallelism)
    }
}

/// The identity server's answer to a password or refresh grant. OAuth fields
/// are snake_case, Bitwarden's own are PascalCase; the strategy above turns
/// the latter into camelCase.
struct TokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?
    let key: String?
    let privateKey: String?
    let kdf: Int?
    let kdfIterations: Int?
    let kdfMemory: Int?
    let kdfParallelism: Int?
    let twoFactorToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case key, privateKey, kdf, kdfIterations, kdfMemory, kdfParallelism, twoFactorToken
    }
}

struct SyncResponse: Decodable {
    let profile: SyncProfile
    let folders: [SyncFolder]?
    let ciphers: [SyncCipher]?
}

struct SyncProfile: Decodable {
    let id: String
    let email: String
    let key: String?
    let privateKey: String?
}

struct SyncFolder: Decodable {
    let id: String
    let name: String
}

struct SyncCipher: Decodable {
    let id: String
    let organizationId: String?
    let folderId: String?
    let type: Int
    let name: String
    let notes: String?
    let favorite: Bool?
    let reprompt: Int?
    let login: SyncLogin?
    let key: String?
    let revisionDate: String?
    let deletedDate: String?

    static let loginType = 1
}

struct SyncLogin: Decodable {
    let username: String?
    let password: String?
    let totp: String?
    let uris: [SyncLoginURI]?
}

struct SyncLoginURI: Decodable {
    let uri: String?
    let match: Int?
}

/// What is sent to make a new login item. Every string is an EncString.
struct CipherRequest: Encodable {
    struct Login: Encodable {
        let username: String?
        let password: String?
        let totp: String?
        let uris: [URI]
    }
    struct URI: Encodable {
        let uri: String
        let match: Int?
    }

    let type = SyncCipher.loginType
    let name: String
    let notes: String?
    let favorite = false
    let reprompt = 0
    let folderId: String?
    let organizationId: String?
    let login: Login
}

// MARK: - Decrypted

/// A login as the person sees it. Plaintext lives here only while the vault
/// is unlocked; the store drops every item when it locks.
struct PasswordItem: Identifiable, Hashable {
    let id: String
    let name: String
    let username: String
    let password: String
    let totp: String?
    let uris: [PasswordURI]
    let folderID: String?
    let favorite: Bool
    let reprompt: Bool
    let isOrganization: Bool
    /// Its secrets live in another app (1Password) and are asked for on use.
    var external = false

    var hosts: [String] {
        uris.compactMap { entry in
            let text = entry.uri.contains("://") ? entry.uri : "https://" + entry.uri
            return URL(string: text)?.host?.lowercased()
        }
    }
}

struct PasswordURI: Hashable {
    let uri: String
    let match: URIMatchType?
}

struct PasswordFolder: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Turns the encrypted sync answer into items, field by field. Shared
/// (organization) ciphers need keys Nex does not hold yet, so they are
/// listed by name only, with nothing behind them.
enum PasswordsDecryptor {
    static func items(from sync: SyncResponse, userKey: SymmetricKey64) -> [PasswordItem] {
        (sync.ciphers ?? []).compactMap { cipher in
            guard cipher.type == SyncCipher.loginType, cipher.deletedDate == nil else { return nil }
            if cipher.organizationId != nil {
                return PasswordItem(id: cipher.id, name: "", username: "", password: "", totp: nil,
                                    uris: [], folderID: cipher.folderId, favorite: cipher.favorite ?? false,
                                    reprompt: false, isOrganization: true)
            }
            // Newer servers give each item its own key, protected under the
            // user key; older ones encrypt fields under the user key directly.
            var key = userKey
            if let itemKeyText = cipher.key,
               let protected = EncString(parsing: itemKeyText),
               let itemKeyBytes = try? PasswordsCrypto.decrypt(protected, with: userKey),
               let itemKey = SymmetricKey64(bytes: itemKeyBytes) {
                key = itemKey
            }
            let decrypt: (String?) -> String = { text in
                guard let text else { return "" }
                return (try? PasswordsCrypto.decryptString(text, with: key)) ?? ""
            }
            let uris = (cipher.login?.uris ?? []).compactMap { entry -> PasswordURI? in
                let uri = decrypt(entry.uri)
                guard !uri.isEmpty else { return nil }
                return PasswordURI(uri: uri, match: entry.match.flatMap(URIMatchType.init(rawValue:)))
            }
            let totp = decrypt(cipher.login?.totp)
            return PasswordItem(id: cipher.id,
                                name: decrypt(cipher.name),
                                username: decrypt(cipher.login?.username),
                                password: decrypt(cipher.login?.password),
                                totp: totp.isEmpty ? nil : totp,
                                uris: uris,
                                folderID: cipher.folderId,
                                favorite: cipher.favorite ?? false,
                                reprompt: (cipher.reprompt ?? 0) != 0,
                                isOrganization: false)
        }
    }

    static func folders(from sync: SyncResponse, userKey: SymmetricKey64) -> [PasswordFolder] {
        (sync.folders ?? []).map { folder in
            PasswordFolder(id: folder.id,
                           name: (try? PasswordsCrypto.decryptString(folder.name, with: userKey)) ?? "")
        }
    }

    /// The reverse: a new login, every field encrypted under the user key.
    static func request(name: String, username: String, password: String,
                        uri: String?, totp: String?, userKey: SymmetricKey64) throws -> CipherRequest {
        func encrypt(_ text: String?) throws -> String? {
            guard let text, !text.isEmpty else { return nil }
            return try PasswordsCrypto.encryptString(text, with: userKey)
        }
        let uris = try [uri].compactMap { $0 }.filter { !$0.isEmpty }
            .map { CipherRequest.URI(uri: try PasswordsCrypto.encryptString($0, with: userKey), match: nil) }
        return CipherRequest(name: try PasswordsCrypto.encryptString(name, with: userKey),
                             notes: nil,
                             folderId: nil,
                             organizationId: nil,
                             login: CipherRequest.Login(username: try encrypt(username),
                                                        password: try encrypt(password),
                                                        totp: try encrypt(totp),
                                                        uris: uris))
    }
}
