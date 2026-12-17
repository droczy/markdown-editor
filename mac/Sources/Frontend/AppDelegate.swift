import AppKit
import Core

/// The app: it opens files, each in a window of its own.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
  /// The open windows, by the file each one shows.
  private var windows: [URL: DocumentWindow] = [:]
  private var cascade = NSPoint.zero
  private var wasAskedToOpen = false

  public override init() {
    super.init()
  }

  public func applicationWillFinishLaunching(_ notification: Notification) {
    NSApp.mainMenu = MainMenu.make()
  }

  public func applicationDidFinishLaunching(_ notification: Notification) {
    // Files reach the app in two ways. The system hands them over, when the
    // app is started from the Finder or with `open`; those have arrived by
    // now. Or they are named on the command line, when the program is
    // started as such; AppKit does not look there, as a start with a file
    // name showed.
    let named = Self.files(named: CommandLine.arguments)
    if !named.isEmpty {
      for file in named {
        show(file)
      }
      quitWithoutWindows()
    } else if !wasAskedToOpen {
      // Started without a file, the app asks for one instead of sitting
      // there without a window.
      chooseFiles(nil)
    }
    NSApp.activate()
  }

  /// The files that a command line names. The first word is the program.
  /// A word that starts with a dash is a setting for AppKit and takes the
  /// word after it as its value; neither is a file. A path that is not
  /// absolute starts at the folder the program was started in.
  static func files(named arguments: [String]) -> [URL] {
    var files: [URL] = []
    var words = arguments.dropFirst().makeIterator()
    while let word = words.next() {
      if word.hasPrefix("-") {
        _ = words.next()
      } else {
        files.append(URL(fileURLWithPath: word))
      }
    }
    return files
  }

  public func application(_ application: NSApplication, open urls: [URL]) {
    wasAskedToOpen = true
    for file in urls {
      show(file)
    }
    quitWithoutWindows()
  }

  public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  /// The window for a file: the one that shows it already, or a new one. A
  /// file never gets a second window. The window is not brought to the
  /// screen here, so that a test can ask for one without anything
  /// appearing.
  func window(for file: URL) throws -> DocumentWindow {
    // Two spellings of one path are one file and get one window.
    let file = file.standardizedFileURL
    if let open = windows[file] {
      return open
    }
    let document = try openDocument(path: file.path(percentEncoded: false))
    let opened = DocumentWindow(file: file, document: document) { [weak self] in
      self?.windows[file] = nil
    }
    windows[file] = opened
    if cascade == .zero {
      opened.window.center()
    }
    cascade = opened.window.cascadeTopLeft(from: cascade)
    return opened
  }

  /// Asks the owner which files to open.
  @objc public func chooseFiles(_ sender: Any?) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    // No kind of file is ruled out: a README or a file of notes often has
    // no extension that says what it is.
    if panel.runModal() == .OK {
      for file in panel.urls {
        show(file)
      }
    }
    quitWithoutWindows()
  }

  /// Brings the window of a file to the front, or says why the file could
  /// not be opened.
  private func show(_ file: URL) {
    do {
      try window(for: file).window.makeKeyAndOrderFront(nil)
    } catch {
      let alert = NSAlert()
      alert.messageText = "The file could not be opened."
      alert.informativeText = Self.message(of: error)
      alert.runModal()
    }
  }

  /// The sentence of the core about an error, without the wrapping that
  /// Swift would print around it.
  static func message(of error: any Error) -> String {
    if case OpenError.Unreadable(let message) = error {
      return message
    }
    return error.localizedDescription
  }

  /// Without a window the app has nothing to show and no window whose
  /// closing would end it, for instance after the only file could not be
  /// opened.
  private func quitWithoutWindows() {
    if windows.isEmpty {
      NSApp.terminate(nil)
    }
  }
}
