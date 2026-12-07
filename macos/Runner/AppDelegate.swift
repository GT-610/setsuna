import Cocoa
import Darwin
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var pendingLaunchUrls: [String] = []
  private var methodChannel: FlutterMethodChannel?
  private var dartIsReady = false
  private var managedEnginePid: pid_t = 0
  private var managedEnginePath = ""

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// AppKit terminates the process without giving Dart a chance to finish
  /// asynchronous work, so Cmd+Q (and AppleScript/`osascript quit`) used to
  /// leave the bundled aria2 process running. Stop it synchronously here; the
  /// Dart quit path remains responsible for persisting the session when the
  /// user quits from the tray.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    stopManagedEngine()
    return .terminateNow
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

  // MARK: - Built-in engine lifecycle

  func attachEngine(pid: pid_t) -> Bool {
    guard let path = processPath(pid: pid) else {
      return false
    }
    managedEnginePid = pid
    managedEnginePath = path
    return true
  }

  private func stopManagedEngine() {
    let pid = managedEnginePid
    guard pid > 0 else {
      return
    }
    let expectedPath = managedEnginePath
    managedEnginePid = 0
    managedEnginePath = ""
    // Guard against a recycled PID: only signal the process if it still runs
    // the executable recorded when the engine was started.
    guard processPath(pid: pid) == expectedPath else {
      return
    }
    _ = kill(pid, SIGTERM)
  }

  private func processPath(pid: pid_t) -> String? {
    // PROC_PIDPATHINFO_MAXSIZE is a C macro and is not imported into Swift;
    // it is defined as 4 * MAXPATHLEN in libproc.h.
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else {
      return nil
    }
    return String(cString: buffer)
  }
}
