import Foundation

/// All distances are UIKit points, time is in seconds. Preserve fractional travel
/// between frames so low speeds work even when the scroll view rounds its offset.
struct ScrollPlan {
    enum Action: Equatable {
        case none
        case move(Double)
        case returnToTop
    }

    private var lastInput: TimeInterval?
    private var bottomSince: TimeInterval?
    private var resumeAt: TimeInterval
    private var previousFrame: TimeInterval?
    private var offset: Double?

    init(now: TimeInterval) {
        resumeAt = now + 2
    }

    mutating func touched(at now: TimeInterval) {
        lastInput = now
        bottomSince = nil
        previousFrame = nil
        offset = nil
    }

    mutating func step(now: TimeInterval, position: Double, limit: Double,
                       configuration: Burger777Configuration) -> Action {
        if let lastInput {
            guard now - lastInput >= Double(configuration.idleSeconds) else { return .none }
            self = ScrollPlan(now: now)
            return .returnToTop
        }
        guard configuration.autoScroll, limit > 0, now >= resumeAt else { return .none }
        if position >= limit - 0.5 {
            if let bottomSince, now - bottomSince >= 3 {
                self = ScrollPlan(now: now)
                return .returnToTop
            }
            bottomSince = bottomSince ?? now
            offset = nil
            previousFrame = nil
            return .none
        }
        bottomSince = nil
        let dt = min(0.1, max(0, now - (previousFrame ?? now)))
        previousFrame = now
        let start = offset.flatMap { abs($0 - position) < 1.5 ? $0 : nil } ?? position
        let next = min(limit, start + dt * Double(configuration.pointsPerSecond))
        offset = next
        return .move(next)
    }
}
