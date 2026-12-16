import Foundation

enum MenuAddress {
    static let original = URL(string: "https://777burger.github.io/Menu/")!

    static func parse(_ text: String) -> URL? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.contains("\\"),
              raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let components = URLComponents(string: raw),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              (1...65535).contains(components.port ?? 443),
              let url = components.url, url.host != nil else { return nil }
        return url
    }

    static func permits(_ destination: URL?, from home: URL) -> Bool {
        guard let destination, let url = parse(destination.absoluteString) else { return false }
        return url.host?.lowercased() == home.host?.lowercased()
            && (url.port ?? 443) == (home.port ?? 443)
    }

    // The original static gallery also runs its own scroll and idle timers.
    static func isOriginalGallery(_ url: URL) -> Bool {
        permits(url, from: original) && ["/Menu", "/Menu/", "/Menu/index.html"].contains(url.path)
    }
}

struct Burger777Configuration: Codable, Equatable {
    var home = MenuAddress.original
    var refreshMinutes = 30       // 0 disables scheduled refreshes
    var autoScroll = true
    var pointsPerSecond = 30
    var idleSeconds = 15
    var showLogo = false

    var isValid: Bool {
        MenuAddress.parse(home.absoluteString) != nil
            && (0...1440).contains(refreshMinutes)
            && (5...150).contains(pointsPerSecond)
            && (5...600).contains(idleSeconds)
    }

    static func read(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "configuration.v1"),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.isValid else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults = .standard) throws {
        let data = try JSONEncoder().encode(self)
        defaults.set(data, forKey: "configuration.v1")
    }
}

struct PINThrottle: Codable {
    private(set) var failures = 0
    private(set) var lockedUntil: Date?

    func secondsRemaining(at now: Date) -> Int {
        max(0, Int(ceil(lockedUntil?.timeIntervalSince(now) ?? 0)))
    }

    mutating func recordFailure(at now: Date) {
        guard secondsRemaining(at: now) == 0 else { return }
        failures += 1
        if failures >= 5 {
            failures = 0
            lockedUntil = now.addingTimeInterval(60)
        }
    }
}
