import Cocoa
import Darwin
import FlutterMacOS

/// Identifies one process instance: a PID can be reused, but the executable
/// path and start time together cannot match a different process.
private struct EngineIdentity: Equatable {
  let executablePath: String
  let startSeconds: UInt64
  let startMicroseconds: UInt64
}

// PROC_PIDTBSDINFO from <sys/proc_info.h>; C macros are not imported into Swift.
private let procPidTbsdInfo: Int32 = 3

@main
class AppDelegate: FlutterAppDelegate {
  private var pendingLaunchUrls: [String] = []
  private var methodChannel: FlutterMethodChannel?
  private var dartIsReady = false
  private var managedEnginePid: pid_t = 0
  private var managedEngineIdentity: EngineIdentity?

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

  override func applicationWillFinishLaunching(_ notification: Notification) {
    // Flutter replaces the APP_NAME placeholder in the application menu here.
    super.applicationWillFinishLaunching(notification)

    // Install the URL handler before the app finishes launching: a cold start
    // from a browser sends the magnet/thunder event before any window exists.
    // The event is queued here and delivered once Dart calls `protocolReady`.
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleAppleEvent(_:withReplyEvent:)),
      forEventClass: AEEventClass(kInternetEventClass),
      andEventID: AEEventID(kAEGetURL)
    )
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)

    // `MainFlutterWindow.awakeFromNib` normally attaches the channel first.
    // Keep this fallback for launch paths where the window is created later.
    if let window = mainFlutterWindow ?? NSApp.windows.first(where: { $0 is MainFlutterWindow }) {
      attachProtocolChannel(for: window)
    }
  }

  @objc private func handleAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
    guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
      return
    }
    // Keep the URL queued until Dart installs its method-call handler. A
    // platform channel does not buffer more than one early message, so
    // forwarding before `protocolReady` can silently drop links.
    if dartIsReady, let channel = methodChannel {
      channel.invokeMethod("onLaunchUrl", arguments: url)
    } else if !pendingLaunchUrls.contains(url) {
      pendingLaunchUrls.append(url)
    }
  }

  /// Creates the protocol channel on the window's Flutter engine.
  ///
  /// The window calls this from `awakeFromNib`, which is early enough to
  /// answer Dart's `protocolReady` instead of failing with a missing plugin.
  func attachProtocolChannel(for window: NSWindow) {
    guard methodChannel == nil,
          let controller = window.contentViewController as? FlutterViewController else {
      return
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
    if dartIsReady {
      deliverPendingLaunchUrls()
    }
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
    guard let identity = engineIdentity(pid: pid) else {
      return false
    }
    managedEnginePid = pid
    managedEngineIdentity = identity
    return true
  }

  private func stopManagedEngine() {
    let pid = managedEnginePid
    guard pid > 0, let expected = managedEngineIdentity else {
      return
    }
    managedEnginePid = 0
    managedEngineIdentity = nil
    // Guard against a recycled PID: require both the executable path and the
    // start time recorded when the engine was attached.
    guard engineIdentity(pid: pid) == expected else {
      return
    }
    _ = kill(pid, SIGTERM)
  }

  private func engineIdentity(pid: pid_t) -> EngineIdentity? {
    guard let path = processPath(pid: pid) else {
      return nil
    }
    var info = proc_bsdinfo()
    let size = MemoryLayout<proc_bsdinfo>.size
    let result = proc_pidinfo(pid, procPidTbsdInfo, 0, &info, Int32(size))
    guard result == Int32(size) else {
      return nil
    }
    return EngineIdentity(
      executablePath: path,
      startSeconds: info.pbi_start_tvsec,
      startMicroseconds: info.pbi_start_tvusec
    )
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
