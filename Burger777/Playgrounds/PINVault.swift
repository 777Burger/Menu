import Foundation
import Security
#if canImport(CommonCrypto)
import CommonCrypto
#else
import CryptoKit
#endif

// The sample's vault is separate from the production app, including when the
// preview host overrides the process bundle identifier.
enum PINVault {
    enum Failure: Error { case unavailable }

    private static let service = "com.burger777.playgrounds"
    private static let backendKey = "burger777.playgrounds.pin.storage.v1"
    private static let rounds = 180_000
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "admin.pbkdf2-sha256.v1"
        ]
    }

    private static func fileURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("Burger777Trial.pin")
    }

    private static func unsupported(_ status: OSStatus) -> Bool {
        status == errSecMissingEntitlement || status == errSecUnimplemented || status == errSecNotAvailable
    }

    private static func validated(_ data: Data) throws -> Data {
        guard data.count == 48 else { throw Failure.unavailable }
        return data
    }

    static func read() throws -> Data? {
        let existing = UserDefaults.standard.string(forKey: backendKey)
        if existing == "protected-file" {
            return try validated(Data(contentsOf: fileURL()))
        }
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecSuccess, let record = value as? Data {
            let bytes = try validated(record)
            UserDefaults.standard.set("keychain", forKey: backendKey)
            return bytes
        }

        // Never reset or change storage for an enrolled PIN on an access error.
        guard existing == nil, status == errSecItemNotFound || unsupported(status) else {
            throw Failure.unavailable
        }
        let url = try fileURL()
        if FileManager.default.fileExists(atPath: url.path) {
            let bytes = try validated(Data(contentsOf: url))
            UserDefaults.standard.set("protected-file", forKey: backendKey)
            return bytes
        }
        return nil
    }

    private static func derive(_ pin: String, salt: [UInt8]) throws -> Data {
        #if canImport(CommonCrypto)
        var digest = [UInt8](repeating: 0, count: 32)
        let status = pin.withCString { password in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), password, pin.utf8.count,
                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                UInt32(rounds), &digest, 32
            )
        }
        guard status == kCCSuccess else { throw Failure.unavailable }
        return Data(digest)
        #else
        // One PBKDF2 block (32 bytes) for a runner without CommonCrypto.
        let key = SymmetricKey(data: Data(pin.utf8))
        let first = Data(salt + [0, 0, 0, 1])
        var block = Data(HMAC<SHA256>.authenticationCode(for: first, using: key))
        var digest = [UInt8](block)
        for _ in 1..<rounds {
            block = Data(HMAC<SHA256>.authenticationCode(for: block, using: key))
            for index in digest.indices { digest[index] ^= block[index] }
        }
        return Data(digest)
        #endif
    }

    static func verify(_ pin: String) throws -> Bool {
        guard let record = try read() else { throw Failure.unavailable }
        let candidate = try derive(pin, salt: Array(record.prefix(16)))
        var difference: UInt8 = 0
        for (a, b) in zip(candidate, record.suffix(32)) { difference |= a ^ b }
        return difference == 0
    }

    static func store(_ pin: String, replacing: Bool) throws {
        let existing = UserDefaults.standard.string(forKey: backendKey)
        guard replacing == (existing != nil) else { throw Failure.unavailable }
        let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        let record = try Data(salt) + derive(pin, salt: salt)
        if existing != "protected-file" {
            let attributes: [String: Any] = [
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                kSecValueData as String: record
            ]
            let status: OSStatus
            if replacing {
                status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            } else {
                let item = query.merging(attributes) { _, value in value }
                status = SecItemAdd(item as CFDictionary, nil)
            }
            if status == errSecSuccess {
                UserDefaults.standard.set("keychain", forKey: backendKey)
                return
            }
            guard !replacing, unsupported(status) else { throw Failure.unavailable }
        }
        // Some preview runners lack the entitlement to add keychain items.
        // Store only salt + verifier, protected while the iPad is locked.
        var url = try fileURL()
        try record.write(to: url, options: [.atomic, .completeFileProtection])
        UserDefaults.standard.set("protected-file", forKey: backendKey)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? url.setResourceValues(flags)
    }
}
