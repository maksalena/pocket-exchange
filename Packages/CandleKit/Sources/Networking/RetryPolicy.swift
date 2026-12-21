import Foundation

/// Exponential backoff with jitter for transient failures.
public struct RetryPolicy: Sendable {
    public let maxAttempts: Int
    public let baseDelay: TimeInterval
    public let multiplier: Double
    public let maxDelay: TimeInterval
    /// 0…1 — share of the delay that is randomised.
    public let jitter: Double

    public init(maxAttempts: Int = 3, baseDelay: TimeInterval = 0.5, multiplier: Double = 2, maxDelay: TimeInterval = 8, jitter: Double = 0.2) {
        self.maxAttempts = max(1, maxAttempts)
        self.baseDelay = baseDelay
        self.multiplier = multiplier
        self.maxDelay = maxDelay
        self.jitter = min(max(jitter, 0), 1)
    }

    public static let `default` = RetryPolicy()
    public static let none = RetryPolicy(maxAttempts: 1)

    /// Delay before retry number `attempt` (1-based: the delay after the first failure is attempt 1).
    public func delay(forAttempt attempt: Int, random: Double = Double.random(in: 0...1)) -> TimeInterval {
        let raw = baseDelay * pow(multiplier, Double(max(0, attempt - 1)))
        let capped = min(raw, maxDelay)
        let spread = capped * jitter
        return max(0, capped - spread + 2 * spread * random)
    }

    public func shouldRetry(_ error: NetworkError, attempt: Int) -> Bool {
        attempt < maxAttempts && error.isTransient
    }
}

/// Abstracts sleeping so retry tests run instantly.
public protocol Sleeper: Sendable {
    func sleep(seconds: TimeInterval) async throws
}

public struct TaskSleeper: Sleeper {
    public init() {}
    public func sleep(seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
