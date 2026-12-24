import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // Open at a comfortable desktop size (sidebar layout), centered.
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let width = min(1280, screen.width * 0.9)
    let height = min(840, screen.height * 0.9)
    let frame = NSRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)
    self.setFrame(frame, display: true)
    self.minSize = NSSize(width: 420, height: 600)
    self.title = "Widi Second Brain"
    self.setFrameAutosaveName("WidiSecondBrainMain")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
