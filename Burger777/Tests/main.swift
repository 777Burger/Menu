import Foundation

// Portable tests. Compile with Core/*.swift only, separate from the iPad target.
private var checks = 0
private func check(_ condition: @autoclosure () -> Bool, _ label: String, line: UInt = #line) {
    guard condition() else { fatalError("Line \(line): \(label)") }
    checks += 1
}

private let home = MenuAddress.original
check(home.absoluteString == "https://777burger.github.io/Menu/", "default URL")
check(MenuAddress.parse("  \(home)\n") == home, "remove pasted whitespace")
for bad in ["http://777burger.github.io/Menu/", "mailto:a@example.org", "tel:777",
            "file:///etc/hosts", "javascript:alert(1)", "https://", "//777burger.github.io",
            "https://name:pin@777burger.github.io", "https://invalid domain/", "https://example.com:80000",
            "https://example.com\\@777burger.github.io/", "https://:443/test"] {
    check(MenuAddress.parse(bad) == nil, "reject \(bad)")
}
for allowed in ["https://777BURGER.github.io/menu2/", "https://777burger.github.io:443/Menu/#top",
                "https://777burger.github.io/Menu/?day=1"] {
    check(MenuAddress.permits(URL(string: allowed), from: home), "same origin \(allowed)")
}
for blocked in ["https://777burger.github.io:8080", "https://777burger.github.io.evil.example/",
                "https://sub.777burger.github.io/", "https://777burger.github.io@evil.example",
                "https://github.io", "https://example.org", "data:text/html,hello",
                "http://777burger.github.io:443", "about:blank"] {
    check(!MenuAddress.permits(URL(string: blocked), from: home), "outside origin \(blocked)")
}
check(!MenuAddress.permits(nil, from: home), "empty request")
check(MenuAddress.isOriginalGallery(home), "disable timers on original gallery")
check(MenuAddress.isOriginalGallery(URL(string: "https://777burger.github.io/Menu/index.html?x=1")!), "index variant")
check(!MenuAddress.isOriginalGallery(URL(string: "https://example.com/Menu/")!), "custom site JS")
let custom = URL(string: "https://example.com:8088/menu/")!
check(MenuAddress.permits(URL(string: "https://example.com:8088/item/")!, from: custom), "custom port")
check(!MenuAddress.permits(URL(string: "https://example.com")!, from: custom), "custom port mismatch")

private var config = Burger777Configuration()
let suite = "test.Burger777.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let testDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
let testFile = testDirectory.appendingPathComponent("Burger777-settings.json")
defer { try? FileManager.default.removeItem(at: testDirectory) }
let store = ConfigurationStore(defaults: defaults, directory: testDirectory)
check(store.read() == config, "factory settings")
config.home = custom
config.idleSeconds = 10
config.pointsPerSecond = 55
config.autoScroll = false
config.refreshMinutes = 0
config.showLogo = true
defaults.set(try JSONEncoder().encode(config), forKey: "configuration.v1")
check(store.read() == config, "read settings saved before the update")
var corrupt = config
corrupt.idleSeconds = -5
defaults.set(try JSONEncoder().encode(corrupt), forKey: "configuration.v1")
check(store.read() == Burger777Configuration(), "out-of-range data")
defaults.set(Data([0xff]), forKey: "configuration.v1")
check(store.read() == Burger777Configuration(), "malformed data")
try store.save(config)
check(store.read() == config, "all settings persist")
defaults.removeObject(forKey: "configuration.v1")
check(ConfigurationStore(defaults: defaults, directory: testDirectory).read() == config, "cold read from disk")
do {
    try store.save(corrupt)
    fatalError("invalid settings were accepted")
} catch ConfigurationStore.Failure.invalidSettings {}
check(store.read() == config, "invalid save keeps previous settings")
try store.save(config)
try Data([0xff]).write(to: testFile)
check(store.read() == config, "recover settings from the defaults mirror")
var second = config
second.home = home
second.autoScroll = true
second.refreshMinutes = 1440
second.pointsPerSecond = 150
second.idleSeconds = 600
second.showLogo = false
try store.save(second)
check(store.read() == second, "replacement survives a new read")
let unwritable = ConfigurationStore(defaults: defaults, directory: testFile)
do {
    try unwritable.save(config)
    fatalError("save reported success with an unavailable directory")
} catch {
    check(store.read() == second, "write failure preserves the previous snapshot")
}

let t0 = Date(timeIntervalSince1970: 1_700_000_000)
func t(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }
var plan = RefreshPlan()
check(plan.isDue(at: t0, intervalMinutes: 0), "first load cannot be disabled")
plan.succeeded(at: t0)
check(!plan.isDue(at: t(299), intervalMinutes: 5), "not yet due")
check(plan.isDue(at: t(300), intervalMinutes: 5), "on time")
check(plan.isDue(at: t(900), intervalMinutes: 5), "overdue when app resumes")
check(!plan.isDue(at: t(9999), intervalMinutes: 0), "manual mode")
check(plan.isDue(at: t(-10), intervalMinutes: 5), "recover from a backward clock change")
var elapsed = 0.0
for delay: Double in [5, 10, 20, 40, 60, 60] {
    plan.failed(at: t(elapsed))
    check(!plan.isDue(at: t(elapsed + delay - 1), intervalMinutes: 1), "backoff overrides schedule")
    elapsed += delay
    check(plan.isDue(at: t(elapsed), intervalMinutes: 0), "retry even in manual mode")
    check(plan.lastSuccess == t0, "failed refresh never updates success time")
}
plan.succeeded(at: t(500))
plan.failed(at: t(501))
check(plan.retryAt == t(506), "success resets retry delay")

var throttle = PINThrottle()
for _ in 1...4 { throttle.recordFailure(at: t0) }
check(throttle.secondsRemaining(at: t0) == 0, "no early lock")
throttle.recordFailure(at: t0)
check(throttle.secondsRemaining(at: t0) == 60, "lock after five failures")
let restored = try JSONDecoder().decode(PINThrottle.self, from: JSONEncoder().encode(throttle))
check(restored.secondsRemaining(at: t(59.1)) == 1, "lock persists and rounds up")
check(restored.secondsRemaining(at: t(60)) == 0, "lock expires")

var motion = ScrollPlan(now: 0)
func step(_ now: Double, _ y: Double = 0, _ limit: Double = 100) -> ScrollPlan.Action {
    motion.step(now: now, position: y, limit: limit, configuration: config)
}
check(step(5) == .none, "auto-scroll disabled")
motion.touched(at: 10)
check(step(19, 60) == .none, "hold until idle")
motion.touched(at: 19)
check(step(20, 60) == .none, "touch resets timer")
check(step(29, 60) == .returnToTop, "idle return still works when auto-scroll is off")
check(step(30, 0) == .none, "no repeated returns")
config.autoScroll = true
config.pointsPerSecond = 40
check(step(30.5) == .none, "pause at top")
check(step(31) == .move(0), "initial frame")
check(step(31.0625) == .move(2.5), "distance proportional to time")
check(step(31.125, 2) == .move(5), "preserve fractional offset")
check(step(32, 99) == .move(100), "clamp at bottom")
check(step(33, 100) == .none, "start bottom dwell")
check(step(35.99, 100) == .none, "read last item")
check(step(36, 100) == .returnToTop, "loop after three seconds")
check(step(39, 0, 0) == .none, "short page stays still")
check(step(40, 100) == .none, "another bottom dwell")
motion.touched(at: 42)
check(step(43, 100) == .none, "touch cancels pending loop")
check(step(52, 100) == .returnToTop, "resume after full idle duration")
for fps in [15, 30, 60, 120] {
    motion = ScrollPlan(now: 0)
    config.pointsPerSecond = 5
    var location = 0.0
    for frame in 0...fps*10 {
        if case .move(let y) = step(2 + Double(frame)/Double(fps), location) {
            location = y.rounded()
        }
    }
    check(abs(location - 50) < 1, "5 pt/s independent of frame rate at \(fps) Hz")
}
print("Passed \(checks) checks in Burger777 Core.")
