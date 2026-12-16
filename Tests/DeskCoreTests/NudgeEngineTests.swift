import DeskCore
import Foundation
import Testing

@Suite struct NudgeEngineTests {
    var config: DeskConfig { DeskConfig() }

    func input(mine: [PullRequest] = [], reviews: [PullRequest] = [], merged: [PullRequest] = []) -> NudgeInput {
        NudgeInput(
            now: Fixtures.t0, login: "me", config: config, mine: mine, reviewRequests: reviews,
            mergedHeadsByRepo: Linker.mergedHeadsByRepo(merged)
        )
    }

    /// A thread where someone other than the author spoke last, in the last day, is news once, keyed by that comment:
    /// a CodeRabbit thread or a person's reply. The author's own reply, and an old thread, are not.
    @Test func newThreadsWhenSomeoneElseSpokeLast() {
        var pr = Fixtures.pr(number: 1170, head: "f", author: "me")
        let hourAgo = Fixtures.t0.addingTimeInterval(-3_600)
        func thread(_ id: String, last: String, at: Date) -> ReviewThread {
            ReviewThread(id: id, path: "a.rs", url: "u", author: "coderabbitai[bot]", body: "b", lastAuthor: last, lastAt: at)
        }
        pr.threads = [
            thread("t1", last: "coderabbitai[bot]", at: hourAgo),
            thread("t2", last: "me", at: Fixtures.t0),  // answered by the author: not waiting
            thread("t3", last: "bob", at: Fixtures.t0.addingTimeInterval(-7_200)),
        ]
        let new = NudgeEngine.nudges(input(mine: [pr])).filter { $0.kind == .newThreads }
        #expect(new.map(\.id) == ["threads:\(pr.url):\(hourAgo.timeIntervalSince1970)"])
        #expect(new.first?.title == "New review threads on cofhe#1170")
        #expect(new.first?.detail.hasPrefix("2 waiting on an answer") == true)

        pr.threads = [thread("t1", last: "coderabbitai[bot]", at: Fixtures.t0.addingTimeInterval(-2 * 86_400))]
        #expect(NudgeEngine.nudges(input(mine: [pr])).filter { $0.kind == .newThreads }.isEmpty)
        pr.threads = [thread("t2", last: "me", at: Fixtures.t0)]
        #expect(NudgeEngine.nudges(input(mine: [pr])).filter { $0.kind == .newThreads }.isEmpty)
    }

    @Test func failedChecksAreUrgent() {
        let nudges = NudgeEngine.nudges(input(mine: [Fixtures.pr(number: 1, head: "a", checks: .failure)]))
        #expect(nudges.first?.kind == .ciFailed)
        #expect(nudges.first?.severity == .urgent)
    }

    /// Only a merged parent says a PR needs a rebase; a base Desk knows nothing about, such as a release branch, says nothing.
    @Test func aRebaseNeedsAMergedBase() {
        let release = Fixtures.pr(number: 1, head: "fix", base: "release/x")
        #expect(NudgeEngine.nudges(input(mine: [release])).isEmpty)
        let stacked = Fixtures.pr(number: 2, head: "part-2", base: "part-1")
        let parent = Fixtures.pr(number: 3, head: "part-1", merged: Fixtures.hours(1))
        #expect(NudgeEngine.nudges(input(mine: [stacked], merged: [parent])).map(\.kind) == [.needsRebase])
        // The default branch is GitHub's, so a repo on `develop` is no PR's merged base.
        var onDevelop = Fixtures.pr(number: 4, head: "feat", base: "develop")
        onDevelop.defaultBranch = "develop"
        #expect(NudgeEngine.nudges(input(mine: [onDevelop], merged: [Fixtures.pr(number: 5, head: "develop", base: "release", merged: Fixtures.hours(1))])).isEmpty)
    }

    @Test func approvedCleanPullRequestIsReadyToMerge() {
        let pr = Fixtures.pr(number: 2, head: "b", review: .approved, merge: .clean)
        let kinds = NudgeEngine.nudges(input(mine: [pr])).map(\.kind)
        #expect(kinds == [.readyToMerge])
    }

    /// Where a repo has the review gate, it decides ready, not GitHub's review decision: the nudge and the stage agree.
    @Test func theReviewGateDecidesReadyToMerge() {
        var short = Fixtures.pr(number: 6, head: "f", review: .approved, merge: .clean)
        short.approvalStatus = "high risk: 1 of 2 approvals on the latest commit"
        #expect(FlowStage.of(short) == .inReview)
        #expect(NudgeEngine.nudges(input(mine: [short])).isEmpty)

        var free = Fixtures.pr(number: 7, head: "g", review: .none, merge: .clean)
        free.approvalStatus = "low risk: no approval needed"
        #expect(FlowStage.of(free) == .approved)
        #expect(NudgeEngine.nudges(input(mine: [free])).map(\.kind) == [.readyToMerge])
    }

    /// A review asked of you by name is a warning, which notifies, from the start. One asked only of your team stays info
    /// for its PR's first day, and is a warning after.
    @Test func aReviewAskedByNameNotifiesAtOnce() {
        let hourAgo = Fixtures.t0.addingTimeInterval(-3_600)
        var byName = Fixtures.pr(number: 8, head: "h", author: "alice", created: hourAgo)
        byName.requestedReviewers = ["me"]
        let team = Fixtures.pr(number: 10, head: "j", author: "alice", created: hourAgo)
        let oldTeam = Fixtures.pr(number: 9, head: "i", author: "alice", created: Fixtures.t0.addingTimeInterval(-3 * 86_400))
        let severities = Dictionary(uniqueKeysWithValues: NudgeEngine.nudges(input(reviews: [byName, team, oldTeam]))
            .filter { $0.kind == .reviewRequested }.map { ($0.url ?? "", $0.severity) })
        #expect(severities[byName.url] == .warning)
        #expect(severities[team.url] == .info)
        #expect(severities[oldTeam.url] == .warning)
    }

    /// A request that comes back after you reviewed is a new nudge, not one already delivered; someone else's review is not.
    @Test func aReRequestIsANewNudge() {
        let asked = Fixtures.pr(number: 5, head: "e", author: "alice")
        var answered = asked
        answered.reviews = [Review(state: .changesRequested, submittedAt: Fixtures.hours(1), author: "me")]
        var othersOnly = asked
        othersOnly.reviews = [Review(state: .approved, submittedAt: Fixtures.hours(1), author: "bob")]
        let id = { (pr: PullRequest) in NudgeEngine.nudges(input(reviews: [pr])).first { $0.kind == .reviewRequested }?.id }
        #expect(id(asked) != id(answered))
        #expect(id(asked) == id(othersOnly))
    }

    @Test func everyNudgeLandsOnTheScreenThatHandlesIt() {
        let mine = Fixtures.pr(number: 1, head: "a", checks: .failure)
        let theirs = Fixtures.pr(number: 2, head: "b", author: "alice")
        let byScreen = Dictionary(grouping: NudgeEngine.nudges(input(mine: [mine], reviews: [theirs])), by: \.kind.screen)
        #expect(byScreen[.pullRequests]?.map(\.kind) == [.ciFailed])
        #expect(byScreen[.reviews]?.map(\.kind) == [.reviewRequested])
    }
}
