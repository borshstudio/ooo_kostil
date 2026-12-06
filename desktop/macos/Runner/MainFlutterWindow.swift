import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let taskStorage = FlutterMethodChannel(
      name: "smart_warehouse/task_storage",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    taskStorage.setMethodCallHandler { call, result in
      guard call.method == "applicationSupportPath" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path)
    }

    super.awakeFromNib()
    title = "УмныйСклад"
  }
}
