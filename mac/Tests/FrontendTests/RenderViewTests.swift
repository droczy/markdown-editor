import Core
import Foundation
import Testing
import WebKit

@testable import Frontend

// A document is kept harmless three times over: the core lets nothing of it
// into the page that could run or load, the page forbids both, and the view
// neither runs nor loads. The first test takes a hostile document through
// all three. The tests after it take one line of defence at a time, with a
// page that the lines before it would never have let through.
//
// Each test that shows that nothing happens has a control: the same page in
// a web view without any defence, where the thing does happen. Without the
// control, silence could also mean that the test cannot hear.

@MainActor
@Suite struct RenderViewTests {
  @Test func showsAPageFromTheCore() async throws {
    let file = try TemporaryFile(named: "notes.md", content: "# Notes\n\nA *line*.\n")
    let view = RenderView()
    await view.show(page: try openDocument(path: file.path).page)
    // The view learns the title of a page a moment after the page is loaded.
    try await eventually("the view takes the title of the page") {
      view.webView.title == "notes.md"
    }
    #expect(try await text(of: "h1", in: view.webView) == "Notes")
    #expect(try await text(of: "em", in: view.webView) == "line")
  }

  /// The promise of the spec, from the file to the screen: the content of a
  /// file is only data, and the network is not reached, not even by a click.
  @Test func aHostileDocumentReachesNothing() async throws {
    let control = try Port()
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(picture(at: control), baseURL: nil)
    try await eventually("a page without defence reaches a port") { control.arrivals() > 0 }

    let port = try Port()
    let there = "http://127.0.0.1:\(port.number)"
    let file = try TemporaryFile(
      named: "hostile.md",
      content: """
        # Title

        [a link in Markdown](\(there)/link) and ![a picture in Markdown](\(there)/markdown.png)

        <img src="\(there)/raw.png">
        <script src="\(there)/script.js"></script>
        <script>fetch("\(there)/fetch")</script>
        <link rel="stylesheet" href="\(there)/style.css">
        <style>body { background: url(\(there)/background.png) }</style>
        <iframe src="\(there)/frame"></iframe>
        <meta http-equiv="refresh" content="0; url=\(there)/refresh">
        <video src="\(there)/video.mp4" autoplay></video>
        """)
    let view = RenderView()
    start(view, showing: try openDocument(path: file.path).page)
    try await eventually("the document is shown") { view.webView.title == "hostile.md" }
    #expect(try await text(of: "a[data-href]", in: view.webView) == "a link in Markdown")
    _ = try await value(of: "document.querySelector('a[data-href]').click()", in: view.webView)
    try await Task.sleep(for: longEnough)

    #expect(port.arrivals() == 0)
    #expect(view.webView.url?.absoluteString == "about:blank")
    #expect(try await text(of: "h1", in: view.webView) == "Title")
  }

  /// The page alone, in a view without any defence: markup that got into a
  /// page of the core loads nothing and runs nothing, because the page
  /// forbids it.
  @Test func thePageForbidsLoadingAndRunning() async throws {
    let control = try Port()
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(picture(at: control), baseURL: nil)
    try await eventually("a page without defence reaches a port") { control.arrivals() > 0 }

    let port = try Port()
    let there = "http://127.0.0.1:\(port.number)"
    let file = try TemporaryFile(named: "plain.md", content: "text\n")
    let page = try openDocument(path: file.path).page
    let smuggled = """
      <main><img src="\(there)/picture.png">
      <script src="\(there)/script.js"></script>
      <script>document.title = 'ran'; fetch("\(there)/fetch")</script>
      <link rel="stylesheet" href="\(there)/style.css">
      <iframe src="\(there)/frame"></iframe>
      <video src="\(there)/video.mp4" autoplay></video>
      """
    #expect(page.contains("<main>"))
    let withoutDefence = WKWebView(frame: .zero)
    withoutDefence.loadHTMLString(
      page.replacingOccurrences(of: "<main>", with: smuggled), baseURL: nil)
    try await settled(withoutDefence)
    try await Task.sleep(for: longEnough)
    #expect(port.arrivals() == 0)
    #expect(withoutDefence.title == "plain.md")
  }

  /// The view alone: a page without any policy of its own loads nothing.
  @Test func theViewLoadsNothing() async throws {
    let control = try Port()
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(picture(at: control), baseURL: nil)
    try await eventually("a page without defence reaches a port") { control.arrivals() > 0 }

    let port = try Port()
    let there = "http://127.0.0.1:\(port.number)"
    let view = RenderView()
    start(
      view,
      showing: """
        \(picture(at: port))
        <link rel="stylesheet" href="\(there)/style.css">
        <iframe src="\(there)/frame"></iframe>
        <video src="\(there)/video.mp4" autoplay></video>
        <style>body { background: url(\(there)/background.png) }</style>
        """)
    try await Task.sleep(for: longEnough)
    #expect(port.arrivals() == 0)
  }

  /// The view alone: a page that brings scripts runs none of them.
  @Test func theViewRunsNoScriptOfAPage() async throws {
    let page = """
      <title>before</title>
      <body onload="document.title = 'ran'">
      <script>document.title = 'ran'</script>
      <img src="missing" onerror="document.title = 'ran'">
      """
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(page, baseURL: nil)
    try await eventually("a page without defence runs its script") { unprotected.title == "ran" }

    let view = RenderView()
    start(view, showing: page)
    try await Task.sleep(for: longEnough)
    #expect(view.webView.title == "before")
  }

  /// The view alone: a page that asks to be taken elsewhere stays.
  @Test func theViewDoesNotLeaveThePageOnItsOwn() async throws {
    let control = try Port()
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(redirect(to: control), baseURL: nil)
    try await eventually("a page without defence follows a redirect") { control.arrivals() > 0 }

    let port = try Port()
    let view = RenderView()
    start(view, showing: redirect(to: port))
    try await Task.sleep(for: longEnough)
    #expect(port.arrivals() == 0)
    #expect(view.webView.url?.absoluteString == "about:blank")
  }

  /// The view alone: it refuses to go to another page even where there is
  /// nothing to load. The rule that blocks every load would stop the two
  /// tests above on its own; an empty page needs no load, so here only the
  /// refusal is left to keep the page.
  @Test func theViewRefusesToGoToAnotherPage() async throws {
    let page = "<p>here</p><a href=\"about:blank?elsewhere\">away</a>"
    let unprotected = WKWebView(frame: .zero)
    unprotected.loadHTMLString(page, baseURL: nil)
    try await settled(unprotected)
    _ = try await value(of: "document.querySelector('a').click()", in: unprotected)
    try await eventually("a page without defence goes where a click sends it") {
      unprotected.url?.absoluteString == "about:blank?elsewhere"
    }

    let view = RenderView()
    await view.show(page: page)
    _ = try await value(of: "document.querySelector('a').click()", in: view.webView)
    try await Task.sleep(for: longEnough)
    #expect(view.webView.url?.absoluteString == "about:blank")
    #expect(try await text(of: "p", in: view.webView) == "here")
  }

  /// The view alone: after a click on a link to the web the page is still
  /// there. The view cannot do more. WebKit connects to the host of the link
  /// when the click starts a navigation, before it asks the app, so the port
  /// hears the click even though the app refuses to go. This test keeps that
  /// on record; it is the reason why the core puts no such link into a page.
  @Test func theViewStaysOnThePageAfterAClickButCannotHideIt() async throws {
    let port = try Port()
    let view = RenderView()
    await view.show(page: "<a href=\"http://127.0.0.1:\(port.number)/\">link</a>")
    _ = try await value(of: "document.querySelector('a').click()", in: view.webView)
    try await eventually("the host of a link hears a click on it") { port.arrivals() > 0 }
    #expect(view.webView.url?.absoluteString == "about:blank")
    #expect(try await text(of: "a", in: view.webView) == "link")
  }

  @Test func followsALinkToAPlaceOnThePage() async throws {
    let file = try TemporaryFile(named: "long.md", content: "[down](#below)\n\n# Below\n")
    let view = RenderView()
    await view.show(page: try openDocument(path: file.path).page)
    _ = try await value(of: "document.querySelector('a').click()", in: view.webView)
    try await eventually("the view jumps to the heading") {
      view.webView.url?.absoluteString == "about:blank#below"
    }
  }

  @Test func knowsWhichAddressesStayOnThePage() throws {
    let staying = ["about:blank", "about:blank#below"]
    let leaving = [
      "https://example.com/", "http://127.0.0.1/", "file:///etc/passwd", "about:srcdoc",
      "javascript:alert(1)", "data:text/html,x", "mailto:a@example.com",
    ]
    for address in staying {
      #expect(RenderView.staysOnThePage(try #require(URL(string: address))), "\(address)")
    }
    for address in leaving {
      #expect(!RenderView.staysOnThePage(try #require(URL(string: address))), "\(address)")
    }
  }

  private func picture(at port: Port) -> String {
    "<img src=\"http://127.0.0.1:\(port.number)/picture.png\">"
  }

  private func redirect(to port: Port) -> String {
    "<meta http-equiv=\"refresh\" content=\"0; url=http://127.0.0.1:\(port.number)/\">text"
  }
}
