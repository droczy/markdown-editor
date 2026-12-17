import AppKit
import WebKit

/// The view that shows the rendering of a document.
///
/// It shows one page that the core made, and nothing else. The core keeps
/// everything of a document out of the page that could run or load
/// something, and the page forbids both once more. The settings here are the
/// last line, and they hold whatever the page is: no script of a page runs
/// in this view, the view loads nothing, and it does not leave the page.
///
/// One thing no setting can do. When a click on a link starts a navigation,
/// WebKit connects to the host of the link before it asks the app whether to
/// go there; the tests show it. That is why the core puts no address into a
/// page that a click could follow.
@MainActor
public final class RenderView: NSObject, WKNavigationDelegate {
  /// The view to put into a window.
  public let webView: WKWebView

  private var isSealed = false
  private var whenLoaded: CheckedContinuation<Void, Never>?

  public override init() {
    let configuration = WKWebViewConfiguration()
    // No script that a page brings runs. Scripts that the app adds itself
    // would still run; there are none yet.
    configuration.defaultWebpagePreferences.allowsContentJavaScript = false
    // Whatever a page stores is gone with the view and never reaches the
    // disk.
    configuration.websiteDataStore = .nonPersistent()
    // The warning asks a service about addresses, which would tell it what
    // the owner is reading. The view loads no address in any case.
    configuration.preferences.isFraudulentWebsiteWarningEnabled = false
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init()
    webView.navigationDelegate = self
    // A preview would load the target of a link before the owner asked for
    // it.
    webView.allowsLinkPreview = false
  }

  /// Shows a page that the core made. Returns when the page is loaded.
  public func show(page: String) async {
    do {
      try await seal()
    } catch {
      // A view that could not be sealed does not show a document. The
      // sentence is the app's own and holds nothing of the document.
      await load("<p>The document is not shown: the view could not be sealed off (\(error)).</p>")
      return
    }
    await load(page)
  }

  /// Keeps the view from loading anything, whatever a page names. The rule
  /// is WebKit's own means of blocking and does not depend on the page, so
  /// it holds even for a page that is not from the core.
  private func seal() async throws {
    if isSealed { return }
    let everything = #"[{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}}]"#
    let rule = try await WKContentRuleListStore.default().compileContentRuleList(
      forIdentifier: "block-every-load", encodedContentRuleList: everything)
    guard let rule else { throw CocoaError(.featureUnsupported) }
    webView.configuration.userContentController.add(rule)
    isSealed = true
  }

  private func load(_ page: String) async {
    // An earlier page that is still loading is replaced; whoever waits for
    // it is let go.
    whenLoaded?.resume()
    await withCheckedContinuation { continuation in
      whenLoaded = continuation
      // The page gets no address of its own. Whatever it names is then not
      // next to it on disk, and it stands in no relation to any site.
      webView.loadHTMLString(page, baseURL: nil)
    }
  }

  private func loadingEnded() {
    whenLoaded?.resume()
    whenLoaded = nil
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loadingEnded()
  }

  public func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
  ) {
    loadingEnded()
  }

  public func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) {
    loadingEnded()
  }

  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    loadingEnded()
  }

  public func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
  ) async -> WKNavigationActionPolicy {
    guard let address = navigationAction.request.url, Self.staysOnThePage(address) else {
      return .cancel
    }
    return .allow
  }

  /// Whether an address is the page itself or a place on it.
  ///
  /// A page that was handed over as text has the address `about:blank`.
  /// Every other address would make the view leave the page: a link that was
  /// clicked, a redirect that the page asks for, a file that was dropped on
  /// the view.
  static func staysOnThePage(_ address: URL) -> Bool {
    var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
    parts?.fragment = nil
    return parts?.string == "about:blank"
  }
}
