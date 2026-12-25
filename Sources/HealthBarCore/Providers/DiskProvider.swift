import Foundation
import IOKit
import IOKit.storage

public final class DiskProvider: StatProvider {
    private let lock = NSLock()
    private var meter = RateMeter()

    public init() {
        // Prime the counters so the first displayed rate is a real interval.
        _ = sampleRates()
    }

    public var stats: [StatID] { [.diskFree, .diskRead, .diskWrite] }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .diskFree: return readFreeSpace()
        case .diskRead: return readRate(\.received)
        case .diskWrite: return readRate(\.sent)
        default: return .unavailable
        }
    }

    // MARK: - Free space

    private func readFreeSpace() -> StatReading {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey
        ]) else { return .unavailable }

        // "Important usage" is what Finder reports as available: it counts
        // purgeable space the system would free up if asked.
        guard let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity else { return .unavailable }

        return StatReading(
            compact: Format.bytes(Double(available)),
            detail: "\(Format.bytes(Double(available))) free of \(Format.bytes(Double(total)))"
        )
    }

    // MARK: - Throughput

    private func readRate(_ direction: KeyPath<RateMeter.Rate, Double>) -> StatReading {
        switch sampleRates() {
        case .failed: return .unavailable
        case .measuring: return .measuring
        case .rate(let rate): return StatReading(compact: Format.throughput(rate[keyPath: direction]))
        }
    }

    private func sampleRates() -> RateMeter.Result {
        lock.lock(); defer { lock.unlock() }
        return meter.update(Self.cumulativeBytes())
    }

    /// Lifetime byte counters for every block storage driver.
    private static func cumulativeBytes() -> [String: RateMeter.Counters]? {
        var iterator = io_iterator_t()
        let matching = IOServiceMatching("IOBlockStorageDriver")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totals: [String: RateMeter.Counters] = [:]

        while case let drive = IOIteratorNext(iterator), drive != 0 {
            defer { IOObjectRelease(drive) }

            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(drive, &id) == KERN_SUCCESS,
                  let statistics = IORegistryEntryCreateCFProperty(
                      drive, kIOBlockStorageDriverStatisticsKey as CFString, kCFAllocatorDefault, 0
                  )?.takeRetainedValue() as? [String: Any] else { continue }

            func bytes(_ key: String) -> UInt64 { (statistics[key] as? NSNumber)?.uint64Value ?? 0 }
            totals[String(id)] = .init(
                received: bytes(kIOBlockStorageDriverStatisticsBytesReadKey),
                sent: bytes(kIOBlockStorageDriverStatisticsBytesWrittenKey)
            )
        }

        return totals.isEmpty ? nil : totals
    }
}
