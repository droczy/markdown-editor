import AppKit
import Core

/// A window that shows one document.
@MainActor
public final class DocumentWindow: NSObject, NSWindowDelegate {
  public let window: NSWindow
  public let renderView = RenderView()

  private let whenClosed: () -> Void

  /// Makes the window for a document that the core read from `file`.
  /// `whenClosed` is called once, when the window closes.
  init(file: URL, document: Document, whenClosed: @escaping () -> Void) {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 900),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false)
    self.whenClosed = whenClosed
    super.init()
    // AppKit would release a window when it closes. Swift counts the
    // references to it already, and the two together would free it twice.
    window.isReleasedWhenClosed = false
    window.title = file.lastPathComponent
    // Puts the icon of the file into the title bar, where it shows the
    // folder of the file and can be dragged like the file itself.
    window.representedURL = file
    window.contentView = renderView.webView
    window.delegate = self
    let renderView = renderView
    Task {
      await renderView.show(page: document.page)
    }
  }

  public func windowWillClose(_ notification: Notification) {
    whenClosed()
  }
}
