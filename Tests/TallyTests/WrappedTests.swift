import Foundation
import TallyCore
import Testing
@testable import TallyHistory

@Suite struct WrappedTests {
    private static let offset: Int64 = -8 * 3600
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: Int(offset))!
        return calendar
    }()

    private static func hour(_ month: Int, _ day: Int, _ hour: Int, seconds: Double = 3600, cpu: Double) -> YearHourRow {
        let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        let minute = Int64(date.timeIntervalSince1970)
        return YearHourRow(hour: (minute + offset) / 3600, seconds: seconds, cpuSeconds: cpu * seconds, hottest: cpu + 20,
                           networkIn: 1000, networkOut: 10, diskWrite: 100, firstMinute: minute, lastMinute: minute + 3540)
    }

    private static func app(_ key: String, _ name: String, cpu: Double, power: Double = 0) -> YearAppRow {
        YearAppRow(key: key, name: name, bundlePath: key, cpu: cpu, memory: 0, power: power, network: 0)
    }

    @Test func daysHoursAndMonthsAreLocal() throws {
        let hours = [
            Self.hour(1, 31, 23, cpu: 30), Self.hour(2, 1, 0, cpu: 10),
            Self.hour(2, 1, 9, cpu: 60), Self.hour(2, 1, 10, cpu: 20),
            // Too short to be the busiest anything.
            Self.hour(3, 5, 4, seconds: 60, cpu: 100),
        ]
        let summary = try #require(YearSummary.make(year: 2026, hours: hours, apps: [], offset: Self.offset, calendar: Self.calendar))
        #expect(summary.activeDays == 3)
        #expect(summary.monthlyHours[0] == 1)
        #expect(summary.monthlyHours[1] == 3)
        #expect(summary.busiestHour == 9)
        let busiestDay = try #require(summary.busiestDay)
        // February 1 averages 30 like January 31, and the earlier day wins a tie.
        #expect(Self.calendar.dateComponents([.month, .day], from: busiestDay) == DateComponents(month: 1, day: 31))
        #expect(summary.hottestCelsius == 120)
        #expect(summary.networkInBytes == 5000)
    }

    @Test func appsCountOnceAndMacOSNotAtAll() throws {
        let apps = [
            Self.app("system", "macOS", cpu: 1e9, power: 1e9),
            Self.app("/Applications/Browser.app", "Browser", cpu: 50_000),
            Self.app("/tmp/new/Editor.app", "Editor", cpu: 20_000, power: 3600),
            Self.app("/Applications/Editor.app", "Editor", cpu: 40_000, power: 7200),
        ]
        let summary = try #require(YearSummary.make(year: 2026, hours: [Self.hour(5, 5, 5, cpu: 5)], apps: apps, offset: Self.offset, calendar: Self.calendar))
        #expect(summary.appCount == 2)
        #expect(summary.topByCPU.map(\.name) == ["Editor", "Browser"])
        #expect(summary.topByCPU.first?.appID == "/Applications/Editor.app")
        #expect(summary.topByCPU.first?.value == 600)
        #expect(summary.topByEnergy?.value == 3)
    }

    @Test(arguments: [(11, nil), (12, 2026), (1, 2025), (2, nil)] as [(Int, Int?)])
    func offeredInDecemberAndJanuary(month: Int, year: Int?) throws {
        let date = try #require(Self.calendar.date(from: DateComponents(year: 2026, month: month, day: 15)))
        #expect(WrappedModel.year(on: date, calendar: Self.calendar) == year)
    }
}
