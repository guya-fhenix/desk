import Foundation

public enum NudgeKind: String, Codable, Sendable {
    case ciFailed, changesRequested, readyToMerge, needsRebase
    /// Someone other than the author spoke last in an open review thread: a new thread from CodeRabbit or a person, or
    /// a reply. Most reviewers only ever comment, so changes requested alone misses them.
    case newThreads
    case reviewRequested

    /// The kinds Desk notifies you about, and sends the master as events.
    public static let notified: Set<NudgeKind> = [.ciFailed, .changesRequested, .newThreads, .readyToMerge, .needsRebase, .reviewRequested]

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

    /// Whether Desk notifies you about it, and sends it to the master: a warning or worse of a notified kind, a PR ready
    /// to merge, and a review asked of you whatever its age. Its severity says only how long the PR has been open, and
    /// gated on it, a review asked on a PR younger than a day reached neither you nor the master until the day was out.
    public var notifies: Bool {
        NudgeKind.notified.contains(kind) && (severity >= .warning || kind == .readyToMerge || kind == .reviewRequested)
    }

    public init(id: String, kind: NudgeKind, severity: NudgeSeverity, title: String, detail: String, url: String? = nil) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.detail = detail
        self.url = url
    }
}
