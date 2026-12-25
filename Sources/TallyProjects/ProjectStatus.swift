import Foundation
import TallyCore

/// How the Projects tab reads a project's activity.
enum ProjectStatus {
    /// Quiet for less than this shows no status pill: the server was in use a moment ago.
    static let pillThreshold: TimeInterval = 10 * 60

    /// The status pill's text and symbol, or nil when the project was busy a few minutes ago.
    static func pill(for activity: DevActivity, now: Date) -> (text: String, symbol: String, working: Bool)? {
        switch activity {
        case .working:
            return ("working", Symbols.power, true)
        case .barelyUsed(let upSince):
            return ("up \(Format.span(now.timeIntervalSince(upSince))), mostly idle", Symbols.moon, false)
        case .idle(let since):
            let quiet = now.timeIntervalSince(since)
            guard quiet >= pillThreshold else { return nil }
            return ("idle \(Format.span(quiet))", Symbols.moon, false)
        }
    }

    /// "working", "idle 12 min", "mostly idle", or nil for a moment of quiet.
    static func processDetail(_ process: DevProcess, now: Date) -> String? {
        switch process.activity {
        case .working:
            return "working"
        case .barelyUsed:
            return "mostly idle"
        case .idle(let since):
            let quiet = now.timeIntervalSince(since)
            return quiet >= 60 ? "idle \(Format.span(quiet))" : nil
        }
    }
}
