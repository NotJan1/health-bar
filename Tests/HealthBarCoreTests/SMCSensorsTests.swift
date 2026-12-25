import Testing
@testable import HealthBarCore

@Suite struct SMCSensorsTests {
    @Test(arguments: ["Apple M1", "Apple M3 Max", "Apple M4"])
    func commonPrefixes(chip: String) {
        #expect(SMCSensors.group(of: "Tp01", chip: chip) == .cpu)
        #expect(SMCSensors.group(of: "Te05", chip: chip) == .cpu)
        #expect(SMCSensors.group(of: "Tg0f", chip: chip) == .gpu)
        #expect(SMCSensors.group(of: "TB0T", chip: chip) == nil)
    }

    @Test(arguments: ["Apple M3", "Apple M3 Pro", "Apple M3 Max", "Apple M3 Ultra"])
    func m3UsesTf(chip: String) {
        for key in ["Tf04", "Tf0E", "Tf44", "Tf4E"] { #expect(SMCSensors.group(of: key, chip: chip) == .cpu) }
        for key in ["Tf14", "Tf1A", "Tf24", "Tf2A"] { #expect(SMCSensors.group(of: key, chip: chip) == .gpu) }
    }

    @Test func tfIsIgnoredOnOtherChips() {
        #expect(SMCSensors.group(of: "Tf04", chip: "Apple M4") == nil)
    }
}
