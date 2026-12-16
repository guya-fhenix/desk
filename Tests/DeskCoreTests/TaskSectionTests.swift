import Foundation
import Testing
@testable import DeskCore

struct TaskSectionTests {
    private func task(_ prs: [PullRequest] = [], sessions: [ClaudeJob] = [], id: String = "PRO-1") -> WorkTask {
        WorkTask(id: id, origin: .ticket, title: "A task", pullRequests: prs, sessions: sessions)
    }

    private func session(_ state: String) -> ClaudeJob {
        ClaudeJob(id: "aaaaaaaa", name: "PRO-1", state: state, cwd: "/r/cofhe", prKeys: [], updatedAt: Fixtures.t0)
    }

    private let waiting = Fixtures.pr(number: 1, head: "a")
    private let ready = Fixtures.pr(number: 2, head: "b", review: .approved, merge: .clean)
    private let red = Fixtures.pr(number: 3, head: "c", checks: .failure)
    private let draft = Fixtures.pr(number: 4, head: "d", draft: true)

    /// A fix, a merge, a self-reviewed draft, the master's question or a session that asks: each puts a task under Needs you.
    @Test func needsYouIsAPressOfYoursOrAQuestion() {
        #expect(TaskSection.of(task([waiting, red]), asked: []) == .needsYou)
        #expect(TaskSection.of(task([ready]), asked: []) == .needsYou)
        var reviewed = draft
        reviewed.labels = [SelfReview.reviewedLabel]
        #expect(TaskSection.of(task([reviewed]), asked: []) == .needsYou)
        #expect(TaskSection.of(task([waiting]), asked: ["PRO-1"]) == .needsYou)
        #expect(TaskSection.of(task([], sessions: [session("blocked")]), asked: []) == .needsYou)
    }

    /// A session at work, or PRs waiting on reviewers, is in progress; a lone draft or a finished session is idle.
    @Test func theRestIsInProgressOrIdle() {
        #expect(TaskSection.of(task([waiting]), asked: []) == .inProgress)
        #expect(TaskSection.of(task([draft], sessions: [session("working")]), asked: []) == .inProgress)
        #expect(TaskSection.of(task([draft]), asked: []) == .idle)
        #expect(TaskSection.of(task([], sessions: [session("done")]), asked: []) == .idle)
        // Someone else's question does not move this one.
        #expect(TaskSection.of(task([draft]), asked: ["PRO-2"]) == .idle)
    }

    /// The task's line names its most urgent PR: a fix before a merge, a merge before what waits on others.
    @Test func theMostUrgentPullRequestNamesTheTask() {
        #expect(task([waiting, ready, red]).mostUrgent?.number == 3)
        #expect(task([waiting, ready]).mostUrgent?.number == 2)
        #expect(task([draft, waiting]).mostUrgent?.number == 1)
        #expect(task().mostUrgent == nil)
    }
}
