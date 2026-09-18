import Foundation
import LocalAuthentication
import Security

/// The keychain side of the vault: tokens, the protected user key, and, only
/// when Touch ID is on, the raw user key behind a biometric lock. Nothing
/// here is ever written to UserDefaults or to disk in the open.
enum PasswordsSecrets {
    enum Item: String, CaseIterable {
        case accessToken, refreshToken, protectedUserKey, twoFactorRemember, biometricUserKey
    }

    /// Dev and official builds sign differently, so they keep separate items
    /// rather than prompting each other for access.
    private static var service: String {
        (Bundle.main.bundleIdentifier ?? "com.nex.app") + ".passwords"
    }

    static func read(_ item: Item, context: LAContext? = nil) -> Data? {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: item.rawValue,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        if item == .biometricUserKey {
            query[kSecUseDataProtectionKeychain] = true
            if let context { query[kSecUseAuthenticationContext] = context }
        }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    static func readString(_ item: Item) -> String? {
        read(item).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Replaces the item; nil removes it. Returns the keychain's verdict so
    /// the Touch ID toggle can explain a refusal (an ad-hoc build has no
    /// data-protection keychain).
    @discardableResult
    static func write(_ data: Data?, to item: Item) -> OSStatus {
        var base: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: item.rawValue,
        ]
        if item == .biometricUserKey { base[kSecUseDataProtectionKeychain] = true }
        SecItemDelete(base as CFDictionary)
        guard let data else { return errSecSuccess }
        var attributes = base
        attributes[kSecValueData] = data
        if item == .biometricUserKey {
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, nil
            ) else { return errSecParam }
            attributes[kSecAttrAccessControl] = access
        } else {
            attributes[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    @discardableResult
    static func write(_ text: String?, to item: Item) -> OSStatus {
        write(text.map { Data($0.utf8) }, to: item)
    }

    static func removeAll() {
        for item in Item.allCases { write(nil as Data?, to: item) }
    }

    /// Whether this Mac can unlock with Touch ID at all.
    static var biometricsAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }
}
