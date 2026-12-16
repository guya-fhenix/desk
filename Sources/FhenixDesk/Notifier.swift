import AppKit
import DeskCore
import Foundation
import UserNotifications

/// Posts one macOS notification per new nudge and remembers what it already sent.
@MainActor
final class Notifier {
    private static let deliveredFile = "notified.json"
    /// The category every nudge is posted in, and its one action: a click opens the item in Desk, this opens GitHub.
    // Plain constants, read by the delegate off the main actor.
    nonisolated fileprivate static let category = "nudge"
    nonisolated fileprivate static let openOnGitHub = "openOnGitHub"
    /// What a click on a notification does with its url: the model opens it on its screen in the window.
    static var onShow: ((String) -> Void)?
    private static let retention: TimeInterval = 30 * 86_400
    private static let notifiedKinds: Set<NudgeKind> = [.ciFailed, .changesRequested, .newThreads, .readyToMerge, .needsRebase, .reviewRequested]

    private let support: AppSupport
    private var delivered: [String: Date]
    private let center: UNUserNotificationCenter?
    private let delegate = OpenURLDelegate()

    init(support: AppSupport) {
        self.support = support
        delivered = (try? support.load([String: Date].self, from: Self.deliveredFile)) ?? [:]
        // UNUserNotificationCenter needs an app bundle. `swift run` has none.
        center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
        center?.delegate = delegate
        center?.setNotificationCategories([UNNotificationCategory(
            identifier: Self.category,
            actions: [UNNotificationAction(identifier: Self.openOnGitHub, title: "Open on GitHub")],
            intentIdentifiers: []
        )])
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Marks every current nudge as seen and returns the new ones of the kinds and severities it notifies about, which go
    /// to the master as events. Posts a notification for them only when `post` is true, so nudges that exist before all
    /// sources report once never fire, and none fires while notifications are off; and never for one `quiet` names. The
    /// master gets them either way: returning only the posted ones left the master without events whenever
    /// notifications were off.
    @discardableResult
    func deliver(_ nudges: [Nudge], post: Bool, quiet: (Nudge) -> Bool) -> [Nudge] {
        // A run without a bundle posts nothing, and must not mark nudges seen in the file the installed app reads.
        guard let center else { return [] }
        let now = Date()
        let fresh = nudges.filter { delivered[$0.id] == nil && Self.notifiedKinds.contains($0.kind) && ($0.severity >= .warning || $0.kind == .readyToMerge) }
        for nudge in fresh {
            delivered[nudge.id] = now
            guard post, !quiet(nudge) else { continue }
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.detail
            content.sound = nudge.severity == .urgent ? .default : nil
            content.categoryIdentifier = Self.category
            if let url = nudge.url { content.userInfo["url"] = url }
            center.add(UNNotificationRequest(identifier: nudge.id, content: content, trigger: nil))
        }
        let cutoff = now.addingTimeInterval(-Self.retention)
        delivered = delivered.filter { $0.value > cutoff }
        try? support.save(delivered, to: Self.deliveredFile)
        return fresh
    }
}

private final class OpenURLDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// A click opens the item in Desk, where its buttons are; the notification's action goes to GitHub as before.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let url = response.notification.request.content.userInfo["url"] as? String, let parsed = URL(string: url) else { return }
        if response.actionIdentifier == Notifier.openOnGitHub {
            NSWorkspace.shared.open(parsed)
        } else {
            await MainActor.run { Notifier.onShow?(url) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
