import Foundation

public struct DeskConfig: Codable, Sendable, Equatable {
    public var repoRoots: [String] = ["~/Repos"]
    public var githubOrg: String = "FhenixProtocol"
    /// `owner/name` of the repositories to watch, picked in Settings from what GitHub lists for the org.
    /// Empty by default: the app tracks nothing until you say so.
    public var trackedRepos: [String] = []
    public var ghPath: String = ""
    /// PRs by these authors stay out of the review queue.
    public var botLogins: [String] = ["claude", "github-actions", "dependabot", "renovate"]
    /// PRs a workflow opens under a human token: recognised by title and kept out of the review queue too.
    public var automatedTitlePrefixes: [String] = ["Update Submodule from"]
    /// The one Jira project Desk reads, by key: PRO. Empty until Setup or Settings picks one.
    public var jiraProjectKey: String = ""
    /// The project as a list, for the matchers and searches that take several.
    public var jiraProjectKeys: [String] { jiraProjectKey.isEmpty ? [] : [jiraProjectKey] }
    /// Where a ticket goes when you start on it, while one of its pull requests waits for review, and once they have
    /// all landed: names of the project's own statuses, picked from what Jira lists for it, since every project calls
    /// them something else. Names, not ids: they are what `acli jira workitem transition --status` wants, emoji and
    /// all. Empty turns that move off.
    public var jiraInProgressStatus: String = ""
    public var jiraReviewStatus: String = ""
    public var jiraDoneStatus: String = ""
    public var githubPollSeconds: Int = 180
    /// The local scan, worktrees and Claude Code's sessions with them: 15 s, so a session going to work, asking you
    /// something or finishing shows within moments. It runs no network calls, and one scan is a few git processes per
    /// repo and worktree.
    public var gitPollSeconds: Int = 15
    /// How often Jira is asked, before `PollBackoff` stretches it while Jira keeps failing.
    public var jiraPollSeconds: Int = 300
    public var notificationsEnabled: Bool = true
    public var claudePath: String = ""
    /// The Atlassian CLI. It owns the Jira credentials, the way `gh` owns the GitHub ones.
    public var acliPath: String = ""
    /// Whether what Desk would notify you about goes to the master session, as lines of `events.jsonl`, whether or not
    /// notifications are on.
    public var sendEvents: Bool = true
    /// The folders the master session can see besides its own. Nil follows `repoRoots`, so it starts as your repo roots
    /// and keeps up with them until you edit the list.
    public var masterFolders: [String]?
    /// A folder of plugins the master and review sessions load in place of the installed ones (`--plugin-dir`), and the
    /// master passes on to every worker: for trying skill changes before they ship. Empty uses the installed plugins.
    public var pluginDir: String = ""
    /// Light, Dark, or whatever macOS is set to.
    public var appearance: Appearance = .system
    /// The accent as `#RRGGBB`: the primary buttons, the selected row, the app's mark.
    public var accent: String = DeskConfig.accents[0]
    /// Where the master and its workers show: iTerm2, through tmux's control mode, or Terminal.app.
    public var terminalApp: TerminalApp = .iTerm

    /// The accents Settings offers: Instrument's indigo first, then teal, violet and graphite.
    public static let accents = ["#4453D6", "#0F766E", "#7C3AED", "#1F2937"]

    public enum Appearance: String, Codable, Sendable, CaseIterable {
        case system, light, dark
    }

    public enum TerminalApp: String, Codable, Sendable, CaseIterable {
        case iTerm, terminal
    }

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case repoRoots, githubOrg, trackedRepos, ghPath, botLogins, automatedTitlePrefixes, jiraProjectKey
        case jiraInProgressStatus, jiraReviewStatus, jiraDoneStatus
        case githubPollSeconds, gitPollSeconds, jiraPollSeconds
        case notificationsEnabled
        case claudePath, acliPath
        case sendEvents, masterFolders, pluginDir
        case appearance, accent, terminalApp
    }

    private enum LegacyKeys: String, CodingKey { case jiraProjectKeys }

    /// Every key is optional and read on its own, so a config.json written before a field existed, or edited by hand to
    /// one value of the wrong type, keeps every other setting. Synthesized decoding would fail the whole file on either.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DeskConfig()
        repoRoots = (try? c.decodeIfPresent([String].self, forKey: .repoRoots)) ?? d.repoRoots
        githubOrg = (try? c.decodeIfPresent(String.self, forKey: .githubOrg)) ?? d.githubOrg
        trackedRepos = (try? c.decodeIfPresent([String].self, forKey: .trackedRepos)) ?? d.trackedRepos
        ghPath = (try? c.decodeIfPresent(String.self, forKey: .ghPath)) ?? d.ghPath
        botLogins = (try? c.decodeIfPresent([String].self, forKey: .botLogins)) ?? d.botLogins
        automatedTitlePrefixes = (try? c.decodeIfPresent([String].self, forKey: .automatedTitlePrefixes)) ?? d.automatedTitlePrefixes
        // A config from when Desk read several projects keeps the first.
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent([String].self, forKey: .jiraProjectKeys)
        jiraProjectKey = (try? c.decodeIfPresent(String.self, forKey: .jiraProjectKey)) ?? legacy?.first ?? d.jiraProjectKey
        jiraInProgressStatus = (try? c.decodeIfPresent(String.self, forKey: .jiraInProgressStatus)) ?? d.jiraInProgressStatus
        jiraReviewStatus = (try? c.decodeIfPresent(String.self, forKey: .jiraReviewStatus)) ?? d.jiraReviewStatus
        jiraDoneStatus = (try? c.decodeIfPresent(String.self, forKey: .jiraDoneStatus)) ?? d.jiraDoneStatus
        githubPollSeconds = (try? c.decodeIfPresent(Int.self, forKey: .githubPollSeconds)) ?? d.githubPollSeconds
        gitPollSeconds = (try? c.decodeIfPresent(Int.self, forKey: .gitPollSeconds)) ?? d.gitPollSeconds
        jiraPollSeconds = (try? c.decodeIfPresent(Int.self, forKey: .jiraPollSeconds)) ?? d.jiraPollSeconds
        notificationsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)) ?? d.notificationsEnabled
        claudePath = (try? c.decodeIfPresent(String.self, forKey: .claudePath)) ?? d.claudePath
        acliPath = (try? c.decodeIfPresent(String.self, forKey: .acliPath)) ?? d.acliPath
        sendEvents = (try? c.decodeIfPresent(Bool.self, forKey: .sendEvents)) ?? d.sendEvents
        masterFolders = (try? c.decodeIfPresent([String].self, forKey: .masterFolders)) ?? d.masterFolders
        pluginDir = (try? c.decodeIfPresent(String.self, forKey: .pluginDir)) ?? d.pluginDir
        appearance = (try? c.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? d.appearance
        accent = (try? c.decodeIfPresent(String.self, forKey: .accent)).flatMap { $0 }.flatMap(Self.validAccent) ?? d.accent
        terminalApp = (try? c.decodeIfPresent(TerminalApp.self, forKey: .terminalApp)) ?? d.terminalApp
    }

    /// `#RRGGBB`, upper-cased, or nil for anything else: a hand-edited accent that isn't a colour falls back to the default.
    public static func validAccent(_ value: String) -> String? {
        let hex = value.trimmingCharacters(in: .whitespaces).uppercased()
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        return hex
    }

    /// The folders the master can see: the ones you listed, or your repo roots.
    public var masterFolderList: [String] { masterFolders ?? repoRoots }
    /// `--plugin-dir <folder>` when plugins load from a folder, else nothing.
    public var pluginDirFlags: [String] {
        let folder = pluginDir.trimmingCharacters(in: .whitespaces)
        return folder.isEmpty ? [] : ["--plugin-dir", (folder as NSString).expandingTildeInPath]
    }

    /// Lowercased `owner/name`, which is how remotes and search qualifiers are compared.
    public var trackedRepoSlugs: [String] { trackedRepos.map { $0.lowercased() } }

    public var botLoginSet: Set<String> { Set(botLogins) }
    public var automation: Automation { Automation(logins: botLoginSet, titlePrefixes: automatedTitlePrefixes) }
    public var expandedRepoRoots: [String] { repoRoots.map { ($0 as NSString).expandingTildeInPath } }
    public var resolvedGhPath: String? { ghPath.isEmpty ? Shell.which("gh") : ghPath }
    public var resolvedClaudePath: String? { claudePath.isEmpty ? Shell.which("claude") : claudePath }
    public var resolvedAcliPath: String? { acliPath.isEmpty ? Shell.which("acli") : acliPath }
}

/// Files the app owns under ~/Library/Application Support/Fhenix Desk.
public struct AppSupport: Sendable {
    public let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.directory = base.appendingPathComponent("Fhenix Desk", isDirectory: true)
        }
    }

    public func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    public func load<T: Decodable>(_ type: T.Type, from name: String) throws -> T? {
        let url = url(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSON.decoder().decode(T.self, from: Data(contentsOf: url))
    }

    public func save<T: Encodable>(_ value: T, to name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSON.encoder().encode(value).write(to: url(name), options: .atomic)
    }

}

/// How long a source waits for its next poll after `failures` in a row: its interval, doubled for each failure, up to
/// `cap`. A source that keeps failing — Jira throttling acli for the account, say — is then asked less and less often,
/// which is what lets the throttle lift; one success puts it back on its interval.
public enum PollBackoff {
    public static func seconds(interval: Int, failures: Int, cap: Int = 1_800) -> Int {
        guard failures > 0 else { return interval }
        return min(interval << min(failures, 16), max(cap, interval))
    }
}
