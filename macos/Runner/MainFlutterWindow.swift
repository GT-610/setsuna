import Cocoa
import FlutterMacOS
import IOKit.pwr_mgt

class MainFlutterWindow: NSWindow {
  private var powerAssertion: IOPMAssertionID = 0
  private var dockProgressIndicator: NSProgressIndicator?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    FlutterMethodChannel(
      name: "setsuna/power_management",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { [weak self] call, result in
      guard call.method == "setPreventSleep" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
            let enabled = arguments["enabled"] as? Bool else {
        result(
          FlutterError(
            code: "invalid_arguments",
            message: "Expected an enabled boolean.",
            details: nil
          )
        )
        return
      }
      guard let self else {
        result(
          FlutterError(
            code: "window_unavailable",
            message: "The application window is unavailable.",
            details: nil
          )
        )
        return
      }
      self.setPreventSleep(enabled, result: result)
    }

    FlutterMethodChannel(
      name: "setsuna/desktop_progress",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { [weak self] call, result in
      guard call.method == "setProgress" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
            let progressValue = arguments["progress"] as? NSNumber else {
        result(
          FlutterError(
            code: "invalid_arguments",
            message: "Expected a progress number.",
            details: nil
          )
        )
        return
      }
      guard let self else {
        result(
          FlutterError(
            code: "window_unavailable",
            message: "The application window is unavailable.",
            details: nil
          )
        )
        return
      }
      self.setDesktopProgress(progressValue.doubleValue)
      result(nil)
    }

    FlutterMethodChannel(
      name: "setsuna/credential_store",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      guard let arguments = call.arguments as? [String: Any],
            let key = arguments["key"] as? String,
            !key.isEmpty else {
        result(
          FlutterError(
            code: "invalid_arguments",
            message: "Expected a non-empty key.",
            details: nil
          )
        )
        return
      }
      guard call.method == "read" || call.method == "write" || call.method == "delete" else {
        result(FlutterMethodNotImplemented)
        return
      }
      var value: String?
      if call.method == "write" {
        guard let argument = arguments["value"] as? String else {
          result(
            FlutterError(
              code: "invalid_arguments",
              message: "Expected a string value.",
              details: nil
            )
          )
          return
        }
        value = argument
      }

      // Keychain Services can block its calling thread while it waits for the
      // login keychain to unlock. Run the work on a serial queue so the
      // window keeps processing events, and keep read/write/delete ordered.
      Self.credentialQueue.async {
        do {
          switch call.method {
          case "read":
            let stored = try Self.readCredential(key: key)
            DispatchQueue.main.async { result(stored) }
          case "write":
            try Self.writeCredential(key: key, value: value ?? "")
            DispatchQueue.main.async { result(nil) }
          default:
            try Self.deleteCredential(key: key)
            DispatchQueue.main.async { result(nil) }
          }
        } catch {
          let message = "\(error)"
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "keychain_error",
                message: message,
                details: nil
              )
            )
          }
        }
      }
    }

    FlutterMethodChannel(
      name: "setsuna/process_lifecycle",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      guard call.method == "attachProcess" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
            let pidNumber = arguments["pid"] as? NSNumber,
            pidNumber.int32Value > 0 else {
        result(
          FlutterError(
            code: "invalid_arguments",
            message: "Expected a positive process id.",
            details: nil
          )
        )
        return
      }
      guard let appDelegate = NSApp.delegate as? AppDelegate else {
        result(
          FlutterError(
            code: "app_unavailable",
            message: "The application delegate is unavailable.",
            details: nil
          )
        )
        return
      }
      result(appDelegate.attachEngine(pid: pid_t(pidNumber.int32Value)))
    }

    FlutterMethodChannel(
      name: "launch_at_startup",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      switch call.method {
      case "launchAtStartupIsEnabled":
        do {
          try LoginItem.removeStaleRegistration()
          result(LoginItem.isEnabled)
        } catch {
          result(
            FlutterError(
              code: "login_item_cleanup_failed",
              message: "\(error)",
              details: nil
            )
          )
        }
      case "launchAtStartupSetEnabled":
        guard let arguments = call.arguments as? [String: Any],
              let enabled = arguments["setEnabledValue"] as? Bool else {
          result(
            FlutterError(
              code: "invalid_arguments",
              message: "Expected a setEnabledValue boolean.",
              details: nil
            )
          )
          return
        }
        do {
          try LoginItem.setEnabled(enabled)
          result(nil)
        } catch {
          result(
            FlutterError(
              code: "login_item_failed",
              message: "\(error)",
              details: nil
            )
          )
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    (NSApp.delegate as? AppDelegate)?.attachProtocolChannel(for: self)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  private func setPreventSleep(_ enabled: Bool, result: FlutterResult) {
    if enabled && powerAssertion == 0 {
      let status = IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "Active downloads in Setsuna" as CFString,
        &powerAssertion
      )
      if status != kIOReturnSuccess {
        powerAssertion = 0
        result(
          FlutterError(
            code: "power_request_failed",
            message: "Failed to create a macOS power assertion.",
            details: status
          )
        )
        return
      }
    } else if !enabled && powerAssertion != 0 {
      IOPMAssertionRelease(powerAssertion)
      powerAssertion = 0
    }
    result(nil)
  }

  private func setDesktopProgress(_ progress: Double) {
    let dockTile = NSApp.dockTile
    if progress < 0 {
      dockProgressIndicator?.isHidden = true
      dockProgressIndicator?.stopAnimation(nil)
      dockTile.display()
      return
    }

    let indicator: NSProgressIndicator
    if let existingIndicator = dockProgressIndicator {
      indicator = existingIndicator
    } else {
      let imageView = NSImageView()
      imageView.image = NSApp.applicationIconImage
      dockTile.contentView = imageView
      indicator = NSProgressIndicator(
        frame: NSRect(x: 0, y: 0, width: dockTile.size.width, height: 15)
      )
      indicator.style = .bar
      indicator.minValue = 0
      indicator.maxValue = 1
      imageView.addSubview(indicator)
      dockProgressIndicator = indicator
    }

    indicator.isHidden = false
    if progress > 1 {
      indicator.isIndeterminate = true
      indicator.startAnimation(nil)
    } else {
      indicator.stopAnimation(nil)
      indicator.isIndeterminate = false
      indicator.doubleValue = min(max(progress, 0), 1)
    }
    dockTile.display()
  }

  deinit {
    if powerAssertion != 0 {
      IOPMAssertionRelease(powerAssertion)
    }
  }

  // MARK: - Legacy keychain credentials

  private static let credentialService = "com.gt610.setsuna.credentials"
  private static let credentialQueue = DispatchQueue(
    label: "com.gt610.setsuna.keychain",
    qos: .userInitiated
  )

  private static func credentialQuery(key: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: credentialService,
      kSecAttrAccount: key,
    ]
  }

  private static func readCredential(key: String) throws -> String? {
    var query = credentialQuery(key: key)
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess, let data = item as? Data else {
      throw NSError(
        domain: NSOSStatusErrorDomain,
        code: Int(status),
        userInfo: [NSLocalizedDescriptionKey: "Keychain read failed: \(status)"]
      )
    }
    return String(data: data, encoding: .utf8)
  }

  private static func writeCredential(key: String, value: String) throws {
    let data = Data(value.utf8)
    let updateStatus = SecItemUpdate(
      credentialQuery(key: key) as CFDictionary,
      [kSecValueData: data] as CFDictionary
    )
    if updateStatus == errSecSuccess {
      return
    }
    guard updateStatus == errSecItemNotFound else {
      throw NSError(
        domain: NSOSStatusErrorDomain,
        code: Int(updateStatus),
        userInfo: [NSLocalizedDescriptionKey: "Keychain update failed: \(updateStatus)"]
      )
    }
    // First write for this key: add it without deleting anything.
    var attributes = credentialQuery(key: key)
    attributes[kSecValueData] = data
    attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw NSError(
        domain: NSOSStatusErrorDomain,
        code: Int(status),
        userInfo: [NSLocalizedDescriptionKey: "Keychain write failed: \(status)"]
      )
    }
  }

  private static func deleteCredential(key: String) throws {
    let status = SecItemDelete(credentialQuery(key: key) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw NSError(
        domain: NSOSStatusErrorDomain,
        code: Int(status),
        userInfo: [NSLocalizedDescriptionKey: "Keychain delete failed: \(status)"]
      )
    }
  }
}
