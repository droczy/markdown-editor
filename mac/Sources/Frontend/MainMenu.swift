import AppKit

/// The menu bar. A shortcut works only as the key of a menu item, so without
/// these menus neither quitting nor closing nor copying would have a key.
@MainActor
enum MainMenu {
  static func make() -> NSMenu {
    let bar = NSMenu()
    bar.addItem(submenu(app()))
    bar.addItem(submenu(file()))
    bar.addItem(submenu(edit()))
    let window = window()
    bar.addItem(submenu(window))
    // AppKit keeps the list of open windows in this menu.
    NSApp.windowsMenu = window
    return bar
  }

  private static func app() -> NSMenu {
    // The system shows the name of the app as the title of the first menu,
    // whatever title it is given here.
    let name = ProcessInfo.processInfo.processName
    let menu = NSMenu()
    menu.addItem(
      withTitle: "Hide \(name)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let others = menu.addItem(
      withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)),
      keyEquivalent: "h")
    others.keyEquivalentModifierMask = [.command, .option]
    menu.addItem(
      withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)),
      keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit \(name)", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    return menu
  }

  private static func file() -> NSMenu {
    let menu = NSMenu(title: "File")
    // The actions have no target: AppKit asks the window in front first and
    // the app last, and whoever knows the action carries it out.
    menu.addItem(
      withTitle: "Open…", action: #selector(AppDelegate.chooseFiles(_:)), keyEquivalent: "o")
    menu.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    return menu
  }

  private static func edit() -> NSMenu {
    let menu = NSMenu(title: "Edit")
    menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    menu.addItem(
      withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    return menu
  }

  private static func window() -> NSMenu {
    let menu = NSMenu(title: "Window")
    menu.addItem(
      withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)),
      keyEquivalent: "m")
    menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    return menu
  }

  private static func submenu(_ menu: NSMenu) -> NSMenuItem {
    let item = NSMenuItem()
    item.submenu = menu
    return item
  }
}
