import Foundation
import TallyCore
import Testing
@testable import TallyMenuBar
@testable import TallyProjects

@Suite struct ProjectTests {
    private let folder: TemporaryFolder
    private let locator: ProjectLocator

    init() throws {
        folder = try TemporaryFolder()
        locator = ProjectLocator(home: folder.url.path)
    }

    private func add(_ path: String) throws {
        let file = URL(fileURLWithPath: locator.home + "/" + path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
    }

    private func root(_ path: String) -> String? {
        locator.root(from: locator.home + "/" + path, now: Date()).map { String($0.dropFirst(locator.home.count + 1)) }
    }

    @Test func projectIsTheNearestMarkedFolderOutsideDependencies() throws {
        try add("shop/package.json")
        try add("shop/node_modules/vite/package.json")
        try add("shop/apps/web/package.json")
        #expect(root("shop/node_modules/vite/bin") == "shop")
        #expect(root("shop/apps/web/src") == "shop/apps/web")
        #expect(root("shop/apps") == "shop")
    }

    @Test func homeAndHiddenFoldersAreNeverProjects() throws {
        try add(".git/HEAD")
        try add(".config/tool/package.json")
        #expect(root("notes") == nil)
        #expect(root(".config/tool") == nil)
    }

    @Test func agentsAndLanguageServersAreNotDevServers() {
        #expect(DevServerClassifier.isExcludedByArguments(["node", "/opt/lib/node_modules/@anthropic-ai/claude-code/cli.js"]))
        #expect(DevServerClassifier.isExcludedByArguments(["node", "--max-old-space-size=3072", "/app/node_modules/typescript/lib/tsserver.js"]))
        #expect(!DevServerClassifier.isExcludedByArguments(["node", "/Users/me/shop/node_modules/.bin/vite", "--port", "5173"]))
        let python = "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"
        #expect(!DevServerClassifier.isObviouslyExcluded(normalizedName: "python", executablePath: python))
        #expect(DevServerClassifier.isObviouslyExcluded(normalizedName: "node", executablePath: "/Applications/Slack.app/Contents/MacOS/node"))
    }
}

@Suite struct ProjectStopTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func project(_ name: String, _ processes: [(pid: Int32, port: Int)], startedAt: Date) -> Project {
        Project(name: name, path: "/" + name, processes: processes.map {
            DevProcess(pid: $0.pid, name: "node", kind: .node, commandLine: "", ports: [$0.port], memoryBytes: 1 << 29, cpuPercent: 0,
                       startDate: startedAt, lastActiveDate: nil, activity: .working)
        })
    }

    @Test func reusedPidCountsAsStoppedButItsPortIsHeld() throws {
        var tracker = ProjectStopTracker()
        tracker.begin(stopping: [1, 2], in: [project("shop", [(1, 3000), (2, 4000)], startedAt: start)], at: start)
        tracker.update(with: [project("shop", [(1, 3000)], startedAt: start + 5)], now: start + 6)
        let result = try #require(tracker.result)
        #expect(result.title == "shop stopped.")
        #expect(result.detail == "1.00 GB and port 4000 are free.")
    }

    @Test func survivorIsLeftOutAfterTheGrace() throws {
        var tracker = ProjectStopTracker()
        tracker.begin(stopping: [1, 2], in: [project("shop", [(1, 3000), (2, 4000)], startedAt: start)], at: start)
        let survivor = [project("shop", [(1, 3000)], startedAt: start)]
        tracker.update(with: survivor, now: start + 5)
        #expect(tracker.result == nil)
        tracker.update(with: survivor, now: start + 10)
        #expect(tracker.result?.title == "node in shop stopped.")
    }
}

@Suite struct StrainTests {
    @Test func warnsOnlyAboutLastingLoad() {
        var monitor = StrainMonitor()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(monitor.evaluate(makeSnapshot(at: start, cpu: 95), unit: .celsius) == nil)
        #expect(monitor.evaluate(makeSnapshot(at: start + 20, cpu: 50), unit: .celsius) == nil)
        #expect(monitor.evaluate(makeSnapshot(at: start + 40, cpu: 95), unit: .celsius) == nil)
        #expect(monitor.evaluate(makeSnapshot(at: start + 65, cpu: 95), unit: .celsius) == nil)
        #expect(monitor.evaluate(makeSnapshot(at: start + 70, cpu: 95), unit: .celsius)?.level == .warning)
    }

    @Test func hotCPUFollowsTheTemperatureUnit() {
        var monitor = StrainMonitor()
        var snapshot = makeSnapshot(at: Date(timeIntervalSince1970: 1_800_000_000), cpu: 5)
        snapshot.sensors.cpuTemperatureCelsius = 100
        #expect(monitor.evaluate(snapshot, unit: .celsius)?.reasons == ["CPU temperature 100°C"])
        #expect(monitor.evaluate(snapshot, unit: .fahrenheit)?.reasons == ["CPU temperature 212°F"])
    }
}
