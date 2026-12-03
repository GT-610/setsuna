import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var pendingLaunchUrls: [String] = []
  private var methodChannel: FlutterMethodChannel?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)

    // Route system "open URL" events (browsers, Finder, `open`) through the
    // same protocol integration channel Windows uses, so the Dart side
    // handles macOS links exactly like Windows command-line arguments.
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleAppleEvent(_:withReplyEvent:)),
      forEventClass: AEEventClass(kInternetEventClass),
      andEventID: AEEventID(kAEGetURL)
    )

    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      methodChannel = FlutterMethodChannel(
        name: "setsuna/protocol_integration",
        binaryMessenger: controller.engine.binaryMessenger
      )
      deliverPendingLaunchUrls()
    }
  }

  @objc private func handleAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
    guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
      return
    }
    if let channel = methodChannel {
      channel.invokeMethod("onLaunchUrl", arguments: url)
    } else {
      // The Flutter engine may not be up yet (launch at login, slow start).
      // Queue the URL and deliver it once the channel exists.
      pendingLaunchUrls.append(url)
    }
  }

  private func deliverPendingLaunchUrls() {
    guard let channel = methodChannel else {
      return
    }
    for url in pendingLaunchUrls {
      channel.invokeMethod("onLaunchUrl", arguments: url)
    }
    pendingLaunchUrls.removeAll()
  }
}
