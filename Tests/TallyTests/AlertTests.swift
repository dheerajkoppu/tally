import Foundation
import TallyCore
import Testing
@testable import TallyHistory

/// `swift test` has no bundle identifier, so nothing here can reach Notification Center; Xcode's test runner has one.
@Suite(.enabled(if: Bundle.main.bundleIdentifier == nil)) struct AlertTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let gibibyte = 1_073_741_824.0

    /// The minutes at which new alerts appear while an app is sampled every 5 seconds.
    private func alertMinutes(for minutes: Double, engine: AlertEngine = AlertEngine(), app: (Double) -> AppUsage) -> [Double] {
        var seen = Set<String>()
        var fired: [Double] = []
        for second in stride(from: 0, through: minutes * 60, by: 5) {
            let snapshot = makeSnapshot(at: Self.start + second)
            for alert in engine.evaluate(snapshot: snapshot, apps: [app(second / 60)]) where seen.insert(alert.id).inserted {
                fired.append(second / 60)
            }
        }
        return fired
    }

    @Test func busyAppAlertsAfterTenMinutesThenHourly() {
        #expect(alertMinutes(for: 100) { _ in makeApp("Busy", cpu: 90) } == [10, 70])
    }

    @Test func burstsAreNotSustainedLoad() {
        #expect(alertMinutes(for: 60) { minute in
            makeApp("Bursty", cpu: Int(minute) % 2 == 0 ? 130 : 0, diskWrite: Int(minute * 2) % 2 == 0 ? 120_000_000 : 0)
        } == [])
    }

    @Test func steadyMemoryGrowthAlertsButAJumpDoesNot() {
        let growing = alertMinutes(for: 45) { makeApp("Leaky", memory: UInt64((4 + $0 * 0.1) * Self.gibibyte)) }
        #expect(growing.count == 1)
        let jumping = alertMinutes(for: 45) { makeApp("Opened", memory: UInt64(($0 < 15 ? 1 : 5) * Self.gibibyte)) }
        #expect(jumping == [])
    }

    @Test func relaunchStartsOver() {
        // Each run grows by 1.6 GB, under the 2 GB limit; the two together pass it.
        let fired = alertMinutes(for: 32) { minute in
            makeApp("Relaunched", memory: UInt64((2 + minute * 0.1) * Self.gibibyte), pid: minute < 16 ? 1 : 2)
        }
        #expect(fired == [])
    }

    @Test func dismissedAlertStaysAway() throws {
        let engine = AlertEngine()
        var first: AlertItem?
        for second in stride(from: 0.0, through: 60 * 60, by: 5) {
            let alerts = engine.evaluate(snapshot: makeSnapshot(at: Self.start + second), apps: [makeApp("Busy", cpu: 90)])
            if let first {
                #expect(alerts.isEmpty, "\(first.title) came back after \(second) s")
            } else if let alert = alerts.first {
                first = alert
                engine.dismiss(alert)
            }
        }
        #expect(first != nil)
    }
}
