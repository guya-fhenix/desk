import Foundation

public struct NudgeInput: Sendable {
    public var now: Date
    public var login: String
    public var config: DeskConfig
    public var mine: [PullRequest]
    public var reviewRequests: [PullRequest]
    /// Your merged PRs' head branches, by repo `owner/name`: a PR based on one needs a rebase.
    public var mergedHeadsByRepo: [String: Set<String>]

    public init(
        now: Date, login: String, config: DeskConfig, mine: [PullRequest], reviewRequests: [PullRequest],
        mergedHeadsByRepo: [String: Set<String>]
    ) {
        self.now = now
        self.login = login
        self.config = config
        self.mine = mine
        self.reviewRequests = reviewRequests
        self.mergedHeadsByRepo = mergedHeadsByRepo
    }
}

public enum NudgeEngine {
    public static func nudges(_ input: NudgeInput) -> [Nudge] {
        var nudges: [Nudge] = []

        for pr in input.mine where pr.state == .open && !pr.isDraft {
            let label = "\(pr.repoName)#\(pr.number)"
            if pr.checks.isRed {
                nudges.append(Nudge(id: "ci:\(pr.url):\(pr.headSha)", kind: .ciFailed, severity: .urgent, title: "CI failed on \(label)", detail: pr.title, url: pr.url))
            }
            if pr.reviewDecision == .changesRequested {
                let latest = pr.reviews.filter { $0.state == .changesRequested }.map(\.submittedAt).max() ?? pr.updatedAt
                nudges.append(Nudge(id: "changes:\(pr.url):\(latest.timeIntervalSince1970)", kind: .changesRequested, severity: .warning, title: "Changes requested on \(label)", detail: pr.title, url: pr.url))
            }
            // Someone other than you spoke last in an open thread in the last day: a new CodeRabbit or teammate thread, or
            // a reply. Keyed by the newest such comment, so each is news once; your worker's replies are yours, and a
            // thread resolved is gone, back to a key already sent.
            let waiting = pr.threads.filter { ($0.lastAuthor ?? $0.author) != pr.author }
            if let latest = waiting.compactMap(\.lastAt).max(), input.now.timeIntervalSince(latest) < 86_400 {
                nudges.append(Nudge(
                    id: "threads:\(pr.url):\(latest.timeIntervalSince1970)", kind: .newThreads, severity: .warning,
                    title: "New review threads on \(label)",
                    detail: "\(waiting.count) waiting on an answer · \(pr.title)", url: pr.url
                ))
            }
            if let reason = Linker.rebaseReason(pr, mergedHeads: input.mergedHeadsByRepo[pr.repo] ?? []) {
                nudges.append(Nudge(id: "rebase:\(pr.url):\(reason.rawValue):\(pr.headSha)", kind: .needsRebase, severity: .warning, title: "\(label) needs a rebase", detail: "\(reason.text): \(pr.baseRef)", url: pr.url))
            }
            // Ready by the stage's rule, and GitHub would take the merge now: nothing left to wait for. Whether or not a
            // worker carries the PR: skipped for those, the master never told a worker its PR was approved.
            if FlowStage.of(pr) == .approved && pr.mergeState == .clean && !pr.checks.isPending {
                nudges.append(Nudge(id: "ready:\(pr.url):\(pr.headSha)", kind: .readyToMerge, severity: .info, title: "\(label) is ready to merge", detail: "Merge it.", url: pr.url))
            }
        }

        for pr in input.reviewRequests {
            let waiting = input.now.timeIntervalSince(pr.createdAt)
            // Keyed by your last review too, so a request that comes back after you answered is news again.
            let answered = ReviewStatus.lastSubmitted(pr, by: input.login)?.submittedAt.timeIntervalSince1970 ?? 0
            // A warning, which notifies, as soon as you are asked by name. One asked only of a team of yours (the search
            // returns those too) is info for its PR's first day, so a teammate can take it before it reaches you and the
            // master; Focus draws the same line between the two.
            let severity: NudgeSeverity = pr.requestedReviewers.contains(input.login) || waiting > 86_400 ? .warning : .info
            nudges.append(Nudge(id: "review:\(pr.url):\(answered)", kind: .reviewRequested, severity: severity, title: "Needs review: \(pr.repoName)#\(pr.number)", detail: "\(pr.title) · \(pr.author) · \(TimeText.duration(waiting))", url: pr.url))
        }

        return nudges.sorted { ($0.severity, $0.title) > ($1.severity, $1.title) }
    }
}
