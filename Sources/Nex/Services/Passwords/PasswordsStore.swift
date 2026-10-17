import Foundation
import LocalAuthentication

enum VaultState: Equatable {
    case signedOut
    case locked
    case unlocked
}

enum LoginStep: Equatable {
    case done
    /// Bitwarden provider numbers: 0 authenticator, 1 email.
    case twoFactor(providers: [Int], emailHint: String?)
    case newDeviceOTP
}

/// The vault on this Mac: the account, the encrypted copy on disk, the keys
/// while unlocked, and every call to the server. Plaintext lives in `items`
/// only between unlock and lock.
@MainActor
final class PasswordsStore: ObservableObject {
    static let shared = PasswordsStore()

    @Published private(set) var state: VaultState = .signedOut
    @Published private(set) var items: [PasswordItem] = []
    @Published private(set) var folders: [PasswordFolder] = []
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastSync: Date?
    @Published private(set) var sessionExpired = false
    /// Keychain facts, kept here so no view or launch step ever waits on one.
    @Published private(set) var hasSession = false
    @Published private(set) var hasStoredKey = false

    private var userKey: SymmetricKey64?
    private var pendingLogin: PendingLogin?

    private struct PendingLogin {
        let client: PasswordsClient
        let email: String
        let kdf: KDFParams
        let masterKey: Data
        let masterPasswordHash: String
        var emailCodeSent = false
    }

    private init() {
        let defaults = UserDefaults.standard
        if let interval = defaults.object(forKey: DefaultsKey.passwordsLastSync) as? Double {
            lastSync = Date(timeIntervalSince1970: interval)
        }
        // Never the keychain here. A read can block for as long as the system
        // wants (an access prompt, a busy securityd), and this runs inside the
        // launch sequence: a wait here stops every feature that comes after.
        refreshStoredSecrets()
    }

    /// Reads, off the main thread, the two facts the interface needs about the
    /// keychain: whether a session and a vault key are stored.
    private func refreshStoredSecrets() {
        // Neither of these keeps anything in the keychain: 1Password holds
        // its own secrets, Apple's Passwords app is only opened.
        switch source {
        case .onePassword:
            state = OnePasswordCLI.path == nil ? .signedOut : (state == .unlocked ? .unlocked : .locked)
            return
        case .apple:
            state = .signedOut
            return
        default:
            break
        }
        Task.detached(priority: .utility) {
            let session = PasswordsSecrets.read(.refreshToken) != nil
            let key = PasswordsSecrets.readString(.protectedUserKey) != nil
            await MainActor.run {
                self.hasSession = session
                self.hasStoredKey = key
                if self.state != .unlocked {
                    self.state = (session || key) ? .locked : .signedOut
                }
            }
        }
    }

    // MARK: - Source

    var source: PasswordsSource { PasswordsSource.current() }

    /// Switching closes the open vault; the other source's sign-in, if any,
    /// stays stored for when it is picked again.
    func setSource(_ source: PasswordsSource) {
        let previous = self.source
        guard source != previous else { return }
        // One Bitwarden session at a time: another server means a fresh sign-in.
        if previous.usesBitwarden, source.usesBitwarden { signOut() }
        lock()
        lastError = nil
        UserDefaults.standard.set(source.rawValue, forKey: DefaultsKey.passwordsSource)
        state = .signedOut
        refreshStoredSecrets()
        objectWillChange.send()
    }

    /// 1Password: lists the logins, which asks the person to approve in
    /// 1Password the first time. That approval is the unlock.
    func connectOnePassword() async {
        _ = try? await withBusy {
            let listed = try await OnePasswordCLI.listLogins()
            guard source == .onePassword else { return }
            items = listed
            folders = []
            state = .unlocked
            lastSync = Date()
        }
    }

    /// The password and, when asked, the current code, fetched from 1Password
    /// on use; a Bitwarden item already holds them.
    func password(for item: PasswordItem) async -> String? {
        guard item.external else { return item.password }
        return try? await withBusy { try await OnePasswordCLI.password(itemID: item.id) }
    }

    func oneTimeCode(for item: PasswordItem) async -> String? {
        guard item.external else {
            guard let totp = item.totp, let params = TOTPGenerator.parse(totp) else { return nil }
            return TOTPGenerator.code(params, at: Date())
        }
        return try? await withBusy { try await OnePasswordCLI.oneTimeCode(itemID: item.id) }
    }

    // MARK: - Account

    var serverText: String {
        source.fixedServer ?? UserDefaults.standard.string(forKey: DefaultsKey.passwordsServerURL) ?? ""
    }

    var email: String {
        UserDefaults.standard.string(forKey: DefaultsKey.passwordsEmail) ?? ""
    }

    private var kdf: KDFParams? {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.passwordsKDF) else { return nil }
        return try? JSONDecoder().decode(KDFParams.self, from: data)
    }

    /// One id per install, made the first time it is needed, so the server's
    /// device list shows this Mac once.
    private var deviceIdentifier: String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: DefaultsKey.passwordsDeviceIdentifier), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: DefaultsKey.passwordsDeviceIdentifier)
        return fresh
    }

    private var client: PasswordsClient? {
        PasswordsServer(text: serverText).map { PasswordsClient(server: $0) }
    }

    /// The toggle is only ever on after the biometric item was written, and
    /// reading that item would already ask for a finger, so the toggle is
    /// the answer.
    var biometricUnlockAvailable: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.passwordsTouchIDEnabled)
            && PasswordsSecrets.biometricsAvailable
    }

    // MARK: - Keychain, always off the main thread

    private static func readSecret(_ item: PasswordsSecrets.Item) async -> String? {
        await Task.detached(priority: .userInitiated) { PasswordsSecrets.readString(item) }.value
    }

    private static func readBiometricKey(context: LAContext) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            PasswordsSecrets.read(.biometricUserKey, context: context)
        }.value
    }

    private static func writeSecret(_ value: String?, _ item: PasswordsSecrets.Item) async {
        _ = await Task.detached(priority: .userInitiated) { PasswordsSecrets.write(value, to: item) }.value
    }

    // MARK: - Login

    func beginLogin(serverText: String, email: String, masterPassword: String) async throws -> LoginStep {
        guard let server = PasswordsServer(text: serverText) else { throw PasswordsError.malformedResponse }
        let client = PasswordsClient(server: server)
        let normalized = PasswordsCrypto.normalizedEmail(email)
        return try await withBusy {
            let kdf = try await client.prelogin(email: normalized)
            guard kdf.isSupported else { throw PasswordsError.unsupportedKDF("argon2id") }
            let (masterKey, hash) = try await Self.derive(password: masterPassword, email: normalized, kdf: kdf)
            if source == .selfHosted {
                UserDefaults.standard.set(server.base.absoluteString, forKey: DefaultsKey.passwordsServerURL)
            }
            UserDefaults.standard.set(normalized, forKey: DefaultsKey.passwordsEmail)
            UserDefaults.standard.set(try? JSONEncoder().encode(kdf), forKey: DefaultsKey.passwordsKDF)
            pendingLogin = PendingLogin(client: client, email: normalized, kdf: kdf,
                                        masterKey: masterKey, masterPasswordHash: hash)
            var grant = PasswordGrant(email: normalized, masterPasswordHash: hash,
                                      deviceIdentifier: deviceIdentifier)
            if let remembered = await Self.readSecret(.twoFactorRemember) {
                grant.twoFactorToken = remembered
                grant.twoFactorProvider = 5
            }
            return try await finish(try await client.passwordLogin(grant))
        }
    }

    /// A new account on the server, then the ordinary sign-in. PBKDF2 at the
    /// current default; the user key is 64 fresh random bytes this Mac made.
    func createAccount(serverText: String, email: String, name: String,
                       masterPassword: String) async throws -> LoginStep {
        guard let server = PasswordsServer(text: serverText) else { throw PasswordsError.malformedResponse }
        let client = PasswordsClient(server: server)
        let normalized = PasswordsCrypto.normalizedEmail(email)
        guard masterPassword.count >= PasswordsCrypto.minimumMasterPasswordLength else {
            lastError = FeatureStrings.passwords(L10n.shared.language).masterPasswordTooShort
            throw PasswordsError.invalidGrant(lastError ?? "")
        }
        let kdf = KDFParams(kdf: KDFParams.pbkdf2, iterations: 600_000, memory: nil, parallelism: nil)
        try await withBusy {
            let (masterKey, hash) = try await Self.derive(password: masterPassword, email: normalized, kdf: kdf)
            let userKey = try PasswordsCrypto.randomBytes(64)
            let protected = try PasswordsCrypto.encrypt(userKey, with: PasswordsCrypto.stretch(masterKey: masterKey))
            try await client.register(email: normalized, name: name, masterPasswordHash: hash,
                                      protectedKey: protected.serialized, kdf: kdf)
        }
        return try await beginLogin(serverText: serverText, email: normalized, masterPassword: masterPassword)
    }

    /// Asks the server to email the code; Bitwarden only does so on its own
    /// when email is the sole second factor.
    func requestEmailCode() async throws {
        guard var pending = pendingLogin, !pending.emailCodeSent else { return }
        try await pending.client.sendEmailTwoFactor(email: pending.email,
                                                    masterPasswordHash: pending.masterPasswordHash,
                                                    deviceIdentifier: deviceIdentifier)
        pending.emailCodeSent = true
        pendingLogin = pending
    }

    func submitTwoFactor(code: String, provider: Int, remember: Bool) async throws -> LoginStep {
        guard let pending = pendingLogin else { throw PasswordsError.invalidGrant("") }
        return try await withBusy {
            var grant = PasswordGrant(email: pending.email, masterPasswordHash: pending.masterPasswordHash,
                                      deviceIdentifier: deviceIdentifier)
            grant.twoFactorToken = code.trimmingCharacters(in: .whitespaces)
            grant.twoFactorProvider = provider
            grant.twoFactorRemember = remember
            return try await finish(try await pending.client.passwordLogin(grant))
        }
    }

    func submitNewDeviceOTP(code: String) async throws -> LoginStep {
        guard let pending = pendingLogin else { throw PasswordsError.invalidGrant("") }
        return try await withBusy {
            var grant = PasswordGrant(email: pending.email, masterPasswordHash: pending.masterPasswordHash,
                                      deviceIdentifier: deviceIdentifier)
            grant.newDeviceOTP = code.trimmingCharacters(in: .whitespaces)
            return try await finish(try await pending.client.passwordLogin(grant))
        }
    }

    private func finish(_ result: TokenResult) async throws -> LoginStep {
        switch result {
        case .twoFactorRequired(let providers, let hint):
            // A stale remembered device token is what got us here; drop it.
            await Self.writeSecret(nil, .twoFactorRemember)
            return .twoFactor(providers: providers, emailHint: hint)
        case .newDeviceOTPRequired:
            return .newDeviceOTP
        case .success(let token):
            guard let pending = pendingLogin, let protectedKey = token.key,
                  let enc = EncString(parsing: protectedKey) else { throw PasswordsError.malformedResponse }
            let stretched = PasswordsCrypto.stretch(masterKey: pending.masterKey)
            let keyBytes = try PasswordsCrypto.decrypt(enc, with: stretched)
            guard let key = SymmetricKey64(bytes: keyBytes) else { throw PasswordsError.cryptoFailure }
            await storeTokens(token)
            await Self.writeSecret(protectedKey, .protectedUserKey)
            if let remember = token.twoFactorToken {
                await Self.writeSecret(remember, .twoFactorRemember)
            }
            hasSession = true
            hasStoredKey = true
            pendingLogin = nil
            userKey = key
            sessionExpired = false
            state = .unlocked
            try await sync()
            return .done
        }
    }

    private func storeTokens(_ token: TokenResponse) async {
        await Self.writeSecret(token.accessToken, .accessToken)
        if let refresh = token.refreshToken { await Self.writeSecret(refresh, .refreshToken) }
        UserDefaults.standard.set(Date().timeIntervalSince1970 + Double(token.expiresIn),
                                  forKey: DefaultsKey.passwordsAccessTokenExpiry)
    }

    func cancelLogin() {
        pendingLogin = nil
    }

    func signOut() {
        guard source.usesBitwarden else { lock(); return }
        lock()
        pendingLogin = nil
        hasSession = false
        hasStoredKey = false
        Task.detached(priority: .userInitiated) { PasswordsSecrets.removeAll() }
        try? FileManager.default.removeItem(at: Self.cacheURL)
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: DefaultsKey.passwordsKDF)
        defaults.removeObject(forKey: DefaultsKey.passwordsLastSync)
        defaults.removeObject(forKey: DefaultsKey.passwordsAccessTokenExpiry)
        defaults.set(false, forKey: DefaultsKey.passwordsTouchIDEnabled)
        lastSync = nil
        sessionExpired = false
        state = .signedOut
    }

    // MARK: - Lock and unlock

    func lock() {
        userKey = nil
        items = []
        folders = []
        if state == .unlocked { state = .locked }
    }

    func unlock(masterPassword: String) async throws {
        // No stored key means the account was signed out elsewhere or the
        // keychain item is gone: say so instead of letting the button look
        // dead.
        guard let kdf, !email.isEmpty,
              let protectedKey = await Self.readSecret(.protectedUserKey),
              let enc = EncString(parsing: protectedKey) else {
            hasStoredKey = false
            state = hasSession ? .locked : .signedOut
            lastError = FeatureStrings.passwords(L10n.shared.language).signInAgain
            throw PasswordsError.locked
        }
        try await withBusy {
            let (masterKey, _) = try await Self.derive(password: masterPassword, email: email, kdf: kdf)
            let stretched = PasswordsCrypto.stretch(masterKey: masterKey)
            let keyBytes: Data
            do { keyBytes = try PasswordsCrypto.decrypt(enc, with: stretched) }
            catch { throw PasswordsError.invalidGrant("") }
            guard let key = SymmetricKey64(bytes: keyBytes) else { throw PasswordsError.cryptoFailure }
            userKey = key
            state = .unlocked
            await loadCache()
            Task { try? await self.sync() }
        }
    }

    func unlockWithBiometrics() async throws {
        let context = LAContext()
        context.localizedCancelTitle = nil
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            throw PasswordsError.locked
        }
        let reason = "unlock the vault"
        guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                               localizedReason: reason) else {
            throw PasswordsError.locked
        }
        let stored = await Self.readBiometricKey(context: context)
        guard let stored, let key = SymmetricKey64(bytes: stored) else { throw PasswordsError.locked }
        userKey = key
        state = .unlocked
        await loadCache()
        Task { try? await self.sync() }
    }

    /// True when the vault can actually be opened with a master password.
    /// False after a sign-out elsewhere, when only signing in again helps.
    var canUnlock: Bool {
        kdf != nil && !email.isEmpty && hasStoredKey
    }

    /// Whether this is the master password, for the logins that ask again
    /// before they are used. Nothing changes; the answer is all.
    func verify(masterPassword: String) async -> Bool {
        guard let kdf, !email.isEmpty,
              let protectedKey = await Self.readSecret(.protectedUserKey),
              let enc = EncString(parsing: protectedKey),
              let (masterKey, _) = try? await Self.derive(password: masterPassword, email: email, kdf: kdf)
        else { return false }
        let stretched = PasswordsCrypto.stretch(masterKey: masterKey)
        let ok = (try? PasswordsCrypto.decrypt(enc, with: stretched)) != nil
        // Clear a refusal from an earlier try, or it stays on the next reprompt.
        lastError = ok ? nil : Self.describe(PasswordsError.invalidGrant(""))
        return ok
    }

    /// Touch ID keeps the raw user key behind the fingerprint. Needs the vault
    /// unlocked, since that is the only time the key is in memory.
    @discardableResult
    func setBiometricUnlock(_ enabled: Bool) -> OSStatus {
        guard enabled else {
            PasswordsSecrets.write(nil as Data?, to: .biometricUserKey)
            UserDefaults.standard.set(false, forKey: DefaultsKey.passwordsTouchIDEnabled)
            return errSecSuccess
        }
        guard let userKey else { return errSecInteractionNotAllowed }
        let status = PasswordsSecrets.write(userKey.bytes, to: .biometricUserKey)
        UserDefaults.standard.set(status == errSecSuccess, forKey: DefaultsKey.passwordsTouchIDEnabled)
        return status
    }

    // MARK: - Sync

    func sync() async throws {
        if source == .onePassword {
            if state == .unlocked { await connectOnePassword() }
            return
        }
        guard state == .unlocked, let userKey, let client else { return }
        try await withBusy {
            let data = try await authorized(client) { try await client.sync(accessToken: $0) }
            // Signed out while the answer was in flight: nothing of it may land.
            guard state != .signedOut else { return }
            if PrivateFileStore.createDirectory(at: Self.cacheURL.deletingLastPathComponent()) {
                _ = PrivateFileStore.write(data, to: Self.cacheURL)
            }
            let now = Date()
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: DefaultsKey.passwordsLastSync)
            lastSync = now
            await publish(data: data, userKey: userKey)
        }
    }

    /// Runs one call that needs a token. A 401 gets exactly one refresh and
    /// retry (the token may be rejected before the local clock says it has
    /// expired); a second 401 means the session is gone server-side.
    private func authorized<T>(_ client: PasswordsClient, _ call: (String) async throws -> T) async throws -> T {
        do {
            return try await call(try await validAccessToken(client: client))
        } catch PasswordsError.unauthorized {
            do {
                return try await call(try await validAccessToken(client: client, forceRefresh: true))
            } catch PasswordsError.unauthorized {
                markSessionExpired()
                throw PasswordsError.unauthorized
            }
        }
    }

    private func validAccessToken(client: PasswordsClient, forceRefresh: Bool = false) async throws -> String {
        let expiry = UserDefaults.standard.double(forKey: DefaultsKey.passwordsAccessTokenExpiry)
        if !forceRefresh, let token = await Self.readSecret(.accessToken),
           Date().timeIntervalSince1970 < expiry - 60 {
            return token
        }
        guard let refresh = await Self.readSecret(.refreshToken) else {
            markSessionExpired()
            throw PasswordsError.unauthorized
        }
        do {
            let token = try await client.refresh(refreshToken: refresh)
            // A sign-out during the refresh already emptied the keychain; do
            // not put the new tokens back.
            guard state != .signedOut else { throw PasswordsError.locked }
            await storeTokens(token)
            return token.accessToken
        } catch PasswordsError.unauthorized {
            markSessionExpired()
            throw PasswordsError.unauthorized
        }
    }

    /// Signed out server-side, but the cache and the protected key stay, so
    /// the vault still opens offline with the master password.
    private func markSessionExpired() {
        sessionExpired = true
        hasSession = false
        Task { await Self.writeSecret(nil, .accessToken); await Self.writeSecret(nil, .refreshToken) }
    }

    private func loadCache() async {
        guard let userKey, let data = try? Data(contentsOf: Self.cacheURL) else { return }
        await publish(data: data, userKey: userKey)
    }

    /// Decrypting a few hundred items is quick but not free; it runs off the
    /// main thread and lands as one update.
    private func publish(data: Data, userKey: SymmetricKey64) async {
        let decoded = await Task.detached(priority: .userInitiated) { () -> ([PasswordItem], [PasswordFolder])? in
            guard let sync = try? PasswordsJSON.decoder().decode(SyncResponse.self, from: data) else { return nil }
            return (PasswordsDecryptor.items(from: sync, userKey: userKey),
                    PasswordsDecryptor.folders(from: sync, userKey: userKey))
        }.value
        guard let decoded, state == .unlocked else { return }
        items = decoded.0.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        folders = decoded.1
    }

    // MARK: - Writing

    func createLogin(name: String, username: String, password: String, uri: String?, totp: String?) async throws {
        guard state == .unlocked, let userKey, let client else { throw PasswordsError.locked }
        try await withBusy {
            let request = try PasswordsDecryptor.request(name: name, username: username, password: password,
                                                         uri: uri, totp: totp, userKey: userKey)
            try await authorized(client) { try await client.createCipher(request, accessToken: $0) }
        }
        try await sync()
    }

    // MARK: - Helpers

    static var cacheURL: URL {
        (PrivateFileStore.containerURL ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Passwords", isDirectory: true)
            .appendingPathComponent("sync.json")
    }

    /// PBKDF2 at 600k rounds takes a noticeable moment; never on the main
    /// thread.
    private static func derive(password: String, email: String, kdf: KDFParams) async throws -> (Data, String) {
        try await Task.detached(priority: .userInitiated) {
            let masterKey = try PasswordsCrypto.masterKey(password: password, email: email, kdf: kdf)
            let hash = try PasswordsCrypto.masterPasswordHash(masterKey: masterKey, password: password)
            return (masterKey, hash)
        }.value
    }

    private func withBusy<T>(_ work: () async throws -> T) async throws -> T {
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        do {
            return try await work()
        } catch {
            lastError = Self.describe(error)
            throw error
        }
    }

    static func describe(_ error: Error) -> String {
        guard let failure = error as? PasswordsError else { return error.localizedDescription }
        switch failure {
        case .unsupportedKDF: return "This account uses Argon2id, which Nex cannot derive yet. Switch the account to PBKDF2 in the web vault's security settings."
        case .unsupportedEncType(let type): return "An item uses encryption type \(type), which Nex does not read."
        case .macMismatch, .cryptoFailure: return "The vault could not be decrypted."
        case .malformedResponse: return "The server answered with something unexpected."
        case .unauthorized: return "The session has expired. Sign in again."
        case .invalidGrant(let text): return text.isEmpty ? "The email or master password is wrong." : text
        case .http(let code): return "The server answered \(code)."
        case .locked: return "The vault is locked."
        case .network(let text): return text
        }
    }
}
