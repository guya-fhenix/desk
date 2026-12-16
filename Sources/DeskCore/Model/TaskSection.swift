import Foundation

/// Where a task sits on the Tasks screen, which reads down from what needs you to what moves without you, then to what
/// nothing moves. By the PRs' own state on GitHub, the master's open questions and whether a session runs or asks.
public enum TaskSection: String, Sendable, CaseIterable {
    /// The master has a question open on it, a session of it asks you something, a PR of it is yours to fix or to merge,
    /// or a draft of it passed its self-review and waits for you to mark it ready.
    case needsYou
    /// A session is at work on it, or a PR of it waits on reviewers.
    case inProgress
    /// Nothing moves it: a draft not self-reviewed with no session at work, a session finished with no PR.
    case idle

    /// `asked` holds the tasks the master has a question open on.
    public static func of(_ task: WorkTask, asked: Set<String>) -> TaskSection {
        if asked.contains(task.id) || task.sessions.contains(where: \.isAsking) { return .needsYou }
        if task.pullRequests.contains(where: { RowState.of($0).needsYou }) { return .needsYou }
        if task.sessions.contains(where: \.isRunning) || task.pullRequests.contains(where: { RowState.of($0).move == .others }) {
            return .inProgress
        }
        return .idle
    }
}

extension RowState {
    /// A fix or a merge of yours, or a self-reviewed draft to mark ready.
    public var needsYou: Bool { move == .yoursToFix || move == .yoursToMerge || self == .draft(.passed) }

    /// How soon it wants a press, lowest first: the fixes, a merge, a draft to mark ready, then what waits on others.
    public var urgency: Int {
        switch self {
        case .conflicts: return 0
        case .ciFailed: return 1
        case .changesRequested: return 2
        case .openThreads: return 3
        case .readyToMerge: return 4
        case .draft(.passed): return 5
        case .waitingOnReview: return 6
        case .draft(.notRun): return 7
        }
    }
}

extension WorkTask {
    /// Its PR that wants a press soonest: the one whose state names the task's on its line.
    public var mostUrgent: PullRequest? { pullRequests.min { RowState.of($0).urgency < RowState.of($1).urgency } }
}
