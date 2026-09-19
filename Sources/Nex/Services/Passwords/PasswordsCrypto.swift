import CommonCrypto
import CryptoKit
import Foundation
import Security

enum PasswordsError: Error, Equatable {
    case unsupportedKDF(String)
    case unsupportedEncType(Int)
    case macMismatch
    case cryptoFailure
    case malformedResponse
    case unauthorized
    case invalidGrant(String)
    case http(Int)
    case locked
    case network(String)
}

/// How the master password becomes the master key. Argon2id accounts are
/// recognised and refused for now: the derivation needs its own
/// implementation, and a wrong guess would only produce a wrong key.
struct KDFParams: Codable, Equatable {
    var kdf: Int
    var iterations: Int
    var memory: Int?
    var parallelism: Int?

    static let pbkdf2 = 0
    static let argon2id = 1

    var isSupported: Bool { kdf == Self.pbkdf2 }
}

/// A 64-byte Bitwarden symmetric key: the first half encrypts, the second
/// authenticates.
struct SymmetricKey64: Equatable {
    let enc: Data
    let mac: Data

    init?(bytes: Data) {
        guard bytes.count == 64 else { return nil }
        enc = bytes.prefix(32)
        mac = bytes.suffix(32)
    }

    init(enc: Data, mac: Data) {
        self.enc = enc
        self.mac = mac
    }

    var bytes: Data { enc + mac }
}

/// Bitwarden's key hierarchy and its one cipher, over the system's own
/// CommonCrypto and CryptoKit. Nothing custom: a vault Nex writes is one the
/// official clients read.
enum PasswordsCrypto {
    // MARK: - Key derivation

    static func pbkdf2(password: Data, salt: Data, iterations: Int, length: Int = 32) throws -> Data {
        var derived = Data(count: length)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            password.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                         passwordBytes.baseAddress?.assumingMemoryBound(to: Int8.self),
                                         password.count,
                                         saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                         salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                         UInt32(iterations),
                                         derivedBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                         length)
                }
            }
        }
        guard status == kCCSuccess else { throw PasswordsError.cryptoFailure }
        return derived
    }

    /// What every Bitwarden client demands of a master password. A shorter
    /// one is accepted by the server but then refused at the login screen of
    /// the web vault and the phone apps, which locks the account out of
    /// everything except the client that made it.
    static let minimumMasterPasswordLength = 8

    /// The email is the salt, lowercased and trimmed the way every client
    /// does, so the same password gives the same key everywhere.
    static func normalizedEmail(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func masterKey(password: String, email: String, kdf: KDFParams) throws -> Data {
        guard kdf.isSupported else { throw PasswordsError.unsupportedKDF("argon2id") }
        return try pbkdf2(password: Data(password.utf8),
                          salt: Data(normalizedEmail(email).utf8),
                          iterations: max(1, kdf.iterations))
    }

    /// What the server gets instead of the password: one more round with the
    /// roles swapped, base64.
    static func masterPasswordHash(masterKey: Data, password: String) throws -> String {
        try pbkdf2(password: masterKey, salt: Data(password.utf8), iterations: 1).base64EncodedString()
    }

    /// The master key stretched to 64 bytes with HKDF-Expand, "enc" and
    /// "mac" as the info strings, exactly as the clients do.
    static func stretch(masterKey: Data) -> SymmetricKey64 {
        let prk = SymmetricKey(data: masterKey)
        let enc = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("enc".utf8), outputByteCount: 32)
        let mac = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("mac".utf8), outputByteCount: 32)
        return SymmetricKey64(enc: enc.withUnsafeBytes { Data($0) },
                              mac: mac.withUnsafeBytes { Data($0) })
    }

    // MARK: - The cipher

    static func decrypt(_ enc: EncString, with key: SymmetricKey64) throws -> Data {
        guard enc.type == EncString.aesCBC256HmacSHA256 else {
            throw PasswordsError.unsupportedEncType(enc.type)
        }
        guard let mac = enc.mac else { throw PasswordsError.macMismatch }
        let computed = hmac(key: key.mac, data: enc.iv + enc.ciphertext)
        guard constantTimeEqual(computed, mac) else { throw PasswordsError.macMismatch }
        return try aesCBC(operation: CCOperation(kCCDecrypt), key: key.enc, iv: enc.iv, data: enc.ciphertext)
    }

    static func decryptString(_ text: String, with key: SymmetricKey64) throws -> String {
        guard let enc = EncString(parsing: text) else { throw PasswordsError.malformedResponse }
        let plain = try decrypt(enc, with: key)
        guard let string = String(data: plain, encoding: .utf8) else { throw PasswordsError.cryptoFailure }
        return string
    }

    /// `iv` is only ever passed by tests; a real write draws a fresh one.
    static func encrypt(_ plain: Data, with key: SymmetricKey64, iv: Data? = nil) throws -> EncString {
        let iv = try iv ?? randomBytes(16)
        let ciphertext = try aesCBC(operation: CCOperation(kCCEncrypt), key: key.enc, iv: iv, data: plain)
        let mac = hmac(key: key.mac, data: iv + ciphertext)
        return EncString(type: EncString.aesCBC256HmacSHA256, iv: iv, ciphertext: ciphertext, mac: mac)
    }

    static func encryptString(_ text: String, with key: SymmetricKey64) throws -> String {
        try encrypt(Data(text.utf8), with: key).serialized
    }

    static func aesCBC(operation: CCOperation, key: Data, iv: Data, data: Data) throws -> Data {
        guard key.count == kCCKeySizeAES256, iv.count == kCCBlockSizeAES128 else {
            throw PasswordsError.cryptoFailure
        }
        let capacity = data.count + kCCBlockSizeAES128
        var output = Data(count: capacity)
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                keyBytes.baseAddress, key.count, ivBytes.baseAddress,
                                dataBytes.baseAddress, data.count,
                                outputBytes.baseAddress, capacity, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw PasswordsError.cryptoFailure }
        return output.prefix(moved)
    }

    static func hmac(key: Data, data: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
    }

    /// Compares every byte, so a wrong MAC takes as long to reject as a
    /// nearly right one.
    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) { difference |= a ^ b }
        return difference == 0
    }

    static func randomBytes(_ count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw PasswordsError.cryptoFailure }
        return bytes
    }

    /// A generated password: letters, digits and a few symbols, drawn from
    /// the system's random source with no modulo bias worth the name.
    static func generatedPassword(length: Int = 20) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%&*-_=+")
        var result = ""
        while result.count < length {
            guard let bytes = try? randomBytes(length) else { break }
            for byte in bytes where result.count < length {
                // Reject the tail of the byte range so every symbol is equally likely.
                let limit = 256 - (256 % alphabet.count)
                if Int(byte) < limit { result.append(alphabet[Int(byte) % alphabet.count]) }
            }
        }
        return result
    }
}
