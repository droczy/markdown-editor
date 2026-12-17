import AppKit
import Frontend

// The app has no storyboard to start it, so it is set up by hand. The
// delegate is held here: the application keeps only a weak reference to it.
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
