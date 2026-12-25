import Foundation
import TallyCore
import Testing
@testable import TallyHistory

@Suite struct HistoryTests {
    // Before the folder, so the store closes its file while the folder still exists.
    private let store: HistoryStore
    private let folder: TemporaryFolder
    /// A whole minute an hour ago, inside every chart range.
    private let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60 - 3600)

    init() throws {
        folder = try TemporaryFolder()
        store = HistoryStore(directory: folder.url)
    }

    /// In the background the Mac is sampled every 5 seconds and its apps every 15.
    @Test func appsSampledLessOftenKeepTheirAverage() throws {
        for second in stride(from: 0.0, to: 1200, by: 5) {
            let snapshot = makeSnapshot(at: start + second, cpu: 20, download: 1_000_000)
            if second.truncatingRemainder(dividingBy: 15) == 0 {
                store.record(snapshot: snapshot, apps: [makeApp("Steady", cpu: 50)])
            } else {
                store.recordSystem(snapshot: snapshot)
            }
        }
        for range in [HistoryRange.hours24, .days7] {
            let average = try #require(store.topApps(.cpu, range: range, limit: 1).first?.value)
            #expect(abs(average - 50) < 1, "\(range.label)")
        }
        // 1 second for the first sample, then 239 of 5.
        #expect(store.totals().networkInLast7Days == 1_196_000_000)
    }

    @Test func quittingMidMinuteMergesBothHalves() throws {
        store.record(snapshot: makeSnapshot(at: start + 1, cpu: 20), apps: [makeApp("Editor", cpu: 100)])
        store.record(snapshot: makeSnapshot(at: start + 11, cpu: 20), apps: [makeApp("Editor", cpu: 100)])
        store.flush()
        store.record(snapshot: makeSnapshot(at: start + 21, cpu: 80), apps: [makeApp("Editor", cpu: 40)])
        store.flush()

        let points = store.series(.cpu, range: .hours12, buckets: 12)
        #expect(points.count == 1)
        let point = try #require(points.first)
        #expect(abs(point.value - (20 * 11 + 80 * 10) / 21) < 0.01)
        // The 24 hour range reads minute rows and the 7 day range hourly ones.
        for range in [HistoryRange.hours24, .days7] {
            let average = try #require(store.topApps(.cpu, range: range, limit: 1).first?.value)
            #expect(abs(average - (100 * 11 + 40 * 10) / 21) < 0.01, "\(range.label)")
        }
    }

    @Test func sleepIsNotCountedAsTraffic() {
        store.record(snapshot: makeSnapshot(at: start - 8 * 3600, download: 1_000_000), apps: [])
        store.record(snapshot: makeSnapshot(at: start, download: 1_000_000), apps: [])
        #expect(store.totals().networkInLast7Days == 61_000_000)
    }

    @Test func clearingDropsMinutesStillInMemory() {
        for second in stride(from: 0.0, to: 300, by: 5) {
            store.record(snapshot: makeSnapshot(at: start + second, download: 1_000_000), apps: [makeApp("Browser", cpu: 5, diskWrite: 5000)])
        }
        store.clearAll()
        #expect(store.totals().networkInLast30Days == 0)
        #expect(store.topApps(.diskWrite, range: .hours24, limit: 5).isEmpty)
        #expect(store.topApps(.diskWrite, range: .days7, limit: 5).isEmpty)
    }

    @Test func damagedFileIsSetAsideAndRecordingGoesOn() throws {
        let damagedFolder = try TemporaryFolder()
        try Data(repeating: 0x5A, count: 65536).write(to: damagedFolder.url.appendingPathComponent("history.sqlite"))
        let recovered = HistoryStore(directory: damagedFolder.url)
        recovered.record(snapshot: makeSnapshot(at: start, download: 1_000_000), apps: [])
        recovered.flush()
        #expect(recovered.totals().networkInLast7Days == 1_000_000)
        #expect(FileManager.default.fileExists(atPath: damagedFolder.url.appendingPathComponent("history.damaged.sqlite").path))
    }
}

@Suite struct HistoryDatabaseTests {
    private let folder: TemporaryFolder
    private let fileURL: URL
    private let now: Int64 = 1_800_000_000

    init() throws {
        folder = try TemporaryFolder()
        fileURL = folder.url.appendingPathComponent("history.sqlite")
    }

    private func insert(_ names: [String], at minute: Int64, into database: HistoryDatabase) {
        var record = MinuteRecord(minute: minute, sequence: UInt64(minute))
        record.add(makeSnapshot(at: Date(timeIntervalSince1970: TimeInterval(minute)), cpu: 10), interval: 60)
        record.add(apps: names.map { makeApp($0, cpu: 10) }, interval: 60)
        database.insert(record)
    }

    @Test func pruningKeepsTheMacAndLastingAppsForGood() {
        let database = HistoryDatabase(fileURL: fileURL)
        let old = (now - 40 * 86400) / 3600 * 3600
        for hour in 0..<3 { insert(hour == 0 ? ["Lasting", "Passing"] : ["Lasting"], at: old + Int64(hour) * 3600, into: database) }
        insert(["Recent"], at: now, into: database)

        #expect(Set(database.yearApps(from: 0, to: now + 3600).map(\.name)) == ["Lasting", "Recent"])
        #expect(database.yearHours(from: 0, to: now + 60, offset: 0).reduce(0) { $0 + $1.seconds } == 240)
        // Minute rows per app only serve the 24 hour range.
        #expect(database.appTotals(metric: .cpu, from: 0, hourly: false).map(\.name) == ["Recent"])
    }

    /// The tables exactly as Tally 1.0 made them. Never edit this: it stands for files people already have.
    private static let version1Schema = """
    CREATE TABLE system_minute (minute INTEGER PRIMARY KEY, seconds REAL NOT NULL, cpu REAL NOT NULL, memory REAL NOT NULL,
        gpu REAL NOT NULL, gpu_peak REAL NOT NULL, battery REAL, power REAL, cpu_temperature REAL, disk_read INTEGER NOT NULL,
        disk_write INTEGER NOT NULL, network_in INTEGER NOT NULL, network_out INTEGER NOT NULL);
    CREATE TABLE apps (id INTEGER PRIMARY KEY, key TEXT NOT NULL UNIQUE, name TEXT NOT NULL, bundle_path TEXT);
    CREATE TABLE app_minute (minute INTEGER NOT NULL, app_id INTEGER NOT NULL, cpu REAL NOT NULL, memory REAL NOT NULL,
        gpu REAL NOT NULL, power REAL NOT NULL, disk_read INTEGER NOT NULL, disk_write INTEGER NOT NULL,
        network_in INTEGER NOT NULL, network_out INTEGER NOT NULL, PRIMARY KEY (minute, app_id)) WITHOUT ROWID;
    CREATE TABLE app_hour (hour INTEGER NOT NULL, app_id INTEGER NOT NULL, cpu REAL NOT NULL, memory REAL NOT NULL,
        gpu REAL NOT NULL, power REAL NOT NULL, disk_read INTEGER NOT NULL, disk_write INTEGER NOT NULL,
        network_in INTEGER NOT NULL, network_out INTEGER NOT NULL, PRIMARY KEY (hour, app_id)) WITHOUT ROWID;
    CREATE TABLE meta (key TEXT PRIMARY KEY, value REAL NOT NULL);
    INSERT INTO system_minute VALUES (1799999940, 60, 25, 8e9, 5, 9, 80, 12, 55, 1000, 2000, 3000, 4000);
    INSERT INTO apps VALUES (1, '/Applications/Editor.app', 'Editor', '/Applications/Editor.app');
    INSERT INTO app_hour VALUES (1799996400, 1, 1500, 6e10, 0, 60, 1, 2, 3, 4);
    """

    private func writeFile(version: Int) throws {
        let connection = try #require(SQLiteConnection(path: fileURL.path))
        #expect(connection.execute(Self.version1Schema + "PRAGMA user_version = \(version);"))
        connection.close()
    }

    @Test func fileFromTheFirstReleaseKeepsItsHistory() throws {
        try writeFile(version: 1)
        let database = HistoryDatabase(fileURL: fileURL)
        insert(["Editor"], at: now, into: database)
        let hours = database.yearHours(from: 0, to: now + 60, offset: 0)
        #expect(hours.reduce(0) { $0 + $1.seconds } == 120)
        let apps = database.yearApps(from: 0, to: now + 3600)
        let app = try #require(apps.first)
        #expect(apps.count == 1 && app.name == "Editor")
        #expect(abs(app.cpu - 2100) < 0.001)
    }

    /// Someone who goes back to an older Tally keeps the history the newer one wrote.
    @Test func fileFromANewerReleaseIsLeftAlone() throws {
        try writeFile(version: Int(HistoryDatabase.schemaVersion) + 1)
        let database = HistoryDatabase(fileURL: fileURL)
        insert(["Editor"], at: now, into: database)
        database.close()
        let connection = try #require(SQLiteConnection(path: fileURL.path))
        #expect(connection.scalar("SELECT COUNT(*) FROM system_minute WHERE minute = 1799999940") == 1)
        #expect(connection.scalar("PRAGMA user_version") == HistoryDatabase.schemaVersion + 1)
    }
}
