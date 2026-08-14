import Foundation

/// Assembles every stat provider. The engine treats a stat as nonexistent if no
/// provider claims it, so this list defines the app's full stat surface.
public enum ProviderRegistry {
    @MainActor
    public static func makeAll() -> [StatProvider] {
        [
            CPUProvider(),
            MemoryProvider(),
            DiskProvider(),
            NetworkProvider(),
            BatteryProvider(),
            SystemProvider(),
            SensorProvider(),
            GPUProvider()
        ]
    }
}
