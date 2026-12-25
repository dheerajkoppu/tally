import TallyCore
import Testing
@testable import TallyExtras
@testable import TallyFanHelper

@Suite struct FormatTests {
    @Test func memoryIsBinaryAndDiskIsDecimal() {
        #expect(Format.memory(1 << 30).text == "1.00 GB")
        #expect(Format.memory(458 << 20).text == "458 MB")
        #expect(Format.storage(1_000_000_000).text == "1.00 GB")
        #expect(Format.storage(1_995_218_165_760).text == "2.00 TB")
        #expect(Format.total(1_200_000_000_000).text == "1.2 TB")
        #expect(Format.rate(5_300_000).text == "5.3 MB/s")
    }

    /// Rounding up to the next unit must carry into it.
    @Test func roundingCarriesIntoTheNextUnit() {
        #expect(Format.memory((1 << 30) - 1).text == "1.00 GB")
        #expect(Format.storage(999_999_999).text == "1.00 GB")
        #expect(Format.total(999_999_999).text == "1.0 GB")
        #expect(Format.rate(999_999).text == "1.0 MB/s")
        #expect(Format.power(0.9999).text == "1.0 W")
    }

    @Test func netPowerCarriesItsSign() {
        #expect(Format.netPower(12.4).text == "+12.4 W")
        #expect(Format.netPower(-3.1).text == "−3.1 W")
        #expect(Format.netPower(-0.0001).text == "0 mW")
    }
}

@Suite struct UpdateTests {
    @Test(arguments: [("1.10.0", "1.9.9", true), ("1.2", "1.1.9", true), ("1.1.2", "1.1.2", false), ("1.1", "1.1.0", false), ("1.0.9", "1.1", false)])
    func versionsCompareByNumber(candidate: String, current: String, isNewer: Bool) {
        #expect(UpdateInstaller.isVersion(candidate, newerThan: current) == isNewer)
    }
}

/// These bytes go to the fan controller as root.
@Suite struct FanEncodingTests {
    @Test func speedsMatchTheControllersFormats() {
        #expect(SMCValue.encode(2500, type: "flt ", size: 4) == [0x00, 0x40, 0x1C, 0x45])
        #expect(SMCValue.encode(2500, type: "fpe2", size: 2) == [0x27, 0x10])
        #expect(SMCValue.decode([0x00, 0x40, 0x1C, 0x45], type: "flt ") == 2500)
        #expect(SMCValue.decode([0x27, 0x10], type: "fpe2") == 2500)
    }

    @Test func speedsThatDoNotFitAreRefused() {
        #expect(SMCValue.encode(20_000, type: "fpe2", size: 2) == nil)
        #expect(SMCValue.encode(-1, type: "fpe2", size: 2) == nil)
        #expect(SMCValue.encode(2500, type: "flt ", size: 2) == nil)
    }
}
