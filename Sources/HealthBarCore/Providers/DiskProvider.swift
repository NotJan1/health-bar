import Foundation
import IOKit
import IOKit.storage

public final class DiskProvider: StatProvider {
    private let lock = NSLock()
    private var previous: (read: Double, write: Double, time: Date)?
    private var rates: (read: Double, write: Double) = (0, 0)

    public init() {
        // Prime the counters so the first displayed rate is a real interval.
        _ = sampleRates()
    }

    public var stats: [StatID] { [.diskFree, .diskRead, .diskWrite] }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .diskFree: return readFreeSpace()
        case .diskRead:
            let rate = sampleRates()?.read ?? 0
            return StatReading(compact: Format.throughput(rate))
        case .diskWrite:
            let rate = sampleRates()?.write ?? 0
            return StatReading(compact: Format.throughput(rate))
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

    /// Reads cumulative byte counters from every block storage driver and
    /// converts them to a rate against the previous sample. Both `diskRead` and
    /// `diskWrite` share one sample so they describe the same interval.
    private func sampleRates() -> (read: Double, write: Double)? {
        lock.lock(); defer { lock.unlock() }

        guard let totals = Self.cumulativeBytes() else { return nil }
        let now = Date()

        defer { previous = (totals.read, totals.write, now) }

        guard let previous else { return (0, 0) }
        let elapsed = now.timeIntervalSince(previous.time)
        guard elapsed > 0.1 else { return rates }

        rates = (
            read: max(0, totals.read - previous.read) / elapsed,
            write: max(0, totals.write - previous.write) / elapsed
        )
        return rates
    }

    private static func cumulativeBytes() -> (read: Double, write: Double)? {
        var iterator = io_iterator_t()
        let matching = IOServiceMatching("IOBlockStorageDriver")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var read = 0.0
        var write = 0.0
        var found = false

        while case let drive = IOIteratorNext(iterator), drive != 0 {
            defer { IOObjectRelease(drive) }

            guard let statistics = IORegistryEntryCreateCFProperty(
                drive, kIOBlockStorageDriverStatisticsKey as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any] else { continue }

            found = true
            if let value = statistics[kIOBlockStorageDriverStatisticsBytesReadKey] as? NSNumber {
                read += value.doubleValue
            }
            if let value = statistics[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? NSNumber {
                write += value.doubleValue
            }
        }

        return found ? (read, write) : nil
    }
}
