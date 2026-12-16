import Foundation

/// Wall time is intentional. A due refresh must survive suspension of the app.
struct RefreshPlan {
    private(set) var lastSuccess: Date?
    private(set) var retryAt: Date?
    private var failureCount = 0

    func isDue(at now: Date, intervalMinutes: Int) -> Bool {
        if let retryAt { return now >= retryAt }
        guard let lastSuccess else { return true }
        return intervalMinutes > 0 &&
            (now < lastSuccess || now.timeIntervalSince(lastSuccess) >= Double(intervalMinutes) * 60)
    }

    mutating func succeeded(at now: Date) {
        lastSuccess = now
        retryAt = nil
        failureCount = 0
    }

    mutating func failed(at now: Date) {
        let delays: [TimeInterval] = [5, 10, 20, 40, 60]
        retryAt = now.addingTimeInterval(delays[failureCount])
        failureCount = min(delays.count - 1, failureCount + 1)
    }
}
