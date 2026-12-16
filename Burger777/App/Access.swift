import SwiftUI
import Combine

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
                    // Require a successful read through the same path used after relaunch.
                    guard try PINVault.verify(pin) else { throw PINVault.Failure.unavailable }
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
                if mode == .create {
                    // A first write may have succeeded before a failed read-back.
                    // Retry must check for that record before allowing another creation.
                    show(.unavailable)
                    return
                }
                busy = false
                message = "تعذّر الوصول إلى بيانات الدخول. أعد المحاولة."
            }
        }
    }
}
