import Foundation

public enum NudgeKind: String, Codable, Sendable {
    case ciFailed, changesRequested, readyToMerge, needsRebase
    /// Someone other than the author spoke last in an open review thread: a new thread from CodeRabbit or a person, or
    /// a reply. Most reviewers only ever comment, so changes requested alone misses them.
    case newThreads
    case reviewRequested

    /// Which screen handles this one.
    public var screen: NudgeScreen {
        switch self {
        case .ciFailed, .changesRequested, .newThreads, .readyToMerge, .needsRebase:
            return .pullRequests
        case .reviewRequested: return .reviews
        }
    }
}

public enum NudgeScreen: Sendable {
    case pullRequests, reviews
}

public enum NudgeSeverity: Int, Codable, Sendable, Comparable {
    case info = 0, warning = 1, urgent = 2

    public static func < (lhs: NudgeSeverity, rhs: NudgeSeverity) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Nudge: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var kind: NudgeKind
    public var severity: NudgeSeverity
    public var title: String
    public var detail: String
    public var url: String?

    public init(id: String, kind: NudgeKind, severity: NudgeSeverity, title: String, detail: String, url: String? = nil) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.detail = detail
        self.url = url
    }
}
