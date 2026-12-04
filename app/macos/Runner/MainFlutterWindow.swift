import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // Open wide enough for the two-column daily page; remember the user's
    // size and position after that.
    self.minSize = NSSize(width: 420, height: 600)
    self.setContentSize(NSSize(width: 1280, height: 860))
    self.center()
    self.setFrameAutosaveName("JournalPlanMain")
    self.title = "JournalPlan"

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
