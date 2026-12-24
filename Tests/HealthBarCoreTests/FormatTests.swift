import Testing
@testable import HealthBarCore

@Suite struct FormatTests {
    /// RAM is quoted in binary units, disk and network in decimal ones.
    @Test func memoryIsBinaryAndBytesAreDecimal() {
        #expect(Format.memory(17_179_869_184) == "16 GB")
        #expect(Format.bytes(17_179_869_184) == "17 GB")
    }

    @Test func percentIsClamped() {
        #expect(Format.percent(-0.5) == "0%")
        #expect(Format.percent(0.424) == "42%")
        #expect(Format.percent(1.7) == "100%")
    }

    @Test func durations() {
        #expect(Format.duration(59) == "0m")
        #expect(Format.duration(4 * 3600 + 12 * 60) == "4h 12m")
        #expect(Format.duration(3 * 86_400 + 4 * 3600) == "3d 4h")
    }
}
