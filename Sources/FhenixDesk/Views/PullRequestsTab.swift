import DeskCore
import SwiftUI

/// Tasks: your open tasks as cards, those with a PR that waits on a press of yours under Your move on top, the rest under
/// them. A card's head says what the task is, which session works on it and what you can press; its PRs are rows under
/// the head, their facts in words. Or your PRs merged this month. A click or Return opens a PR's page; a task has no page,
/// its card is all of it.
struct PullRequestsTab: View {
    /// Your open work, or the PRs merged in the last month.
    enum Scope { case open, merged }

    @Environment(AppModel.self) private var model
    @State private var scope = Scope.open
    /// A task's id, or the url of a PR under one or in Merged.
    @State private var selection: String?
    /// The pages open over the list; empty shows the list.
    @State private var path: [Route] = []
    @FocusState private var listFocused: Bool
    @State private var search = ""
    /// With Reduce Motion on, the list jumps to the selected row instead of sliding there.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sections = Self.sections(tasks)
        let merged = self.merged
        // Down the screen as it reads: each card's head, then the PRs in it.
        let shown = scope == .merged ? merged.map(\.url) : sections.flatMap(\.tasks).flatMap(stops)
        RouteStack(path: $path, back: "Tasks") {
            list(sections: sections, merged: merged, shown: shown)
                .background(Theme.ground)
        }
        .focusedSceneValue(\.routePath, $path)
        .selectsFirstRow(shown.first, selection: $selection)
        // A view opens on its first row, unless the selection is already in it: search may have switched it to show its PR.
        .onChange(of: scope) { reselect(shown) }
        // Search, Focus and a notification land here with a PR to show: its page, with its row selected behind it. Only
        // yours: one on its way to Reviews passes through while this screen is still on show, and is Reviews' to take. A
        // task's id selects its card, or opens its PR's page when the task is a PR.
        .onChange(of: model.selectPullRequest, initial: true) { _, target in
            guard let target else { return }
            if model.yourPullRequest(target) != nil {
                scope = model.state.recentlyMerged().contains { $0.url == target } ? .merged : .open
                selection = target
                path = [.pr(target)]
            } else if let task = model.state.tasks.first(where: { $0.id == target }) {
                scope = .open
                if let root = Self.root(of: task) {
                    selection = root.url
                    path = [.pr(root.url)]
                } else {
                    selection = target
                    path = []
                }
            } else {
                return
            }
            model.selectPullRequest = nil
        }
    }

    /// The row `offset` down the list, or up it; the first when none is selected.
    private func step(_ offset: Int, in shown: [String]) {
        selection = FocusTab.step(shown, from: selection, by: offset)
    }

    private func reselect(_ shown: [String]) {
        if !shown.contains(where: { $0 == selection }) { selection = shown.first }
    }

    @ViewBuilder private func list(sections: [TaskSection], merged: [PullRequest], shown: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(open: sections.reduce(0) { $0 + $1.tasks.count }, merged: merged.count, shown: shown)
                .padding(.bottom, 8)
            if scope == .open ? model.state.mine.isEmpty && model.state.tasks.isEmpty : model.state.recentlyMerged().isEmpty {
                if let error = model.state.errors[.github] {
                    EmptyState(
                        icon: "exclamationmark.triangle", text: "Couldn't load your pull requests from GitHub.", detail: error,
                        actionTitle: "Retry", action: { Task { await model.refresh(.github) } }
                    )
                    .padding(.vertical, 20)
                } else {
                    EmptyState(icon: "checkmark.circle", text: scope == .open ? "Nothing open: no task and no PR of yours." : "None of your PRs merged recently.")
                        .padding(.vertical, 20)
                }
            } else {
                StaleBanner(source: .github)
                if shown.isEmpty {
                    EmptyState(
                        icon: "magnifyingglass", text: "Nothing matches “\(search)”.",
                        actionTitle: "Clear search", action: { search = "" }
                    )
                    .padding(.vertical, 20)
                }
            }
            ScrollViewReader { proxy in
                Group {
                    switch scope {
                    case .open: cards(sections, shown: shown)
                    case .merged: mergedList(merged)
                    }
                }
                // Focused on arrival and on the way back from a page, so the keys work without a click first.
                .focused($listFocused)
                .task(id: path.isEmpty) { if path.isEmpty { listFocused = true } }
                .onKeyPress(.rightArrow) {
                    guard let selection else { return .ignored }
                    open(selection)
                    return .handled
                }
                .onKeyPress(keys: ["j", "k", "m"]) { press in
                    guard press.modifiers.isEmpty else { return .ignored }
                    if press.key == "m" { model.openMaster() } else { step(press.key == "j" ? 1 : -1, in: shown) }
                    return .handled
                }
                // Search lands here with the row selected; it may be far down the list.
                .onChange(of: selection, initial: true) { _, id in
                    if let id { withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            KeyHints(hints: [(["J", "K"], "move"), (["↩"], "open"), (["⌃⇥"], scope == .open ? "merged" : "open"), (["M"], "master")])
        }
        .padding(EdgeInsets(top: 18, leading: 28, bottom: 16, trailing: 28))
        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // ⌃Tab and ⌃⇧Tab flip between Open and Merged, from the list or the search box, as they flip a browser's tabs;
        // Tab is left to move focus. With Shift, AppKit reports Tab as backtab.
        .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")], phases: .down) { press in
            guard press.modifiers.contains(.control) else { return .ignored }
            scope = scope == .open ? .merged : .open
            return .handled
        }
    }

    /// Your tasks as cards under their sections. A scroll view, not the List Merged keeps: a card holds several rows the
    /// keys stop on, and a List draws each of those as a cell of its own, with no card around them.
    private func cards(_ sections: [TaskSection], shown: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(sections) { section in
                    if let title = section.title {
                        SectionLabel(title, count: section.tasks.count, tone: section.tone)
                            .padding(.top, section.id == sections.first?.id ? 4 : 10)
                    }
                    ForEach(section.tasks) { card($0) }
                }
            }
            .padding(.bottom, 8)
        }
        // Cards stop short of the scroll bar instead of running under it.
        .contentMargins(.trailing, Theme.Space.m, for: .scrollContent)
        .deskScrollBar()
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.return) {
            guard let selection else { return .ignored }
            open(selection)
            return .handled
        }
        // The arrows walk the rows, as a List's do; a scroll view would only scroll.
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            step(press.key == .downArrow ? 1 : -1, in: shown)
            return .handled
        }
    }

    /// One task's card: its head, then its PRs, base first. A task that is a PR heads its own row, which leaves its title
    /// to the head.
    private func card(_ task: WorkTask) -> some View {
        let root = Self.root(of: task)
        let rows = (root.map { [StackedPullRequest(pullRequest: $0)] } ?? []) + nested(task)
        let holdsSelection = stops(task).contains { $0 == selection }
        return VStack(alignment: .leading, spacing: 0) {
            TaskCardHead(task: task, model: model, selected: root == nil && selection == task.id)
                .id(root == nil ? task.id : "\(task.id) head")
                .onTapGesture { selection = root?.url ?? task.id }
                .contextMenu { menu(root?.url ?? task.id) }
            ForEach(rows, id: \.pullRequest.url) { row in
                let url = row.pullRequest.url
                PullRequestRow(row: row, model: model, selected: selection == url, showsTitle: url != root?.url) { open(url) }
                    .id(url)
                    .contextMenu { menu(url) }
            }
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(holdsSelection ? Theme.tintLine : Theme.ruleStrong, lineWidth: holdsSelection ? 1.5 : 1)
        }
    }

    /// The PRs merged this month, a row each; a List, whose own arrow keys, Return and double-click serve.
    private func mergedList(_ merged: [PullRequest]) -> some View {
        List(selection: $selection) {
            ForEach(merged, id: \.url) { pr in
                MergedRow(pr: pr, model: model, selected: selection == pr.url)
            }
        }
        .deskList()
        .padding(.top, 10)
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first { menu(id) }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
    }

    /// "Tasks  6 open · 7 pull requests", and on the right the search, and Open and Merged.
    /// On one line where it fits; else the presses go under the title, on the right.
    private func header(open: Int, merged: Int, shown: [String]) -> some View {
        let title = HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Tasks").scaled(.title).tracking(-0.3)
            Text("\(model.state.tasks.count) open · \(model.state.mine.count) pull request\(model.state.mine.count == 1 ? "" : "s")")
                .scaled(.code).foregroundStyle(Theme.quiet)
        }
        .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                title
                Spacer(minLength: 8)
                controls(open: open, merged: merged, shown: shown)
            }
            VStack(alignment: .trailing, spacing: 10) {
                HStack { title; Spacer(minLength: 0) }
                HStack(spacing: 10) { controls(open: open, merged: merged, shown: shown) }
            }
        }
        .frame(minHeight: 32)
    }

    @ViewBuilder private func controls(open: Int, merged: Int, shown: [String]) -> some View {
        SearchBox(prompt: "Task, repo, number or title", text: $search) { step($0, in: shown) }
        // Counted over what the search leaves, like the Reviews and Jira screens.
        Segmented(options: [.init(value: .open, title: "Open", count: open), .init(value: .merged, title: "Merged", count: merged)], selection: $scope)
            .help("Your open work, or your PRs merged this month (⌃⇥)")
    }

    @ViewBuilder private func menu(_ id: String) -> some View {
        if let pr = model.yourPullRequest(id) {
            PullRequestMenu(pr: pr, model: model)
        } else if let task = model.state.tasks.first(where: { $0.id == id }) {
            if let worker = task.worker { Button("Show \(worker.name) in iTerm") { model.show(jobId: worker.id) } }
            if task.origin == .ticket, let ticket = model.state.ticket(task.id) { Button("Open in Jira") { model.open(ticket.url) } }
        }
    }

    /// The PR a task started from, where it is one: a stack's root, whose row its task's card leads with.
    static func root(of task: WorkTask) -> PullRequest? {
        guard task.origin == .pullRequest else { return nil }
        return task.pullRequests.first { "\($0.repo)#\($0.number)".lowercased() == task.id.lowercased() } ?? task.pullRequests.first
    }

    /// The PRs on a task's card after its head, base first, each a step in for every PR of the task it's built on: all of
    /// them, but a task that is a PR, whose root's row comes first.
    private func nested(_ task: WorkTask) -> [StackedPullRequest] {
        let root = Self.root(of: task)
        let depths = Linker.depths(task.pullRequests, parents: model.state.stackParents)
        return task.pullRequests.filter { $0.url != root?.url }.map { StackedPullRequest(pullRequest: $0, depth: depths[$0.url] ?? 0) }
    }

    /// The rows of a card the keys stop on, top to bottom: its head, or the root's row for a task that is a PR; then the
    /// rest of its PRs.
    private func stops(_ task: WorkTask) -> [String] {
        [Self.root(of: task)?.url ?? task.id] + nested(task).map(\.pullRequest.url)
    }

    /// Your tasks, most recently moved first, filtered by the search field: a task stays when its key or title matches,
    /// or one of its PRs does.
    private var tasks: [WorkTask] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return model.state.tasks.filter { task in
            query.isEmpty || "\(task.id) \(TaskHeader.label(task)) \(task.title)".localizedCaseInsensitiveContains(query)
                || task.pullRequests.contains { $0.matches(search: query) }
        }
    }

    /// Your move on top (asked for with the card layout, so what needs a press is never sixth by recency), then the
    /// other tasks, each most recently moved first. Your move goes by the PRs' own state on GitHub, never by what a
    /// session is doing. While nothing is your move there is one section, with no label.
    private static func sections(_ tasks: [WorkTask]) -> [TaskSection] {
        let yours = tasks.filter(\.isYourMove)
        guard !yours.isEmpty else { return [TaskSection(title: nil, tasks: tasks)] }
        let others = tasks.filter { !$0.isYourMove }
        return [TaskSection(title: "Your move", tone: Theme.danger, tasks: yours)]
            + (others.isEmpty ? [] : [TaskSection(title: "Other tasks", tasks: others)])
    }

    /// This month's merged PRs, newest first, filtered by the search field.
    private var merged: [PullRequest] {
        model.state.recentlyMerged().filter { $0.matches(search: search) }
    }

    /// A PR's page, with its row selected behind it for the way back. A task has no page: its card is it.
    private func open(_ id: String) {
        selection = id
        if model.yourPullRequest(id) != nil { path.append(.pr(id)) }
    }
}

/// Cards under one label: Your move, or the other tasks; no label while there is only the one section.
private struct TaskSection: Identifiable {
    var title: String?
    var tone = Theme.quiet
    var tasks: [WorkTask]
    var id: String { title ?? "" }
}

extension PullRequest {
    /// "cofhe #1159": how a task, a breadcrumb and a row name it.
    var taskRef: String { "\(repoName) #\(number)" }

    /// Who requested the changes GitHub still holds against it, whether or not they have been asked for a re-review since.
    var changesRequestedBy: [String] {
        guard reviewDecision == .changesRequested else { return [] }
        var last: [String: ReviewState] = [:]
        for review in reviews.sorted(by: { $0.submittedAt < $1.submittedAt }) where review.author != author && review.state != .commented {
            last[review.author] = review.state
        }
        return last.filter { $0.value == .changesRequested }.keys.sorted()
    }
}

/// What every view of a task says about it the same way: its key, its origin's icon, the chip for where it stands, and
/// the line under its title.
enum TaskHeader {
    /// The ticket key, the worker's name, or the stack's root as `cofhe #1154`, without its owner.
    static func label(_ task: WorkTask) -> String {
        guard task.origin == .pullRequest else { return task.id }
        return (task.id.split(separator: "/").last.map(String.init) ?? task.id).replacingOccurrences(of: "#", with: " #")
    }

    /// Its origin's mark in its colour: Jira's in Jira blue for a ticket, a teal terminal for a session, and GitHub's icon
    /// for a PR, green while open and grey for a draft.
    @ViewBuilder static func icon(_ task: WorkTask) -> some View {
        switch task.origin {
        case .ticket: SidebarIcon(name: SidebarIcon.jira).frame(width: 12, height: 12).foregroundStyle(Theme.jira)
        case .session: Image(systemName: "terminal").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.session)
        case .pullRequest:
            if let root = PullRequestsTab.root(of: task) {
                PRMark(pr: root)
            } else {
                Image(systemName: "arrow.triangle.pull").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
        }
    }

    /// Where it stands in a word, by its PRs alone: with none, Investigating for a session and Planning for a ticket;
    /// Your move when a PR of it is yours to fix, else Ready to merge when one is yours to merge, at any stage, as the
    /// Your move section takes them (`WorkTask.yourMove`), so a card under that label never says otherwise; else its
    /// least advanced PR's stage.
    static func chip(_ task: WorkTask) -> String {
        if task.pullRequests.isEmpty { return task.origin == .session ? "Investigating" : "Planning" }
        switch task.yourMove {
        case .yoursToFix: return "Your move"
        case .yoursToMerge: return FlowStage.approved.title
        default: return task.stage.title
        }
    }

    /// The chip's colour, as the rows' facts colour a move: red for yours to fix, green for yours to merge, the accent
    /// while reviewers have it; grey for a draft, or nothing to show yet.
    static func chipTone(_ task: WorkTask) -> Color? {
        if task.pullRequests.isEmpty { return nil }
        switch task.yourMove {
        case .yoursToFix: return Theme.danger
        case .yoursToMerge: return Theme.ok
        default: return task.stage == .inReview ? Theme.accentInk : nil
        }
    }

    /// "Changes requested by haimbj1 · Jira · Review Ready · Low · 2 pull requests · depends on cofhe #1154": under a
    /// task card's title, what the task is and what it sits on. Its PRs and its worker are on the card itself.
    @MainActor static func line(_ task: WorkTask, ticket: Ticket?) -> Text {
        var parts: [Text] = []
        let changes = Array(Set(task.pullRequests.flatMap(\.changesRequestedBy))).sorted()
        if !changes.isEmpty {
            parts.append(Text("Changes requested by \(ListFormatter.localizedString(byJoining: changes))").fontWeight(.semibold).foregroundStyle(Theme.danger))
        }
        switch task.origin {
        case .ticket:
            parts.append(Text(verbatim: (["Jira", ticket?.status ?? "not among your tickets"] + [ticket?.priority].compactMap { $0 }).joined(separator: " · ")))
        case .session: parts.append(Text("Session, no ticket"))
        case .pullRequest: parts.append(Text("Pull request, no ticket"))
        }
        // A task that is a PR is its card's first row already.
        if task.origin != .pullRequest {
            let count = task.pullRequests.count
            parts.append(Text(count == 0 ? "no pull request yet" : count == 1 ? "1 pull request" : "\(count) pull requests"))
        }
        if !task.dependsOn.isEmpty {
            parts.append(Text(verbatim: "depends on " + task.dependsOn.map(dependency).joined(separator: ", ")))
        }
        return parts.dropFirst().reduce(parts[0]) { Text("\($0) · \($1)") }
    }

    /// "powershot #116 · #117", a repo named once before its numbers.
    static func pullRequests(_ prs: [PullRequest]) -> String {
        var repos: [String] = []
        let byRepo = Dictionary(grouping: prs) { pr in
            if !repos.contains(pr.repoName) { repos.append(pr.repoName) }
            return pr.repoName
        }
        return repos.map { repo in "\(repo) " + byRepo[repo]!.map { "#\($0.number)" }.joined(separator: " · ") }.joined(separator: " · ")
    }

    /// A dependency without its owner: `powershot@ohad/back_to_super_majority`, or `cofhe #1154`.
    static func dependency(_ dependency: String) -> String {
        (dependency.split(separator: "/", maxSplits: 1).last.map(String.init) ?? dependency).replacingOccurrences(of: "#", with: " #")
    }
}

/// A task card's head: what started the task and its key, the chip for where its PRs stand, the session that works on
/// it with the press that shows its pane, Open in Jira, and when it last moved; then its title, and a line of what it is.
private struct TaskCardHead: View {
    var task: WorkTask
    var model: AppModel
    var selected: Bool

    var body: some View {
        let ticket = task.origin == .ticket ? model.state.ticket(task.id) : nil
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TaskHeader.icon(task).frame(width: 16, height: 16)
                Text(TaskHeader.label(task)).scaled(.code).foregroundStyle(Theme.quiet).lineLimit(1)
                StageChip2(text: TaskHeader.chip(task), onTint: selected, color: TaskHeader.chipTone(task))
                Spacer(minLength: 8)
                if let worker = task.worker {
                    // A session's task is named after its worker already.
                    if task.origin != .session {
                        HStack(spacing: 5) {
                            SessionMark()
                            Text(worker.name).scaled(.code).lineLimit(1)
                        }
                        .foregroundStyle(Theme.quiet)
                    }
                    Button("Show in iTerm") { model.show(jobId: worker.id) }
                        .buttonStyle(.desk(.secondary, .small))
                        .help("Show \(worker.name)'s pane in iTerm")
                }
                if let ticket {
                    Button("Open in Jira") { model.open(ticket.url) }.buttonStyle(.desk(.secondary, .small))
                }
                AgeText(date: task.updatedAt)
            }
            .frame(minHeight: 22)
            // One line, at a section title's size, not a page's: the card's weight is in its PRs' states under it.
            Text(task.title).scaled(.headline).lineLimit(1)
                .help([task.title, ticket.flatMap(TaskText.firstLine)?.text].compactMap { $0 }.joined(separator: "\n\n"))
            TaskHeader.line(task, ticket: ticket).scaled(.secondary).foregroundStyle(Theme.quiet).lineLimit(1)
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Theme.tint : Color.clear)
        .contentShape(Rectangle())
        // One element for VoiceOver, its buttons still reachable as actions.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isHeader, .isSelected] : .isHeader)
    }
}

/// One PR on its task's card, the card's weight: an edge in the colour of whose move it is, what it waits on as the
/// pill its page leads with, then its title, over its name, branches and size, with its open threads and a branch to fix
/// in colour; then its self-review, CI and review in words, each in a column of its own so they line up down the
/// screen; its session's marks; and when it last moved. A stack reads top-down: a PR stacked on another follows it with a turn, and a
/// root notes a parent that is not on the card. A click opens its page.
struct PullRequestRow: View {
    var row: StackedPullRequest
    var model: AppModel
    var selected: Bool
    /// False on the row of the PR a task is: its card's head has the title already.
    var showsTitle = true
    var open: () -> Void

    var body: some View {
        let pr = row.pullRequest
        let facets = PullRequestFacets(pr: pr, rebase: model.state.rebaseReason(pr))
        HStack(spacing: 12) {
            PRMark(pr: pr).frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                // The pill leads the line, not a column of its own: a column wide enough for "Draft · not self-reviewed"
                // left the title too little room, and pushed the cards past a default-sized window.
                HStack(spacing: 8) {
                    TaskStatePill(pr: pr)
                    if showsTitle {
                        Text(pr.title).scaled(AppTextStyle(size: 14.5, weight: selected ? .semibold : .medium)).lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    HStack(spacing: 0) {
                        StackRef(pr: pr, depth: row.depth, name: pr.taskRef).fixedSize()
                        Text(verbatim: " · " + line(pr)).lineLimit(1)
                        // Not the one the badge says already: "1 open thread" twice on a line is one too many.
                        ForEach(Array(facets.flags.filter { $0.row != RowState.of(pr).title }.enumerated()), id: \.offset) { _, flag in
                            // Truncated last, after the branches and size, never pushing the card wider than the window.
                            Text(verbatim: " · " + (flag.row ?? flag.words)).fontWeight(.medium).lineLimit(1)
                                .foregroundStyle(PullRequestFacets.color(flag.tone)).layoutPriority(1).help(flag.words)
                        }
                    }
                    .scaled(.code)
                    .foregroundStyle(Theme.quiet)
                    TicketMark(pr: pr, model: model)
                }
            }
            // At the window's narrowest the title column gives way, its end cut off, so the card never runs past the
            // window; the facets, marks and age keep their columns.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            facets
            // The marks keep their width on every row, so the ages line up down the screen.
            Color.clear.frame(width: 14, height: 14).overlay { SessionMarks(pr: pr, model: model) }
            AgeText(date: pr.updatedAt)
                .help("Updated \(Format.date(pr.updatedAt)) · opened \(Format.date(pr.createdAt))")
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Theme.tint : Color.clear)
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
        .overlay(alignment: .leading) { Rectangle().fill(Self.edge(RowState.of(pr))).frame(width: 3) }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .handCursor()
        // One element per row for VoiceOver, its buttons still reachable as actions.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    /// Red for a fix of yours, green for a merge, the accent for a draft to mark ready; none for what waits on others or
    /// on a self-review, so the edges down the screen are what you can press now.
    static func edge(_ state: RowState) -> Color {
        switch state.move {
        case .yoursToFix: return Theme.danger
        case .yoursToMerge: return Theme.ok
        case .draft: return state == .draft(.passed) ? Theme.accentInk : .clear
        case .others: return .clear
        }
    }

    /// "stack of 2 · master ← chore/x · M +244 −0".
    private func line(_ pr: PullRequest) -> String {
        var parts: [String] = []
        if row.depth == 0, row.stackSize > 1 { parts.append("stack of \(row.stackSize)") }
        if row.depth == 0, let parent = model.state.stackParent(of: pr) { parts.append("on #\(parent.number)") }
        parts.append("\(pr.baseRef) ← \(pr.headRef)")
        parts.append("\(Format.sizeBucket(pr.size)) +\(pr.additions) −\(pr.deletions)")
        return parts.joined(separator: " · ")
    }
}

/// A PR of yours fact by fact: whether it's a draft, its self-review, its CI, its review, its open threads, and its branch
/// against its base. On a card's row its self-review, CI and review each take a column, in words with a mark coloured by
/// how it reads; threads and the branch join the line under the title, in colour, only when there is something to fix.
/// Nothing is summed into one word: the card's chip says when the task is ready to merge. Focus's large cards spell the
/// facts out too.
struct PullRequestFacets: View {
    var pr: PullRequest
    var rebase: RebaseReason?

    /// The widths of the row's columns: self-review, CI, review. Each holds its longest words: "Not self-reviewed",
    /// "CI running", "Waiting for CodeRabbit".
    static let widths: [CGFloat] = [124, 88, 156]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array([selfReview, ci, review].enumerated()), id: \.offset) { index, fact in
                Self.cell(fact).scaledFrame(width: Self.widths[index], alignment: .leading)
            }
        }
    }

    enum Tone { case ok, bad, warn, neutral }

    /// A fact as a mark, the words a card's row says, the words for Focus's cards and the hover, and how it reads: fine,
    /// to fix, under way or to look at, neutral.
    struct Fact {
        var symbol: String?
        /// Short enough for the row's column, and saying what it is about without a header ("CI failed"); nil where the
        /// row has nothing to say.
        var row: String?
        var words: String
        var tone: Tone
    }

    var facts: [Fact] { [state, selfReview, ci, review, threads, branch] }

    /// Threads and the branch, where either has something to say: the row puts them under its title.
    var flags: [Fact] { [threads, branch].filter { $0.row != nil } }

    /// The facts' names where there's room to spell them: Focus's large cards.
    static let labels = ["State", "Self-review", "CI", "Review", "Threads", "Branch"]

    private var state: Fact {
        pr.isDraft ? Fact(words: "Draft, not asked of reviewers", tone: .neutral)
            : Fact(words: "Open for review", tone: .neutral)
    }

    /// Done or not, draft or open alike: the local-reviewed label the self-review sets when it passes.
    private var selfReview: Fact {
        pr.isLocallyReviewed
            ? Fact(symbol: "checkmark.seal.fill", row: "Self-reviewed", words: "Self-reviewed", tone: .ok)
            : Fact(symbol: "circle.dashed", row: "Not self-reviewed", words: "Not self-reviewed", tone: .warn)
    }

    private var ci: Fact {
        switch pr.checks {
        case .success: return Fact(symbol: "checkmark.circle.fill", row: "CI passing", words: "Passing", tone: .ok)
        case .failure, .error: return Fact(symbol: "xmark.circle.fill", row: "CI failed", words: "Failed", tone: .bad)
        case .pending, .expected: return Fact(symbol: "clock.fill", row: "CI running", words: "Running", tone: .warn)
        case .none: return Fact(row: "No CI", words: "No checks", tone: .neutral)
        }
    }

    private var review: Fact {
        if pr.reviewDecision == .changesRequested {
            return Fact(symbol: "arrow.uturn.backward.circle.fill", row: "Changes requested", words: "Changes requested", tone: .bad)
        }
        if pr.isDraft { return Fact(row: "Not asked yet", words: "Not asked yet: a draft", tone: .neutral) }
        switch pr.approvalGate?.state {
        case .counted(let have, let needed):
            return Fact(symbol: "person.fill.checkmark", row: "\(have) of \(needed) approvals", words: "\(have) of \(needed) approvals",
                        tone: have >= needed ? .ok : .neutral)
        case .waitingForCodeRabbit:
            return Fact(symbol: "hourglass", row: "Waiting for CodeRabbit", words: "Waiting for CodeRabbit", tone: .neutral)
        default:
            return pr.reviewDecision == .approved
                ? Fact(symbol: "checkmark.circle.fill", row: "Approved", words: "Approved", tone: .ok)
                : Fact(symbol: "hourglass", row: "Waiting on review", words: "Waiting on reviewers", tone: .neutral)
        }
    }

    private var threads: Fact {
        let count = pr.unresolvedThreads
        return count == 0 ? Fact(words: "None open", tone: .neutral)
            : Fact(symbol: "bubble.left.fill", row: "\(count) open thread\(count == 1 ? "" : "s")", words: "\(count) unresolved", tone: .warn)
    }

    private var branch: Fact {
        switch rebase {
        case .conflicts:
            return Fact(symbol: "exclamationmark.triangle.fill", row: "Conflicts with \(pr.baseRef)", words: "Conflicts with \(pr.baseRef)", tone: .bad)
        case .behindBase:
            return Fact(symbol: "arrow.down.circle.fill", row: "Behind \(pr.baseRef)", words: "Behind \(pr.baseRef)", tone: .warn)
        case .baseMerged:
            return Fact(symbol: "arrow.triangle.branch", row: "\(pr.baseRef) was merged",
                        words: "\(pr.baseRef) was merged: rebase onto \(pr.defaultBranch)", tone: .warn)
        case nil: return Fact(words: "Up to date", tone: .neutral)
        }
    }

    /// A column's fact: its mark in its tone's colour, and its words, red when they are a problem and quiet when they are
    /// only neutral news.
    private static func cell(_ fact: Fact) -> some View {
        HStack(spacing: 4) {
            if let symbol = fact.symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(color(fact.tone)) }
            Text(fact.row ?? "").lineLimit(1)
                .fontWeight(fact.tone == .bad ? .medium : nil)
                .foregroundStyle(fact.tone == .bad ? Theme.danger : fact.tone == .neutral ? Theme.quiet : Theme.ink)
        }
        .scaled(.secondary)
        .help(fact.words)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fact.words)
    }

    static func color(_ tone: Tone) -> Color {
        switch tone {
        case .ok: Theme.ok
        case .bad: Theme.danger
        case .warn: Theme.warn
        case .neutral: Theme.quiet
        }
    }
}

/// One PR of yours merged this month: its key, its title over its branches and size, and when it merged.
private struct MergedRow: View {
    var pr: PullRequest
    var model: AppModel
    var selected: Bool

    var body: some View {
        ListRow(selected: selected) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.merge").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    .frame(width: 18, height: 20)
                Text(pr.taskRef).scaled(.code).foregroundStyle(Theme.quiet).lineLimit(1)
                    .scaledFrame(width: 160, height: 20, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pr.title).scaled(.rowTitle.weight(selected ? .semibold : .medium)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(verbatim: "\(pr.baseRef) ← \(pr.headRef) · \(Format.sizeBucket(pr.size)) +\(pr.additions) −\(pr.deletions) · opened \(Format.age(pr.createdAt)) ago")
                            .foregroundStyle(Theme.quiet).lineLimit(1)
                        TicketMark(pr: pr, model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    StageChip2(text: "Merged", onTint: selected)
                    AgeText(date: pr.mergedAt)
                }
                .frame(height: 20)
            }
        }
    }
}

/// The Jira ticket a pull request is about, and whether the two still agree. Read-only on purpose: the
/// press that moves a ticket lives on the Jira screen, where the ticket does.
private struct TicketMark: View {
    var pr: PullRequest
    var model: AppModel

    var body: some View {
        // Nothing at all without a key: an en dash only asks what it stands for.
        if let key = model.state.ticketKeys[pr.url]?.first {
            link(key)
        }
    }

    private func link(_ key: String) -> some View {
        let ticket = model.state.ticket(key)
        let drift = model.state.drift(forKey: key)
        return HStack(spacing: 3) {
            Button { model.open(ticket?.url) } label: { Text(key).scaled(.caption.monospaced()) }
                .buttonStyle(.link).handCursor()
                .disabled(ticket == nil)
            if let drift {
                Image(systemName: "arrow.right.circle.fill").scaled(.caption.weight(.medium)).foregroundStyle(Theme.warn)
                    .help("Jira says “\(drift.ticket.status)”; this PR says “\(drift.target)”. A suggested move: press Move on the ticket")
            }
        }
        .fixedSize()
        .help(ticket.map { "\(key) — \($0.status)" } ?? "\(key) — not among your tickets")
    }
}

/// Where a PR stands, as the badge that leads the line under its page's title, as GitHub's state badge does: what it
/// waits on for an open one, in the colour of whose move it is with a mark that says the same, or how it ended.
struct TaskStatePill: View {
    var pr: PullRequest

    var body: some View {
        let (title, symbol, tone) = look
        let draft = pr.state == .open && RowState.of(pr).move == .draft
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.small)
            Text(title)
        }
        .scaled(.secondary.weight(.semibold))
        .foregroundStyle(draft ? Theme.ink : tone)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(draft ? Theme.chip : tone.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        .fixedSize()
        .help(pr.state == .merged ? pr.mergedAt.map { "Merged \(Format.date($0))" } ?? "Merged" : title)
    }

    private var look: (String, String, Color) {
        switch pr.state {
        case .merged: return ("Merged", "arrow.triangle.merge", Theme.merged)
        case .closed: return ("Closed", "xmark.circle.fill", Theme.closed)
        case .open:
            let state = RowState.of(pr)
            switch state.move {
            case .yoursToFix: return (state.title, "exclamationmark.circle.fill", Theme.danger)
            case .yoursToMerge: return (state.title, "checkmark.circle.fill", Theme.ok)
            case .others: return (state.title, "clock.fill", Theme.accentInk)
            case .draft: return (state.title, "pencil", Theme.quiet)
            }
        }
    }
}

/// A pull request's own page, opened from its row or its task. Its header says what it is — the breadcrumb back, its
/// title (yours to rename), its branches and size — with where it stands, Open on GitHub, and ⋯ for the presses that
/// change it; under it its conversation or its files. Beside them, the next step it waits on, its checks, its task and
/// its ticket, and its facts.
struct PullRequestPage: View {
    var pr: PullRequest
    var model: AppModel
    /// The screen it was opened from, which its breadcrumb names and returns to.
    var back = "Tasks"
    /// The main column's tab it opens on.
    var tab: PullRequestTab = Self.openingTab
    /// Conversation; snapshots set Files changed with `tab=files`.
    nonisolated(unsafe) static var openingTab = PullRequestTab.conversation
    /// The tab picked since it opened.
    @State private var picked: PullRequestTab?
    var onBack: () -> Void

    /// Yours to rewrite while it is open; a review's description is the author's, so the Reviews page only reads it.
    private var description: some View {
        EditableDescription(
            text: pr.body, editable: pr.state == .open,
            editHelp: "Edit the description; saving writes it to GitHub", lockedHelp: "It has ended: edit it on GitHub"
        ) {
            await model.editDescription(pr, body: $0)
        } rendered: {
            PullRequestDescription(pr: pr)
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 14, trailing: 14))
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.rule))
    }

    var body: some View {
        // An ended PR has nothing left to act on or check: its ticket and its facts.
        let task = pr.state == .open ? model.state.task(for: pr) : nil
        let shown = picked ?? tab
        TaskPageFrame(model: model, back: back, onBack: onBack, mainScrolls: shown != .files) {
            Text(pr.taskRef).font(AppTextStyle.code.font(scale: model.textScale))
        } title: {
            EditableTitle(prefix: "", title: pr.title, what: "the PR", editable: pr.state == .open, style: .taskPageTitle) {
                await model.retitle(pr, to: $0)
            } trailing: {
                EmptyView()
            }
            HStack(spacing: 10) {
                TaskStatePill(pr: pr)
                Text(verbatim: "\(pr.taskRef) · \(pr.baseRef) ← \(pr.headRef) · \(Format.sizeBucket(pr.size)) +\(pr.additions) −\(pr.deletions)")
                    .scaled(.code).foregroundStyle(Theme.quiet).lineLimit(1).textSelection(.enabled)
            }
            .padding(.top, 4)
        } actions: {
            PullRequestActions(pr: pr, model: model)
        } main: {
            if let error = model.sessionErrors[pr.url] {
                Text(error).scaled(.secondary).foregroundStyle(Theme.danger).textSelection(.enabled)
            }
            PullRequestMain(pr: pr, model: model, tab: Binding { shown } set: { picked = $0 }) {
                description
                ConversationSection(pr: pr, model: model)
            }
        } details: {
            if pr.state == .open {
                NextStepCard(pr: pr, session: model.state.session(for: pr), model: model)
                TaskChecks(pr: pr, model: model)
            }
            if let task { TaskOfPullRequest(task: task, model: model).ruleAbove() }
            TaskJiraSection(pr: pr, model: model).ruleAbove()
            AboutCard(pr: pr, model: model).ruleAbove()
        }
    }
}

/// The task a PR belongs to, in its page's details column: its key, its worker, and the way to its page.
private struct TaskOfPullRequest: View {
    var task: WorkTask
    var model: AppModel
    var open: (@MainActor (Route) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Task").padding(.bottom, 8)
            FieldRows(labelWidth: 64) {
                FieldRow("Task", TaskHeader.label(task), mono: true)
                if let worker = task.worker { FieldRow("Worker", worker.name, mono: true) }
                if task.pullRequests.count > 1 {
                    FieldRow("With", TaskHeader.pullRequests(task.pullRequests), mono: true)
                }
            }
            HStack(spacing: 12) {
                if let worker = task.worker {
                    Button("Show in iTerm") { model.show(jobId: worker.id) }.buttonStyle(.desk(.secondary, .small))
                        .help("Show \(worker.name)'s pane in iTerm")
                }
            }
            .padding(.top, 10)
        }
    }
}

/// The PR's Jira ticket: its key and where Jira has it, which opens it, with the move the app suggests when Jira is
/// behind; or that it names none.
private struct TaskJiraSection: View {
    var pr: PullRequest
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Jira")
            if let key = model.state.ticketKeys[pr.url]?.first {
                let ticket = model.state.ticket(key)
                HStack(spacing: 6) {
                    Text(key).scaled(.code)
                    Text("· \(ticket?.status ?? "not among your tickets")").foregroundStyle(Theme.quiet)
                    if let drift = model.state.drift(forKey: key) { DriftBadge(drift: drift, model: model) }
                }
                .help(ticket.map { "\(key): \($0.summary)" } ?? "\(key) is not among the tickets Jira gave the app")
                if let ticket {
                    Button("Open in Jira") { model.open(ticket.url) }
                        .buttonStyle(.plain).underline().scaled(.secondary).foregroundStyle(Theme.quiet).handCursor()
                }
            } else {
                Text("No ticket: a task of its own").foregroundStyle(Theme.quiet).help("No Jira key in the branch name or title")
            }
        }
    }
}

/// Your PR's main column, in two tabs: its conversation (the description and what was said), or the code it changed with
/// each review thread under its line. A tab, not a screen of its own like a review's diff: the next step and the facts
/// stay beside it.
enum PullRequestTab: Hashable { case conversation, files }

/// How Files changed lays a diff out: one column, or the old file beside the new. Kept until you pick the other.
enum DiffLayout: String { case inline, split }

private struct PullRequestMain<Conversation: View>: View {
    var pr: PullRequest
    var model: AppModel
    @Binding var tab: PullRequestTab
    @ViewBuilder var conversation: Conversation
    @AppStorage("diffLayout") private var layout: DiffLayout = .inline
    @State private var width: CGFloat = 0
    @Environment(\.textScale) private var scale

    var body: some View {
        // Narrower than this, a side-by-side diff's halves are too thin to read code in: inline, whatever was picked,
        // until the window is wide again.
        let fitsSplit = width >= 720 * scale
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                Segmented(
                    options: [
                        .init(value: .conversation, title: "Conversation"),
                        .init(value: .files, title: "Files changed", count: model.diffs[pr.url]?.files.count),
                    ],
                    selection: $tab
                )
                Spacer(minLength: 0)
                if tab == .files {
                    Segmented(
                        options: [.init(value: DiffLayout.inline, title: "Inline"), .init(value: .split, title: "Side by side")],
                        selection: Binding { fitsSplit ? layout : .inline } set: { layout = $0 }
                    )
                    .disabled(!fitsSplit)
                    .help(fitsSplit ? "One column, or the old file beside the new" : "Too narrow for side by side: widen the window")
                }
            }
            switch tab {
            case .conversation: VStack(alignment: .leading, spacing: 24) { conversation }
            case .files: PullRequestFiles(pr: pr, model: model, layout: fitsSplit ? layout : .inline)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// The code your PR changed, a box per file that folds, each review thread under the line it ends on, to reply to or
/// resolve there. Fetched when the tab opens, and again once new commits move the PR's head: it is your branch, so the
/// newest code is the one to see, where a review's diff asks first.
private struct PullRequestFiles: View {
    var pr: PullRequest
    var model: AppModel
    var layout: DiffLayout
    /// The files whose fold you changed from how the diff opened: a large file opens folded, the rest unfolded.
    @State private var flipped: Set<String> = []
    @Environment(\.textScale) private var scale

    var body: some View {
        Group {
            if let diff = model.diffs[pr.url] {
                // Out to the column's edges, so the scroll bar sits in the margin, clear of the boxes.
                ScrollView {
                    files(diff)
                        .padding(EdgeInsets(top: 0, leading: 24, bottom: 20, trailing: 24))
                }
                .deskScrollBar()
                .padding(.horizontal, -24)
            } else if let error = model.diffErrors[pr.url] {
                EmptyState(icon: "exclamationmark.triangle", text: "Couldn't load the changes.", detail: error,
                           actionTitle: "Retry", action: { model.loadDiff(pr, force: true) })
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: "\(pr.url) \(pr.headSha)") { model.loadDiff(pr, force: model.diffs[pr.url].map { $0.sha != pr.headSha } ?? false) }
        .task(id: "\(pr.url) \(pr.updatedAt)") { await model.loadConversation(pr) }
    }

    /// A box per file drawn a row at a time, every line an item of the lazy stack, as the review's diff draws it. A file's
    /// whole box as one item laid out all its lines at once as it scrolled in: thousands, for a large file unfolded. A hang
    /// while scrolling the tab, the window laying itself out without end, was reported with that shape.
    private func files(_ diff: LoadedDiff) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if diff.files.isEmpty { Text("No changes.").scaled(.secondary).foregroundStyle(Theme.quiet) }
            ForEach(diff.files) { file in
                let large = diff.foldedAtFirst.contains(file.path)
                let folded = large != flipped.contains(file.path)
                DiffFileHeader(file: file, folded: folded, large: large) { flipped.formSymmetricDifference([file.path]) }
                    .reviewBox(folded ? .whole : .top, fill: Theme.surface, line: Theme.rule)
                if !folded {
                    if file.isBinary {
                        Text("Binary file").font(DiffType(scale: scale).mono).foregroundStyle(Theme.quiet).padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .reviewBox(.middle, fill: Theme.surface, line: Theme.rule)
                    }
                    if layout == .split {
                        let rows = diff.splitRows[file.path] ?? []
                        ForEach(rows.indices, id: \.self) { index in
                            switch rows[index] {
                            case .hunk(let header):
                                DiffHunkRow(header: header).reviewBox(.middle, fill: Theme.surface, line: Theme.rule)
                            case .pair(let left, let right):
                                // The threads of both sides under the pair, an unchanged line's once.
                                VStack(alignment: .leading, spacing: 0) {
                                    DiffSplitRow(left: left, right: right)
                                    ForEach(left == right ? [left].compactMap { $0 } : [left, right].compactMap { $0 }, id: \.self) {
                                        DiffThreads(line: $0, path: file.path, pr: pr, model: model)
                                    }
                                }
                                .reviewBox(.middle, fill: Theme.surface, line: Theme.rule)
                            }
                        }
                    } else {
                        let rows = diff.rows[file.path] ?? []
                        ForEach(rows.indices, id: \.self) { index in
                            switch rows[index] {
                            case .hunk(let header):
                                DiffHunkRow(header: header).reviewBox(.middle, fill: Theme.surface, line: Theme.rule)
                            case .line(let line):
                                // One item with its threads, which are empty on nearly every line.
                                VStack(alignment: .leading, spacing: 0) {
                                    DiffLineRow(line: line)
                                    DiffThreads(line: line, path: file.path, pr: pr, model: model)
                                }
                                .reviewBox(.middle, fill: Theme.surface, line: Theme.rule)
                            }
                        }
                    }
                    Color.clear.frame(height: 6).reviewBox(.bottom, fill: Theme.surface, line: Theme.rule)
                }
                Color.clear.frame(height: Theme.Space.m)
            }
        }
    }
}

/// The page header's presses on an open PR, first: Ready for review on a draft; on a ready PR, Convert to draft and
/// Merge, a squash unless its arrow picks another way, which asks first. Then Open on GitHub, and ⋯ with the branch and
/// link to copy and Close. An ended PR has only the last two.
private struct PullRequestActions: View {
    var pr: PullRequest
    var model: AppModel
    @State private var confirmingClose = false
    @State private var merging: MergeMethod?
    @State private var closing = false
    @State private var error: String?

    var body: some View {
        let busy = model.busyFlows.contains(pr.url)
        HStack(spacing: 8) {
            if pr.state == .open {
                if pr.isDraft {
                    Button("Ready for review") { model.markReady(pr) }
                        .buttonStyle(.desk).disabled(busy)
                        .help("Mark it ready for review, so reviewers can be asked")
                } else {
                    Button("Convert to draft") { Task { error = await model.convertToDraft(pr) } }
                        .buttonStyle(.desk).disabled(busy)
                        .help("Turn it back into a draft")
                    // A merge holds the PR in `busyFlows` until it is done.
                    MergeButton(blocker: mergeBlocker, busy: busy) { merging = $0 }
                }
            }
            Button { model.open(pr.url) } label: { OpenOnGitHubLabel() }.buttonStyle(.desk)
            more(busy: busy)
        }
        .confirmationDialog(
            // Verbatim: a localized title prints the number as "1,082".
            Text(verbatim: merging?.question(pr.number, base: pr.baseRef) ?? ""),
            isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } }),
            presenting: merging
        ) { method in
            Button(method.title) { Task { error = await model.merge(pr, method: method) } }
        } message: { method in
            Text(pr.checks.isPending ? "CI is still running, so GitHub may refuse the merge until it passes." : method.outcome(pr.baseRef))
        }
        .confirmationDialog(Text(verbatim: "Close #\(pr.number) without merging?"), isPresented: $confirmingClose) {
            Button("Close pull request", role: .destructive) {
                closing = true
                Task {
                    error = await model.close(pr)
                    closing = false
                }
            }
        } message: {
            Text("It closes without merging. It can be reopened on GitHub.")
        }
        .alert(
            // The message says which change failed: a merge, a close, or turning it back into a draft.
            Text(verbatim: "#\(pr.number) didn't change"),
            isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
        ) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    /// ⋯: the branch and link to copy, and Close, which asks first.
    private func more(busy: Bool) -> some View {
        Menu {
            Button("Copy Branch") { Clipboard.copy(pr.headRef) }
            Button("Copy Link") { Clipboard.copy(pr.url) }
            if pr.state == .open {
                Divider()
                // Not while a merge or a flow press is under way on it.
                Button("Close Pull Request…", role: .destructive) { confirmingClose = true }
                    .disabled(closing || busy)
            }
        } label: {
            Group {
                if closing || busy { ProgressView().controlSize(.small) } else { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)) }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 32, height: 32)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.control))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Copy its branch or link, or close it")
        .accessibilityLabel("More")
    }

    /// Why Merge is greyed: not ready to merge yet, in the words its row uses, or what GitHub would refuse it for.
    private var mergeBlocker: String? {
        FlowStage.of(pr) == .approved ? pr.mergeBlocker : RowState.of(pr).title
    }
}

/// Merge as GitHub's button has it: green while the PR can merge, grey and greyed with why while it can't. Its face is
/// the way you merge, a squash until you pick another on its arrow; the pick only changes the button, and is kept as
/// yours until you pick again.
private struct MergeButton: View {
    var blocker: String?
    var busy: Bool
    var merge: (MergeMethod) -> Void
    @AppStorage("mergeMethod") private var method: MergeMethod = .squash
    @State private var picking = false

    var body: some View {
        let enabled = blocker == nil && !busy
        HStack(spacing: 0) {
            Button { merge(method) } label: {
                Text(method.title).padding(.leading, 14).padding(.trailing, 11).frame(height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(enabled ? Color.white.opacity(0.4) : Theme.control).frame(width: 1, height: 18)
            Button { picking = true } label: {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(enabled ? Color.white : Theme.quiet)
                    .frame(width: 30, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Other ways to merge")
            // Drawn here rather than as a system menu, whose tick column sits tight against the text: GitHub's list, a
            // row of the same height for each way, the tick in a column of its own.
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(MergeMethod.allCases, id: \.self) { option in
                        MergeOptionRow(option: option, picked: option == method) {
                            method = option
                            picking = false
                        }
                    }
                }
                .padding(6)
                .scaledFrame(width: 300)
            }
        }
        .scaled(.body.weight(.semibold))
        .foregroundStyle(enabled ? Color.white : Theme.quiet)
        .background(enabled ? Theme.mergeGreen : Theme.inset, in: RoundedRectangle(cornerRadius: 7))
        .disabled(!enabled)
        .fixedSize()
        .help(blocker.map { "Can't merge yet: \($0)" } ?? "\(method.title); the arrow picks another way, which it keeps")
    }
}

/// One way to merge in Merge's list: a tick in its own column while it is the button's, a clear gap, then the way and
/// what it does to the commits on the line under it. Every row the same height; lit under the pointer.
private struct MergeOptionRow: View {
    var option: MergeMethod
    var picked: Bool
    var pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink)
                    .frame(width: 14).opacity(picked ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title).scaled(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(option.summary).scaled(.secondary).foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(hovering ? Theme.inset : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

extension MergeMethod {
    /// GitHub's words for it, on the button and in the menu.
    var title: String {
        switch self {
        case .squash: "Squash and merge"
        case .merge: "Create a merge commit"
        case .rebase: "Rebase and merge"
        }
    }

    /// What it does with the commits, in one short line under its title in the menu.
    var summary: String {
        switch self {
        case .squash: "All commits as one commit"
        case .merge: "All commits, joined by a merge commit"
        case .rebase: "All commits, replayed one by one"
        }
    }

    /// What it does with the PR's commits, in the question before it goes out.
    func outcome(_ base: String) -> String {
        switch self {
        case .squash: "Its commits become one commit on \(base)."
        case .merge: "Its commits are added to \(base) with a merge commit."
        case .rebase: "Its commits are rebased onto \(base) one by one, with no merge commit."
        }
    }

    /// The question before it goes out.
    func question(_ number: Int, base: String) -> String {
        switch self {
        case .squash: "Squash and merge #\(number) into \(base)?"
        case .merge: "Merge #\(number) into \(base) with a merge commit?"
        case .rebase: "Rebase and merge #\(number) onto \(base)?"
        }
    }
}

private extension View {
    /// A hairline in the middle of the 24 pt gap above a details section, so the sections read apart.
    func ruleAbove() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1).offset(y: -12) }
    }
}
