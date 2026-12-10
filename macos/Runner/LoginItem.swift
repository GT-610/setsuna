import Foundation

/// Builds and validates the LaunchAgent that makes Setsuna a login item.
///
/// `launch_at_startup` ships no macOS implementation: its docs expect the app
/// to add the LaunchAtLogin Swift package and call it from
/// `MainFlutterWindow`. That is why the settings toggle used to fail with
/// `MissingPluginException`. A user LaunchAgent is used instead because it
/// works for ad-hoc signed builds and does not need an Xcode package.
///
/// The plist path and bundle path are parameters so the write/remove logic can
/// be tested in a temporary directory without touching the real login items.
enum LoginItem {
  static let label = "com.gt610.setsuna.loginitem"

  static var currentBundlePath: String {
    Bundle.main.bundlePath
  }

  static var defaultAgentURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/LaunchAgents")
      .appendingPathComponent("\(label).plist")
  }

  static func agentURL(homeDirectory: URL) -> URL {
    homeDirectory
      .appendingPathComponent("Library/LaunchAgents")
      .appendingPathComponent("\(label).plist")
  }

  static func makePlist(bundlePath: String) -> [String: Any] {
    [
      "Label": label,
      "ProgramArguments": ["/usr/bin/open", "-a", bundlePath],
      "RunAtLoad": true,
    ]
  }

  static var isEnabled: Bool {
    isEnabled(agentURL: defaultAgentURL, bundlePath: currentBundlePath)
  }

  static func isEnabled(agentURL: URL, bundlePath: String) -> Bool {
    guard let plist = readPlist(at: agentURL),
          let arguments = plist["ProgramArguments"] as? [String] else {
      return false
    }
    // A plist left behind by an older location still points at the previous
    // bundle path. Treat it as disabled so the next enable rewrites the path.
    return arguments.last == bundlePath
  }

  private static func readPlist(at url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url),
          let propertyList = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
          ),
          let plist = propertyList as? [String: Any] else {
      return nil
    }
    return plist
  }

  /// Drops a registration that points at a different bundle path. This is
  /// called before reporting status so a moved app can recover even when the
  /// user is turning the setting off.
  ///
  /// Only a readable plist with a confirmed different path is removed. A read
  /// failure cannot prove the registration is stale, so the file is preserved.
  static func removeStaleRegistration() throws {
    try removeStaleRegistration(
      agentURL: defaultAgentURL,
      bundlePath: currentBundlePath
    )
  }

  static func removeStaleRegistration(
    agentURL: URL,
    bundlePath: String
  ) throws {
    guard FileManager.default.fileExists(atPath: agentURL.path) else {
      return
    }
    guard let plist = readPlist(at: agentURL),
          let arguments = plist["ProgramArguments"] as? [String],
          let registeredPath = arguments.last,
          registeredPath != bundlePath else {
      return
    }
    try FileManager.default.removeItem(at: agentURL)
  }

  static func setEnabled(_ enabled: Bool) throws {
    try setEnabled(
      enabled,
      agentURL: defaultAgentURL,
      bundlePath: currentBundlePath
    )
  }

  static func setEnabled(
    _ enabled: Bool,
    agentURL: URL,
    bundlePath: String
  ) throws {
    if enabled {
      let data = try PropertyListSerialization.data(
        fromPropertyList: makePlist(bundlePath: bundlePath),
        format: .xml,
        options: 0
      )
      try FileManager.default.createDirectory(
        at: agentURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try data.write(to: agentURL, options: .atomic)
      return
    }

    guard FileManager.default.fileExists(atPath: agentURL.path) else {
      return
    }
    try FileManager.default.removeItem(at: agentURL)
  }
}
