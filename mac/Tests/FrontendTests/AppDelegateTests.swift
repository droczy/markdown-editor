import AppKit
import Core
import Foundation
import Testing

@testable import Frontend

// The tests ask the app for windows without bringing them to the screen, so
// nothing flashes up while the checks run.

@MainActor
@Suite struct AppDelegateTests {
  @Test func givesAFileAWindowNamedAfterIt() throws {
    let file = try TemporaryFile(named: "notes.md", content: "# Notes\n")
    let app = AppDelegate()
    let opened = try app.window(for: file.url)
    #expect(opened.window.title == "notes.md")
    #expect(opened.window.representedURL == file.url.standardizedFileURL)
    #expect(!opened.window.isVisible)
  }

  @Test func givesAFileOneWindowHoweverItsPathIsSpelled() throws {
    let file = try TemporaryFile(named: "notes.md", content: "# Notes\n")
    let detour = file.url.deletingLastPathComponent().appending(path: "./notes.md")
    let app = AppDelegate()
    let first = try app.window(for: file.url)
    let second = try app.window(for: detour)
    #expect(first === second)
  }

  @Test func forgetsAWindowThatWasClosed() throws {
    let file = try TemporaryFile(named: "notes.md", content: "# Notes\n")
    let app = AppDelegate()
    let first = try app.window(for: file.url)
    first.window.close()
    let second = try app.window(for: file.url)
    #expect(first !== second)
  }

  @Test func findsTheFilesOnACommandLine() {
    let here = FileManager.default.currentDirectoryPath
    func paths(_ arguments: String...) -> [String] {
      AppDelegate.files(named: arguments).map { $0.path(percentEncoded: false) }
    }
    #expect(paths("program").isEmpty)
    #expect(paths("program", "notes.md", "/tmp/other.md") == ["\(here)/notes.md", "/tmp/other.md"])
    // What Xcode and the system add to a command line are settings, not
    // files.
    #expect(paths("program", "-NSDocumentRevisionsDebugMode", "YES", "a.md") == ["\(here)/a.md"])
  }

  @Test func saysWhyAFileCouldNotBeOpened() throws {
    let file = try TemporaryFile(named: "notes.md", content: "")
    let missing = file.url.deletingLastPathComponent().appending(path: "missing.md")
    let app = AppDelegate()
    let error = #expect(throws: OpenError.self) {
      try app.window(for: missing)
    }
    let message = AppDelegate.message(of: try #require(error))
    #expect(message.hasPrefix("cannot read "))
    #expect(message.contains("missing.md"))
  }
}
