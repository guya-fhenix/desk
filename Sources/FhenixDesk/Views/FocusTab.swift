import DeskCore
import SwiftUI
import WebKit

/// The page the master session draws for you, `master/focus.html`: what matters, what needs a look, what comes next, in
/// whatever form it picks. Desk only shows it, and shows it again whenever the file changes; it never asks for one.
/// Its web links open in your browser, and the page has no way into Desk: no scripts run, and nothing loads but the
/// file and what sits beside it in its folder.
struct FocusTab: View {
    @Environment(AppModel.self) private var model
    /// The page's modification date as last read; nil while there is no page.
    @State private var drawn: Date?

    var body: some View {
        let page = model.masterFolder.focusPage
        Group {
            if let drawn {
                FocusPageView(page: page, drawn: drawn)
            } else {
                EmptyState(icon: "doc.richtext", text: "The master hasn't drawn this page yet.")
                    .padding(EdgeInsets(top: 18, leading: 28, bottom: 16, trailing: 28))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Theme.ground)
        // ponytail: reads the file's date every 2 s; a vnode watch on the file and its folder (the master may write it in
        // place or by a rename) if this ever costs anything.
        .task(id: page) {
            while !Task.isCancelled {
                let date = (try? FileManager.default.attributesOfItem(atPath: page.path))?[.modificationDate] as? Date
                if date != drawn { drawn = date }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// The row `by` steps from `id`, held at the ends; the first row when nothing is selected. The Jira and Tasks
    /// screens' J and K walk their rows with it too.
    static func step(_ rows: [String], from id: String?, by offset: Int) -> String? {
        guard let id, let index = rows.firstIndex(of: id) else { return rows.first }
        return rows[min(max(index + offset, 0), rows.count - 1)]
    }

    /// The checks in a word: "passing", "failing", "running". Search says it the same way.
    static func checks(_ pr: PullRequest) -> String {
        switch pr.checks {
        case .success: return "passing"
        case .failure, .error: return "failing"
        case .pending, .expected: return "running"
        case .none: return "no checks"
        }
    }
}

/// The page in a web view, loaded again each time `drawn` moves. A load of the page itself, or of a place in it, stays;
/// a web or mail link opens in the default browser or mail app, and anything else goes nowhere.
private struct FocusPageView: NSViewRepresentable {
    var page: URL
    var drawn: Date

    func makeCoordinator() -> Coordinator { Coordinator(page: page) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The page is drawn from text others wrote (PR titles, ticket summaries): with scripts on, a stray tag in one
        // could click links or open windows by itself.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loaded != drawn else { return }
        context.coordinator.loaded = drawn
        // The folder, so the page can show the images and styles it keeps beside it.
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let page: URL
        var loaded: Date?

        init(page: URL) { self.page = page }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            if url.isFileURL, url.standardizedFileURL.path == page.standardizedFileURL.path { return decisionHandler(.allow) }
            if action.navigationType == .linkActivated { Self.open(url) }
            decisionHandler(.cancel)
        }

        /// A link meant for a new window: the browser's.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { Self.open(url) }
            return nil
        }

        /// Only the web and mail: any other scheme would hand the page an app (ssh, a script in its folder, a settings
        /// pane).
        private static func open(_ url: URL) {
            guard ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return }
            NSWorkspace.shared.open(url)
        }
    }
}

extension FocusKind {
    /// The chip's colour, a large card's edge and the menu bar's dot: red for yours to fix, green to merge, orange to
    /// answer, the accent for a review asked of you, Jira's blue for a ticket in motion; none for what only waits.
    var tone: Color? {
        switch self {
        case .ciFailed, .conflicts, .changesRequested: return Theme.danger
        case .readyToMerge: return Theme.ok
        case .needsRebase, .openThreads, .reviewDraft: return Theme.warn
        case .reviewAsked: return Theme.accentInk
        case .jiraMove, .inProgress: return Theme.jira
        case .draftReviewed, .draft, .waitingOnReview, .reviewTeam, .reviewOpen, .toStart, .merged: return nil
        }
    }
}
