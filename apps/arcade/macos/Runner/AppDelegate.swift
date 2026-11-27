import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private let spanish = Locale.preferredLanguages.first?.hasPrefix("es") == true

  override func applicationWillFinishLaunching(_ notification: Notification) {
    super.applicationWillFinishLaunching(notification)
    guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
    let item = NSMenuItem(
      title: spanish ? "Desinstalar ARCAde…" : "Uninstall ARCAde…",
      action: #selector(openUninstaller(_:)),
      keyEquivalent: ""
    )
    item.target = self
    menu.insertItem(item, at: max(0, menu.numberOfItems - 1))
  }

  @objc private func openUninstaller(_ sender: Any?) {
    let helper = Bundle.main.bundleURL
      .appendingPathComponent("Contents/Helpers/Desinstalar ARCAde.app", isDirectory: true)
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    configuration.addsToRecentItems = false
    configuration.allowsRunningApplicationSubstitution = false
    NSWorkspace.shared.openApplication(at: helper, configuration: configuration) { [weak self] _, error in
      guard let error else { return }
      DispatchQueue.main.async {
        let alert = NSAlert(error: error)
        alert.messageText = self?.spanish == true
          ? "No se pudo abrir el desinstalador"
          : "Could not open the uninstaller"
        alert.runModal()
      }
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
