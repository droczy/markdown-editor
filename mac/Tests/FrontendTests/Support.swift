import Foundation
import Testing
import WebKit

@testable import Frontend

/// A file of its own for one test, in a folder that goes when the test ends.
final class TemporaryFile {
  let url: URL

  init(named name: String, content: String) throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "editor-frontend-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    url = folder.appending(path: name)
    try Data(content.utf8).write(to: url)
  }

  var path: String { url.path(percentEncoded: false) }

  deinit {
    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
  }
}

/// A port of this machine that counts who knocks.
///
/// The system completes a connection before a program accepts it. So every
/// attempt to reach the port is waiting here when a test asks, whether or not
/// a single byte was sent. Nothing ever answers.
final class Port {
  let number: Int
  private let listener: Int32

  init() throws {
    let listener = socket(AF_INET, SOCK_STREAM, 0)
    guard listener >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    // Port 0 asks the system for any port that is free.
    address.sin_port = 0
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let ready = withUnsafeMutablePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
        bind(listener, generic, length) == 0
          && listen(listener, 16) == 0
          && getsockname(listener, generic, &length) == 0
          && fcntl(listener, F_SETFL, O_NONBLOCK) == 0
      }
    }
    guard ready else {
      close(listener)
      throw POSIXError(.init(rawValue: errno) ?? .EIO)
    }
    number = Int(UInt16(bigEndian: address.sin_port))
    self.listener = listener
  }

  /// The connections that arrived since the last call.
  func arrivals() -> Int {
    var count = 0
    while true {
      let connection = accept(listener, nil, nil)
      if connection < 0 { return count }
      close(connection)
      count += 1
    }
  }

  deinit {
    close(listener)
  }
}

/// Starts to show a page without waiting for it. A page whose defences have
/// failed may never finish loading, and a test has to fail then, not hang.
@MainActor
func start(_ view: RenderView, showing page: String) {
  Task {
    await view.show(page: page)
  }
}

/// Waits until a page has finished loading in a view.
@MainActor
func settled(_ webView: WKWebView) async throws {
  for _ in 0..<500 {
    if !webView.isLoading, try await value(of: "document.readyState", in: webView) == "complete" {
      return
    }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("the page never finished loading")
}

/// What a script says about a page. The script is one of the test, not of the
/// page, so it runs even in a view where no script of a page does.
@MainActor
func value(of script: String, in webView: WKWebView) async throws -> String {
  try await withCheckedThrowingContinuation { continuation in
    webView.evaluateJavaScript(script) { result, error in
      if let error {
        continuation.resume(throwing: error)
      } else {
        continuation.resume(returning: result as? String ?? "")
      }
    }
  }
}

/// The text of the first element that a selector finds on a page.
@MainActor
func text(of selector: String, in webView: WKWebView) async throws -> String {
  try await value(of: "document.querySelector('\(selector)').textContent", in: webView)
}

/// Waits for something that has to happen, and fails the test if it does not.
@MainActor
func eventually(_ what: Comment, _ happened: () -> Bool) async throws {
  for _ in 0..<500 {
    if happened() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record(what)
}

/// The time after which whatever a page set in motion has reached a port.
/// The controls in the tests arrive within a few hundredths of it.
let longEnough = Duration.seconds(1)
