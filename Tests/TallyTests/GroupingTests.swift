import Foundation
import Testing
@testable import TallyProcesses

/// Uses apps every Mac has, since the grouper reads their Info.plist.
@Suite struct GroupingTests {
    private static let terminal = "/System/Applications/Utilities/Terminal.app"
    private static let calculator = "/System/Applications/Calculator.app"
    private static let terminalMain = process(10, terminal + "/Contents/MacOS/Terminal")

    private static func process(_ pid: Int32, _ path: String, parent: Int32 = 1, responsible: Int32? = nil, uid: UInt32 = getuid()) -> GroupingInput {
        let name = (path as NSString).lastPathComponent
        return GroupingInput(pid: pid, parentPid: parent, uid: uid, executablePath: path, executableName: name, responsiblePid: responsible, fallbackName: name)
    }

    /// The group of the last process.
    private func group(_ inputs: GroupingInput...) -> GroupKey? {
        AppGrouper(catalog: BundleCatalog(), runningApplications: RunningApplications()).assign(inputs).last?.key
    }

    @Test func devServerJoinsItsTerminal() {
        let shell = Self.process(11, "/bin/zsh", parent: 10)
        #expect(group(Self.terminalMain, shell, Self.process(12, "/opt/homebrew/bin/node", parent: 11)) == .bundle(Self.terminal))
        #expect(group(Self.terminalMain, Self.process(12, "/opt/homebrew/bin/node", responsible: 10)) == .bundle(Self.terminal))
    }

    @Test func helpersJoinTheOutermostApp() {
        let helper = "/Applications/Example.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper"
        #expect(group(Self.process(20, helper)) == .bundle("/Applications/Example.app"))
    }

    @Test func toolInsideAnAppJoinsTheAppThatRanIt() {
        let tool = Self.process(30, Self.calculator + "/Contents/Helpers/tool", parent: 10, responsible: 10)
        #expect(group(Self.terminalMain, tool) == .bundle(Self.terminal))
        // Calculator opened from Terminal answers to Terminal too, but its own helper still belongs to it.
        let calculator = Self.process(31, Self.calculator + "/Contents/MacOS/Calculator", parent: 10, responsible: 10)
        let launchedByMacOS = Self.process(32, Self.calculator + "/Contents/Helpers/tool", responsible: 10)
        #expect(group(Self.terminalMain, calculator, launchedByMacOS) == .bundle(Self.calculator))
        // Opened from Finder it answers to itself, and the tools it runs may still answer to Terminal.
        let opened = Self.process(33, Self.calculator + "/Contents/MacOS/Calculator")
        let launchedByCalculator = Self.process(34, Self.calculator + "/Contents/Helpers/tool", parent: 33, responsible: 10)
        #expect(group(Self.terminalMain, opened, launchedByCalculator) == .bundle(Self.calculator))
    }

    @Test func privilegedHelperJoinsTheAppItIsNamedAfter() {
        let helper = Self.process(40, "/Library/PrivilegedHelperTools/com.apple.Terminal.helper", uid: 0)
        #expect(group(Self.terminalMain, helper) == .bundle(Self.terminal))
    }

    @Test func daemonsAreMacOSAndLooseToolsStandAlone() {
        #expect(group(Self.process(50, "/usr/libexec/trustd", uid: 0)) == .system)
        #expect(group(Self.process(51, "/opt/homebrew/bin/redis-server")) == .tool("/opt/homebrew/bin/redis-server"))
    }

    @Test func parentLoopEnds() {
        #expect(group(Self.process(60, "/opt/a", parent: 61), Self.process(61, "/opt/b", parent: 60)) != nil)
    }
}

@Suite struct ToolOutputTests {
    @Test func nettopNamesMayHoldDotsAndCommas() {
        let totals = NetworkUsageReader.parse("""
        ,bytes_in,bytes_out,
        Google Chrome H.49280,249173651,14621611,
        Foo, Inc. v1.2.77,5000000000,7,
        """)
        #expect(totals.count == 2)
        #expect(totals[49280]?.bytesIn == 249_173_651)
        #expect(totals[77]?.bytesIn == 5_000_000_000)
        #expect(totals[77]?.bytesOut == 7)
    }

    @Test func psTimesAndThreads() {
        let plain = RestrictedProcessReader.parse("    1 398:20.25  23888\n   90 1:02:03.40 512\n", countingThreads: false)
        #expect(plain[1]?.cpuSeconds == 398 * 60 + 20.25)
        #expect(plain[1]?.residentBytes == 23888 * 1024)
        #expect(plain[90]?.cpuSeconds == 3723.4)

        let threads = RestrictedProcessReader.parse("""
        root 1 ?? 0.0 S 37T 0:01.00 0:02.00 1 0:03.00 2048
             1    0.0 S 37T 0:01.00 0:02.00 1 0:03.00 2048
        """, countingThreads: true)
        #expect(threads[1]?.threadCount == 2)
        #expect(threads[1]?.cpuSeconds == 3)
    }
}
