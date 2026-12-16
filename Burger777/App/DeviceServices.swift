import Foundation
import Security
import CommonCrypto

enum PINVault {
    enum Failure: Error { case unavailable }

    static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.burger777.app",
            kSecAttrAccount as String: "admin.pbkdf2-sha256.v1"
        ]
    }

    static func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = value as? Data,
              bytes.count == 48 else { throw Failure.unavailable }
        return bytes
    }

    private static func derive(_ pin: String, salt: [UInt8]) throws -> Data {
        var digest = [UInt8](repeating: 0, count: 32)
        let status = pin.withCString { password in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), password, pin.utf8.count,
                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                180_000, &digest, 32
            )
        }
        guard status == kCCSuccess else { throw Failure.unavailable }
        return Data(digest)
    }

    static func verify(_ pin: String) throws -> Bool {
        guard let record = try read() else { throw Failure.unavailable }
        let candidate = try derive(pin, salt: Array(record.prefix(16)))
        var difference: UInt8 = 0
        for (a, b) in zip(candidate, record.suffix(32)) { difference |= a ^ b }
        return difference == 0
    }

    static func store(_ pin: String, replacing: Bool) throws {
        let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        let record = try Data(salt) + derive(pin, salt: salt)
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
        guard status == errSecSuccess else { throw Failure.unavailable }
    }
}

enum PageProtections {
    static let source = Bundle.main.url(forResource: "Burger777Page", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}
