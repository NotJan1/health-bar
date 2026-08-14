import Foundation
import os

/// Minimal logging. Sensor failures are logged once each (see `StatsEngine`) so
/// a permanently-broken key doesn't spam the log every tick.
public enum Log {
    private static let logger = Logger(subsystem: "com.healthbar", category: "stats")

    public static func warning(_ message: String) {
        logger.warning("\(message, privacy: .public)")
    }

    public static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }
}
