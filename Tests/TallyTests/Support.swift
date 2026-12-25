import Foundation
import TallyCore

/// A folder of the test's own, removed when the test ends.
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tally-tests-\(UUID().uuidString)", isDirectory: true)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

func makeApp(_ name: String, cpu: Double = 0, memory: UInt64 = 0, diskWrite: Double = 0, pid: Int32 = 100) -> AppUsage {
    let path = "/Applications/\(name).app"
    var app = AppUsage(id: path, name: name, kind: .app, bundleIdentifier: nil, bundlePath: path, processes: [], mainPid: pid)
    app.cpuPercent = cpu
    app.memoryBytes = memory
    app.diskWriteBytesPerSecond = diskWrite
    return app
}

func makeSnapshot(at date: Date, cpu: Double = 0, download: Double = 0) -> SystemSnapshot {
    var snapshot = SystemSnapshot()
    snapshot.date = date
    snapshot.cpu.totalPercent = cpu
    snapshot.network.downloadBytesPerSecond = download
    return snapshot
}
