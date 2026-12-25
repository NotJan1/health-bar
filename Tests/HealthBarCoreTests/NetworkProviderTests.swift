import Testing
@testable import HealthBarCore

@Suite struct NetworkProviderTests {
    @Test func listsPhysicalInterfacesOnly() throws {
        let totals = try #require(NetworkProvider.cumulativeBytes())
        #expect(!totals.keys.contains { $0.hasPrefix("lo") || $0.hasPrefix("utun") })
        #expect(totals.keys.contains { $0.hasPrefix("en") })
    }
}
