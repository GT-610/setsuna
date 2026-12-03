import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var pendingLaunchUrls: [String] = []
  private var methodChannel: FlutterMethodChannel?
  private var dartIsReady = false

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

    _ = ensureProtocolChannel()
  }

  @objc private func handleAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
    guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
      return
    }
    // Keep the URL queued until Dart installs its method-call handler. A
    // platform channel does not buffer more than one early message, so
    // forwarding before `protocolReady` can silently drop links.
    if dartIsReady, let channel = ensureProtocolChannel() {
      channel.invokeMethod("onLaunchUrl", arguments: url)
    } else {
      pendingLaunchUrls.append(url)
    }
  }

  @discardableResult
  private func ensureProtocolChannel() -> FlutterMethodChannel? {
    if let methodChannel {
      return methodChannel
    }
    guard let controller = mainFlutterWindow?.contentViewController as? FlutterViewController else {
      return nil
    }
    let channel = FlutterMethodChannel(
      name: "setsuna/protocol_integration",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "app_unavailable", message: nil, details: nil))
        return
      }
      guard call.method == "protocolReady" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.dartIsReady = true
      self.deliverPendingLaunchUrls()
      result(nil)
    }
    methodChannel = channel
    return channel
  }

  private func deliverPendingLaunchUrls() {
    guard dartIsReady, let channel = methodChannel else {
      return
    }
    let urls = pendingLaunchUrls
    pendingLaunchUrls.removeAll()
    for url in urls {
      channel.invokeMethod("onLaunchUrl", arguments: url)
    }
  }
}