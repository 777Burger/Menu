import SwiftUI
import Security
import CommonCrypto

private enum PINVault {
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

@MainActor
final class Access: ObservableObject {
    enum Screen { case starting, unavailable, create, customer, unlock, admin, change }
    @Published private(set) var screen: Screen = .starting
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var throttle: PINThrottle
    private var generation = UUID()
    private let defaults: UserDefaults
    private static let throttleKey = "pin.throttle.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        throttle = defaults.data(forKey: Self.throttleKey)
            .flatMap { try? JSONDecoder().decode(PINThrottle.self, from: $0) } ?? PINThrottle()
    }

    func start() {
        guard screen == .starting || screen == .unavailable else { return }
        do {
            show(try PINVault.read() == nil ? .create : .customer)
        } catch {
            show(.unavailable)
        }
    }

    func requestUnlock() {
        if screen == .customer { show(.unlock) }
    }

    func requestChange() {
        if screen == .admin { show(.change) }
    }

    func cancel() {
        switch screen {
        case .change: show(.admin)
        case .admin, .unlock: show(.customer)
        default: break
        }
    }

    func lock() {
        switch screen {
        case .change, .admin, .unlock: show(.customer)
        case .create: show(.starting)
        default: break
        }
    }

    private func show(_ next: Screen) {
        generation = UUID()
        busy = false
        message = ""
        screen = next
    }

    func submit(_ pin: String) {
        let mode = screen
        guard [.create, .change, .unlock].contains(mode),
              !busy, pin.count == 6, pin.allSatisfy({ $0.isASCII && $0.isNumber }),
              throttle.secondsRemaining(at: Date()) == 0 else { return }
        busy = true
        message = ""
        let token = generation
        Task {
            do {
                let valid = try await Task.detached(priority: .userInitiated) {
                    if mode == .unlock { return try PINVault.verify(pin) }
                    try PINVault.store(pin, replacing: mode == .change)
                    return true
                }.value
                guard generation == token else {
                    // If the first write finished while backgrounded, read it again.
                    if mode == .create && screen == .create { show(.starting); start() }
                    return
                }
                if valid {
                    throttle = PINThrottle()
                    show(mode == .create ? .customer : .admin)
                } else {
                    throttle.recordFailure(at: Date())
                    message = "الرقم غير صحيح، حاول مرة أخرى"
                    busy = false
                }
                defaults.set(try? JSONEncoder().encode(throttle), forKey: Self.throttleKey)
            } catch {
                guard generation == token else { return }
                busy = false
                message = "تعذّر الوصول إلى سلسلة المفاتيح. أعد المحاولة."
            }
        }
    }
}
