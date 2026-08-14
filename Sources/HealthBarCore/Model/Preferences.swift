import Foundation
import Combine

/// Which stats appear in the menu bar and in what order.
///
/// `order` holds every stat the user has seen, menu-bar-visible or not, so the
/// expanded view's drag-to-reorder applies to the whole list (R5). `visible`
/// is the subset shown in the menu bar row (R4).
@MainActor
public final class Preferences: ObservableObject {
    @Published public private(set) var order: [StatID] = []
    @Published public private(set) var visible: Set<StatID> = []

    /// First-run selection (A4): a glanceable pair, instantly reconfigurable.
    public static let defaultVisible: [StatID] = [.cpuUsage, .memoryUsed]

    private let defaults: UserDefaults
    private let orderKey = "statOrder"
    private let visibleKey = "visibleStats"

    /// Stats that exist on this Mac. Anything saved but no longer available
    /// (or newly added in an app update) is reconciled against this on load.
    private let availableStats: [StatID]

    public init(defaults: UserDefaults = .standard, availableStats: [StatID]) {
        self.defaults = defaults
        self.availableStats = availableStats
        load()
    }

    // MARK: - Load / save

    private func load() {
        let savedOrder = (defaults.array(forKey: orderKey) as? [String])?
            .compactMap(StatID.init(rawValue:)) ?? []

        // Keep the saved order, drop stats that no longer exist, and append any
        // stat the user has never seen at the end.
        let known = Set(savedOrder)
        order = savedOrder.filter { availableStats.contains($0) }
            + availableStats.filter { !known.contains($0) }

        if let savedVisible = defaults.array(forKey: visibleKey) as? [String] {
            visible = Set(savedVisible.compactMap(StatID.init(rawValue:)))
                .intersection(availableStats)
        } else {
            // R1: no saved preferences → first-run default.
            visible = Set(Self.defaultVisible.filter { availableStats.contains($0) })
            save()
        }
    }

    private func save() {
        defaults.set(order.map(\.rawValue), forKey: orderKey)
        defaults.set(Array(visible).map(\.rawValue), forKey: visibleKey)
    }

    // MARK: - Mutation

    /// Stats shown in the menu bar, in the user's order.
    public var menuBarStats: [StatID] {
        order.filter { visible.contains($0) }
    }

    public func isVisible(_ stat: StatID) -> Bool {
        visible.contains(stat)
    }

    public func setVisible(_ stat: StatID, _ isVisible: Bool) {
        if isVisible {
            visible.insert(stat)
        } else {
            visible.remove(stat)
        }
        save()
    }

    public func toggle(_ stat: StatID) {
        setVisible(stat, !isVisible(stat))
    }

    /// Matches SwiftUI's `onMove` contract: `destination` is an index into the
    /// list *before* the moved elements are removed. Implemented here rather
    /// than using SwiftUI's collection helper so this module stays UI-free.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moved = source.map { order[$0] }
        let remainder = order.enumerated()
            .filter { !source.contains($0.offset) }
            .map(\.element)

        let insertionPoint = destination - source.filter { $0 < destination }.count
        order = remainder
        order.insert(contentsOf: moved, at: insertionPoint.clamped(to: 0...remainder.count))
        save()
    }

    public func resetToDefaults() {
        order = availableStats
        visible = Set(Self.defaultVisible.filter { availableStats.contains($0) })
        save()
    }
}
