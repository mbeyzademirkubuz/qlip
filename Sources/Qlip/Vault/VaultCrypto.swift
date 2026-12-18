import CommonCrypto
import CryptoKit
import Foundation
import Security

enum VaultError: LocalizedError {
    case keyMissing
    case keychain(OSStatus)
    case corrupt
    case wrongPassword
    case authUnavailable(String)
    case badFile

    var errorDescription: String? {
        switch self {
        case .keyMissing:
            return "Kasa anahtarı Anahtar Zinciri'nde bulunamadı. Kasa dosyası bu Mac'te açılamıyor; yedekten içe aktarabilir ya da kasayı sıfırlayabilirsin."
        case .keychain(let s):
            let msg = SecCopyErrorMessageString(s, nil) as String? ?? "kod \(s)"
            return "Anahtar Zinciri hatası: \(msg)"
        case .corrupt:
            return "Kasa dosyası çözülemedi (bozuk ya da farklı bir anahtarla şifrelenmiş)."
        case .wrongPassword:
            return "Parola yanlış ya da dosya bozuk."
        case .authUnavailable(let m):
            return "Kimlik doğrulama kullanılamıyor: \(m)"
        case .badFile:
            return "Dosya biçimi tanınmadı."
        }
    }
}

enum VaultCrypto {
    static func seal(_ data: Data, key: SymmetricKey) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key).combined else { throw VaultError.corrupt }
        return combined
    }

    static func open(_ data: Data, key: SymmetricKey) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
        } catch {
            throw VaultError.corrupt
        }
    }

    static func randomBytes(_ count: Int) -> Data {
        var data = Data(count: count)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        return data
    }

    /// Yedek dosyasi icin paroladan anahtar (PBKDF2-HMAC-SHA256).
    static func deriveKey(password: String, salt: Data, rounds: UInt32) -> SymmetricKey {
        var derived = Data(count: 32)
        let pw = Array(password.utf8).map { CChar(bitPattern: $0) }
        _ = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw, pw.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                     out.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        return SymmetricKey(data: derived)
    }
}

// Kasa anahtari kullanicinin "login" Anahtar Zinciri'nde saklanir.
enum VaultKeychain {
    // Test kipinde ayri anahtar: testler kullanicinin gercek kasa anahtarina asla dokunmaz.
    private static let service = Paths.isTestMode ? "com.qlip.app.vault.test" : "com.qlip.app.vault"
    private static let account = "vault-key"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func load() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
        return result as? Data
    }

    static func save(_ key: Data) throws {
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = key
        query[kSecAttrLabel as String] = "Qlip Kasa Anahtarı"
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }

    static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

enum CryptoKitKey {
    static func make(_ data: Data) -> SymmetricKey { SymmetricKey(data: data) }
}
