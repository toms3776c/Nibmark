import Foundation

/// How long an untouched thumbnail stays on screen. The raw value is in seconds,
/// with zero for never.
public enum ThumbnailTimeout: Int, CaseIterable, Sendable {
    case never = 0
    case tenSeconds = 10
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case oneMinute = 60

    public var title: String {
        switch self {
        case .never: return "消さない"
        case .tenSeconds: return "10秒"
        case .fifteenSeconds: return "15秒"
        case .thirtySeconds: return "30秒"
        case .oneMinute: return "1分"
        }
    }
}

/// The time a thumbnail has gone unattended.
public struct ThumbnailCountdown {
    private var elapsed: TimeInterval = 0

    public init() {}

    /// True once the time is up. While the thumbnail is held, as by the mouse
    /// resting on it, the count starts over.
    public mutating func advance(by interval: TimeInterval, isHeld: Bool, timeout: ThumbnailTimeout) -> Bool {
        guard !isHeld, timeout != .never else {
            elapsed = 0
            return false
        }
        elapsed += interval
        return elapsed >= TimeInterval(timeout.rawValue)
    }
}
