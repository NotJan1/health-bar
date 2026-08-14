import Foundation

/// A source for one or more stats. Providers are polled on a background queue
/// and must be safe to call from it.
public protocol StatProvider: AnyObject {
    /// The stats this provider can supply.
    var stats: [StatID] { get }

    /// False when the hardware simply isn't present — a fanless Mac, a desktop
    /// with no battery. Unavailable stats are hidden from the picker entirely
    /// rather than shown permanently as "–".
    func isAvailable(_ id: StatID) -> Bool

    /// Current value, or `.unavailable` if this read failed (R6).
    func read(_ id: StatID) -> StatReading
}

public extension StatProvider {
    func isAvailable(_ id: StatID) -> Bool { true }
}
