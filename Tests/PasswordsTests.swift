import Foundation

enum PasswordsTests {
    static func run(expect: (Bool, String) -> Void) {
        runEncString(expect: expect)
        runKeyDerivation(expect: expect)
        runCipher(expect: expect)
        runMatcher(expect: expect)
        runTOTP(expect: expect)
        runLockPolicy(expect: expect)
        runModels(expect: expect)
        runClient(expect: expect)
    }

    // MARK: Models

    private static func runModels(expect: (Bool, String) -> Void) {
        let pascal = """
        {"Profile":{"Id":"u1","Email":"a@b.c","Key":"2.a|b|c"},
         "Folders":[{"Id":"f1","Name":"2.x|y|z","RevisionDate":"2026-01-01T00:00:00Z"}],
         "Ciphers":[{"Id":"c1","Type":1,"Name":"2.n|n|n","Login":{"Username":"2.u|u|u","Password":"2.p|p|p",
                     "Uris":[{"Uri":"2.w|w|w","Match":0}]},"RevisionDate":"2026-01-01T00:00:00Z"}],
         "Collections":[],"Policies":[],"Sends":[]}
        """.data(using: .utf8)!
        let camel = """
        {"profile":{"id":"u1","email":"a@b.c"},"folders":[],"ciphers":[{"id":"c2","type":2,"name":"2.n|n|n","revisionDate":"x"}]}
        """.data(using: .utf8)!
        let decoder = PasswordsJSON.decoder()
        let first = try? decoder.decode(SyncResponse.self, from: pascal)
        let second = try? decoder.decode(SyncResponse.self, from: camel)
        expect(first?.profile.email == "a@b.c" && first?.ciphers?.first?.login?.uris?.first?.match == 0
                && first?.folders?.count == 1,
               "a PascalCase sync answer decodes, unknown fields and all")
        expect(second?.ciphers?.first?.type == 2 && second?.folders?.isEmpty == true,
               "a camelCase sync answer decodes the same way")
        let token = """
        {"access_token":"at","expires_in":7200,"refresh_token":"rt","token_type":"Bearer",
         "Key":"2.a|b|c","PrivateKey":null,"Kdf":0,"KdfIterations":600000,"TwoFactorToken":"remember"}
        """.data(using: .utf8)!
        let parsed = try? decoder.decode(TokenResponse.self, from: token)
        expect(parsed?.accessToken == "at" && parsed?.expiresIn == 7200 && parsed?.refreshToken == "rt"
                && parsed?.key == "2.a|b|c" && parsed?.kdfIterations == 600000 && parsed?.twoFactorToken == "remember",
               "the token answer decodes its snake_case and PascalCase halves")
        let prelogin = try? decoder.decode(PreloginResponse.self, from: """
        {"Kdf":1,"KdfIterations":3,"KdfMemory":64,"KdfParallelism":4}
        """.data(using: .utf8)!)
        expect(prelogin?.params.isSupported == false && prelogin?.params.memory == 64,
               "prelogin reports an Argon2id account as unsupported")

        // Decrypting a synthetic vault under a fixed user key, then encrypting
        // a new item and reading it back the same way.
        if let userKey = SymmetricKey64(bytes: Data(repeating: 0x42, count: 64)),
           let request = try? PasswordsDecryptor.request(name: "Example", username: "me", password: "pw",
                                                         uri: "https://example.com", totp: nil, userKey: userKey),
           let body = try? JSONEncoder().encode(request),
           let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let login = object["login"] as? [String: Any],
           let name = object["name"] as? String,
           let password = login["password"] as? String,
           let uris = login["uris"] as? [[String: Any]] {
            expect((object["type"] as? Int) == 1 && EncString(parsing: name) != nil
                    && (try? PasswordsCrypto.decryptString(password, with: userKey)) == "pw"
                    && uris.count == 1 && (uris.first?["match"] == nil || uris.first?["match"] is NSNull),
                   "a new item goes out as type 1 with every field an EncString and no match override")
            let sync = """
            {"profile":{"id":"u","email":"a@b.c"},"folders":[],
             "ciphers":[{"id":"c","type":1,"name":"\(name)","login":{"username":"\(login["username"] as! String)",
              "password":"\(password)","uris":[{"uri":"\(uris[0]["uri"] as! String)","match":null}]},"revisionDate":"x"},
             {"id":"o","type":1,"organizationId":"org","name":"\(name)","revisionDate":"x"},
             {"id":"d","type":1,"name":"\(name)","deletedDate":"x","revisionDate":"x"}]}
            """.data(using: .utf8)!
            let decoded = try? decoder.decode(SyncResponse.self, from: sync)
            let items = decoded.map { PasswordsDecryptor.items(from: $0, userKey: userKey) } ?? []
            expect(items.count == 2 && items.first?.name == "Example" && items.first?.password == "pw"
                    && items.first?.hosts == ["example.com"] && items.last?.isOrganization == true,
                   "a synced vault decrypts, lists shared items by shape only, and skips deleted ones")

            // A cipher with its own key: the key field holds the raw 64 bytes
            // under the user key, and every other field sits under that key.
            if let itemKeyBytes = try? PasswordsCrypto.randomBytes(64),
               let itemKey = SymmetricKey64(bytes: itemKeyBytes),
               let protectedItemKey = try? PasswordsCrypto.encrypt(itemKeyBytes, with: userKey).serialized,
               let keyedName = try? PasswordsCrypto.encryptString("Keyed", with: itemKey),
               let keyedPassword = try? PasswordsCrypto.encryptString("k3y", with: itemKey) {
                let keyed = """
                {"profile":{"id":"u","email":"a@b.c"},"ciphers":[{"id":"k","type":1,"key":"\(protectedItemKey)",
                 "name":"\(keyedName)","login":{"password":"\(keyedPassword)"},"revisionDate":"x"}]}
                """.data(using: .utf8)!
                let keyedItems = (try? decoder.decode(SyncResponse.self, from: keyed))
                    .map { PasswordsDecryptor.items(from: $0, userKey: userKey) } ?? []
                expect(keyedItems.first?.name == "Keyed" && keyedItems.first?.password == "k3y",
                       "a cipher with its own key decrypts through the raw key bytes under the user key")
            } else {
                expect(false, "the per-item key roundtrip could set itself up")
            }
        } else {
            expect(false, "the model roundtrip could set itself up")
        }
    }

    // MARK: Client

    private static func runClient(expect: (Bool, String) -> Void) {
        let hosted = PasswordsServer(text: "vault.example.com/")
        expect(hosted?.identity.absoluteString == "https://vault.example.com/identity"
                && hosted?.api.absoluteString == "https://vault.example.com/api",
               "a self-hosted server serves identity and api under one host")
        let cloud = PasswordsServer(text: "https://vault.bitwarden.com")
        expect(cloud?.identity.host == "identity.bitwarden.com" && cloud?.api.host == "api.bitwarden.com",
               "bitwarden.com splits identity and api across hosts")
        expect(PasswordsServer(text: "not a url") == nil, "a server without a host is refused")

        var grant = PasswordGrant(email: "a@b.c", masterPasswordHash: "h+/=", deviceIdentifier: "dev")
        var body = grant.formBody
        expect(body.contains("grant_type=password") && body.contains("username=a%40b.c")
                && body.contains("password=h%2B%2F%3D") && body.contains("scope=api%20offline_access")
                && body.contains("client_id=desktop") && body.contains("deviceType=7")
                && !body.contains("twoFactor"),
               "the password grant carries exactly the fields Bitwarden expects, percent-encoded")
        grant.twoFactorToken = "123456"
        grant.twoFactorProvider = 0
        grant.twoFactorRemember = true
        body = grant.formBody
        expect(body.contains("twoFactorToken=123456") && body.contains("twoFactorProvider=0")
                && body.contains("twoFactorRemember=1"),
               "a second-step grant adds the three two-factor fields")
        expect(PasswordsClient.base64URL("a@b.c") == "YUBiLmM", "the Auth-Email header is base64url without padding")

        let twoFactor = """
        {"error":"invalid_grant","error_description":"Two factor required.",
         "TwoFactorProviders":["0","1"],"TwoFactorProviders2":{"0":null,"1":{"Email":"a***@b.c"}}}
        """.data(using: .utf8)!
        if case .twoFactorRequired(let providers, let hint)? = try? PasswordsClient.interpretGrantFailure(twoFactor) {
            expect(providers == [0, 1] && hint == "a***@b.c", "a two-factor refusal lists its providers and the masked email")
        } else {
            expect(false, "a two-factor refusal is recognised")
        }
        let newDevice = """
        {"error":"invalid_grant","ErrorModel":{"Message":"new device verification required"}}
        """.data(using: .utf8)!
        if case .newDeviceOTPRequired? = try? PasswordsClient.interpretGrantFailure(newDevice) {
            expect(true, "new device verification is recognised")
        } else {
            expect(false, "new device verification is recognised")
        }
        var wrong = false
        do { _ = try PasswordsClient.interpretGrantFailure("""
        {"error":"invalid_grant","error_description":"Username or password is incorrect. Try again."}
        """.data(using: .utf8)!) }
        catch PasswordsError.invalidGrant(let text) { wrong = text.contains("incorrect") }
        catch {}
        expect(wrong, "a wrong password comes back as an invalid grant with the server's words")
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: EncString

    private static func runEncString(expect: (Bool, String) -> Void) {
        let iv = Data(repeating: 1, count: 16).base64EncodedString()
        let ct = Data(repeating: 2, count: 32).base64EncodedString()
        let mac = Data(repeating: 3, count: 32).base64EncodedString()
        let text = "2.\(iv)|\(ct)|\(mac)"
        let parsed = EncString(parsing: text)
        expect(parsed?.type == 2 && parsed?.iv.count == 16 && parsed?.ciphertext.count == 32
                && parsed?.mac?.count == 32,
               "a type 2 EncString parses into its three parts")
        expect(parsed?.serialized == text, "an EncString serializes back to the text it came from")
        expect(EncString(parsing: "0.\(iv)|\(ct)")?.mac == nil,
               "a legacy type 0 string has no MAC")
        expect(EncString(parsing: "2.\(iv)|\(ct)") == nil,
               "a type 2 string without a MAC is refused")
        expect(EncString(parsing: "garbage") == nil && EncString(parsing: "2.a|b") == nil,
               "malformed strings are refused")
    }

    // MARK: Key derivation

    private static func runKeyDerivation(expect: (Bool, String) -> Void) {
        let password = Data("password".utf8)
        let salt = Data("salt".utf8)
        let vectors: [(Int, String)] = [
            (1, "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"),
            (2, "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43"),
            (4096, "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"),
        ]
        for (iterations, expected) in vectors {
            let derived = try? PasswordsCrypto.pbkdf2(password: password, salt: salt, iterations: iterations)
            expect(derived.map(hex) == expected, "PBKDF2-HMAC-SHA256 matches the RFC vector at \(iterations) rounds")
        }

        let kdf = KDFParams(kdf: KDFParams.pbkdf2, iterations: 2, memory: nil, parallelism: nil)
        let keyA = try? PasswordsCrypto.masterKey(password: "pw", email: "  User@Example.com ", kdf: kdf)
        let keyB = try? PasswordsCrypto.masterKey(password: "pw", email: "user@example.com", kdf: kdf)
        expect(keyA != nil && keyA == keyB, "the email is lowercased and trimmed before it salts the key")

        let argon = KDFParams(kdf: KDFParams.argon2id, iterations: 3, memory: 64, parallelism: 4)
        var refused = false
        do { _ = try PasswordsCrypto.masterKey(password: "pw", email: "a@b.c", kdf: argon) }
        catch PasswordsError.unsupportedKDF { refused = true }
        catch {}
        expect(refused, "an Argon2id account is refused with a clear reason, not a wrong key")

        if let masterKey = keyB {
            let hash = try? PasswordsCrypto.masterPasswordHash(masterKey: masterKey, password: "pw")
            expect(hash?.count == 44 && Data(base64Encoded: hash ?? "")?.count == 32,
                   "the master password hash is 32 bytes, base64")
            let stretched = PasswordsCrypto.stretch(masterKey: masterKey)
            expect(stretched.enc.count == 32 && stretched.mac.count == 32 && stretched.enc != stretched.mac,
                   "stretching gives two distinct 32-byte halves")
            expect(PasswordsCrypto.stretch(masterKey: masterKey) == stretched,
                   "stretching is deterministic")
        }
    }

    // MARK: Cipher

    private static func runCipher(expect: (Bool, String) -> Void) {
        let key = SymmetricKey64(enc: Data(repeating: 0x11, count: 32), mac: Data(repeating: 0x22, count: 32))
        let iv = Data(repeating: 0x33, count: 16)
        guard let enc = try? PasswordsCrypto.encrypt(Data("hello vault".utf8), with: key, iv: iv) else {
            expect(false, "encrypting with a fixed key and iv succeeds")
            return
        }
        expect(enc.type == 2 && enc.iv == iv && enc.ciphertext.count == 16 && enc.mac?.count == 32,
               "a short plaintext becomes one padded block with a MAC")
        let again = try? PasswordsCrypto.encrypt(Data("hello vault".utf8), with: key, iv: iv)
        expect(again?.serialized == enc.serialized, "the same key, iv and text give the same string")
        let plain = try? PasswordsCrypto.decrypt(enc, with: key)
        expect(plain.map { String(data: $0, encoding: .utf8) } == "hello vault",
               "decrypting gives the plaintext back")

        var flipped = enc.ciphertext
        flipped[0] ^= 0x01
        let tampered = EncString(type: 2, iv: enc.iv, ciphertext: flipped, mac: enc.mac)
        var macFailed = false
        do { _ = try PasswordsCrypto.decrypt(tampered, with: key) }
        catch PasswordsError.macMismatch { macFailed = true }
        catch {}
        expect(macFailed, "one flipped ciphertext byte fails the MAC before any decrypting")

        let wrongKey = SymmetricKey64(enc: key.enc, mac: Data(repeating: 0x44, count: 32))
        var wrongMacFailed = false
        do { _ = try PasswordsCrypto.decrypt(enc, with: wrongKey) }
        catch PasswordsError.macMismatch { wrongMacFailed = true }
        catch {}
        expect(wrongMacFailed, "a wrong MAC key is caught as a MAC mismatch")

        let sixteen = try? PasswordsCrypto.encrypt(Data(repeating: 0x55, count: 16), with: key, iv: iv)
        expect(sixteen?.ciphertext.count == 32, "a block-sized plaintext gains a full padding block")

        // The hierarchy end to end: a user key protected under the stretched
        // master key, then a field under a per-item key under the user key.
        let kdf = KDFParams(kdf: KDFParams.pbkdf2, iterations: 2, memory: nil, parallelism: nil)
        if let masterKey = try? PasswordsCrypto.masterKey(password: "pw", email: "a@b.c", kdf: kdf),
           let userKeyBytes = try? PasswordsCrypto.randomBytes(64),
           let userKey = SymmetricKey64(bytes: userKeyBytes),
           let itemKeyBytes = try? PasswordsCrypto.randomBytes(64),
           let itemKey = SymmetricKey64(bytes: itemKeyBytes) {
            let stretched = PasswordsCrypto.stretch(masterKey: masterKey)
            let protectedKey = try? PasswordsCrypto.encrypt(userKeyBytes, with: stretched)
            let recovered = protectedKey.flatMap { try? PasswordsCrypto.decrypt($0, with: stretched) }
            expect(recovered == userKeyBytes, "the protected user key comes back through the stretched master key")
            let protectedItemKey = try? PasswordsCrypto.encryptString(itemKeyBytes.base64EncodedString(), with: userKey)
            let field = try? PasswordsCrypto.encryptString("s3cret", with: itemKey)
            let itemKeyText = protectedItemKey.flatMap { try? PasswordsCrypto.decryptString($0, with: userKey) }
            let recoveredItemKey = itemKeyText.flatMap { Data(base64Encoded: $0) }.flatMap(SymmetricKey64.init(bytes:))
            var plainField: String?
            if let field, let recoveredItemKey {
                plainField = try? PasswordsCrypto.decryptString(field, with: recoveredItemKey)
            }
            expect(plainField == "s3cret", "a field under a per-item key decrypts through the user key")
            expect((try? PasswordsCrypto.decryptString(field ?? "", with: userKey)) == nil,
                   "the same field does not decrypt under the user key directly")
        } else {
            expect(false, "the key hierarchy roundtrip could set itself up")
        }

        let generated = PasswordsCrypto.generatedPassword(length: 24)
        expect(generated.count == 24 && generated != PasswordsCrypto.generatedPassword(length: 24),
               "generated passwords have the asked length and differ each time")
    }

    // MARK: URI matcher

    private static func runMatcher(expect: (Bool, String) -> Void) {
        let page = URL(string: "https://login.example.co.uk/session?x=1")!
        expect(PasswordsURIMatcher.baseDomain(of: "login.example.co.uk") == "example.co.uk"
                && PasswordsURIMatcher.baseDomain(of: "a.b.example.com") == "example.com"
                && PasswordsURIMatcher.baseDomain(of: "192.168.1.10") == "192.168.1.10"
                && PasswordsURIMatcher.baseDomain(of: "localhost") == "localhost",
               "base domains keep the public second level and leave addresses whole")
        expect(PasswordsURIMatcher.matches(uri: "example.co.uk", match: nil, target: page),
               "a bare domain matches the account default, domain")
        expect(!PasswordsURIMatcher.matches(uri: "notexample.co.uk", match: .domain, target: page),
               "a different domain does not match")
        expect(PasswordsURIMatcher.matches(uri: "https://login.example.co.uk", match: .host, target: page)
                && !PasswordsURIMatcher.matches(uri: "https://login.example.co.uk:8443", match: .host, target: page),
               "host matching compares the host and the port")
        expect(PasswordsURIMatcher.matches(uri: "https://login.example.co.uk/sess", match: .startsWith, target: page)
                && !PasswordsURIMatcher.matches(uri: "https://login.example.co.uk/other", match: .startsWith, target: page),
               "starts-with compares the prefix of the whole address")
        expect(PasswordsURIMatcher.matches(uri: "https://login.example.co.uk/session?x=1/", match: .exact, target: page)
                && !PasswordsURIMatcher.matches(uri: "https://login.example.co.uk/", match: .exact, target: page),
               "exact ignores a trailing slash and nothing else")
        expect(PasswordsURIMatcher.matches(uri: "^https://login\\.example\\.co\\.uk/", match: .regex, target: page)
                && !PasswordsURIMatcher.matches(uri: "[", match: .regex, target: page),
               "regex matches a valid pattern and refuses an invalid one")
        expect(!PasswordsURIMatcher.matches(uri: "example.co.uk", match: .never, target: page),
               "never matches nothing")
        expect(!PasswordsURIMatcher.matches(uri: "", match: .domain, target: page),
               "an empty saved URI matches nothing")
        let scored = PasswordsURIMatcher.score(name: "Example", uris: [("example.co.uk", nil)],
                                               appName: "Safari", url: page)
        let unrelated = PasswordsURIMatcher.score(name: "Bank", uris: [("bank.com", nil)],
                                                  appName: "Safari", url: page)
        let byApp = PasswordsURIMatcher.score(name: "Slack", uris: [("slack.com", nil)],
                                              appName: "Slack", url: nil)
        expect(scored >= 10 && unrelated == 0 && byApp > 0,
               "a URL match outranks everything, an app name counts a little, nothing counts zero")
    }

    // MARK: TOTP and base32

    private static func runTOTP(expect: (Bool, String) -> Void) {
        expect(Base32.decode("MY======") == Data("f".utf8)
                && Base32.decode("MZXQ====") == Data("fo".utf8)
                && Base32.decode("MZXW6YTBOI======") == Data("foobar".utf8)
                && Base32.decode("mzxw6ytboi") == Data("foobar".utf8)
                && Base32.decode("MZX!") == nil,
               "base32 decodes the RFC vectors, tolerates case and padding, refuses junk")
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        guard let params = TOTPGenerator.parse(secret) else {
            expect(false, "a bare base32 secret parses")
            return
        }
        expect(params.secret == Data("12345678901234567890".utf8) && params.digits == 6 && params.period == 30,
               "a bare secret takes the defaults")
        let vectors: [(TimeInterval, String)] = [(59, "287082"), (1_111_111_109, "081804"), (1_234_567_890, "005924")]
        for (time, code) in vectors {
            expect(TOTPGenerator.code(params, at: Date(timeIntervalSince1970: time)) == code,
                   "TOTP matches the RFC 6238 vector at T=\(Int(time))")
        }
        var eight = params
        eight.digits = 8
        expect(TOTPGenerator.code(eight, at: Date(timeIntervalSince1970: 59)) == "94287082",
               "eight digits keep the leading digits the RFC lists")
        let uri = TOTPGenerator.parse("otpauth://totp/Nex:me?secret=\(secret)&digits=8&period=60&algorithm=SHA256")
        expect(uri?.digits == 8 && uri?.period == 60 && uri?.algorithm == .sha256 && uri?.secret == params.secret,
               "an otpauth URI carries digits, period and algorithm")
        expect(TOTPGenerator.secondsRemaining(period: 30, at: Date(timeIntervalSince1970: 59)) == 1
                && TOTPGenerator.secondsRemaining(period: 30, at: Date(timeIntervalSince1970: 60)) == 30,
               "the countdown reads the seconds left in the period")
    }

    // MARK: Lock policy

    private static func runLockPolicy(expect: (Bool, String) -> Void) {
        let start = Date(timeIntervalSince1970: 1_000_000)
        expect(!PasswordsLockPolicy.shouldLock(lastActivity: start, now: start.addingTimeInterval(14 * 60 + 59),
                                                timeoutMinutes: 15)
                && PasswordsLockPolicy.shouldLock(lastActivity: start, now: start.addingTimeInterval(15 * 60),
                                                  timeoutMinutes: 15)
                && !PasswordsLockPolicy.shouldLock(lastActivity: start, now: start.addingTimeInterval(86_400),
                                                   timeoutMinutes: 0),
               "the timeout locks at the minute and never when set to zero")
        expect(!PasswordsLockPolicy.shouldLock(lastActivity: start, now: start.addingTimeInterval(3_600),
                                                timeoutMinutes: 15, panelVisible: true)
                && PasswordsLockPolicy.shouldLock(lastActivity: start, now: start.addingTimeInterval(3_600),
                                                  timeoutMinutes: 15, panelVisible: false),
               "an open picker holds off the idle lock")
        expect(PasswordsLockPolicy.locks(on: .screenLocked, lockOnSleep: false, lockOnScreenLock: true)
                && !PasswordsLockPolicy.locks(on: .screenLocked, lockOnSleep: true, lockOnScreenLock: false)
                && PasswordsLockPolicy.locks(on: .willSleep, lockOnSleep: true, lockOnScreenLock: false),
               "sleep and screen lock each follow their own toggle")
    }
}
