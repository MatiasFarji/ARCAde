import Cocoa
import Security

private let bundleID = "com.example.arcade"
private let uninstallerID = "com.mattkingst.arcade.uninstall"
private let vaultService = "com.mattkingst.arcade.keychain"
private let legacyService = "flutter_secure_storage_service"
private let spanish = Locale.preferredLanguages.first?.hasPrefix("es") == true

private func tr(_ es: String, _ en: String) -> String { spanish ? es : en }

private func keychainQuery(_ service: String) -> [CFString: Any] {
  [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: service,
    kSecUseDataProtectionKeychain: false,
  ]
}

private func deleteKeychainItem(service: String, account: String) throws {
  var query = keychainQuery(service)
  query[kSecAttrAccount] = account
  query[kSecReturnRef] = true
  var reference: CFTypeRef?
  let lookup = SecItemCopyMatching(query as CFDictionary, &reference)
  if lookup == errSecItemNotFound { return }
  guard lookup == errSecSuccess else {
    throw keychainError(lookup, action: tr("Buscar la entrada", "Find the item"))
  }
  guard let reference, CFGetTypeID(reference) == SecKeychainItemGetTypeID() else {
    throw keychainError(errSecInvalidItemRef, action: tr("Buscar la entrada", "Find the item"))
  }

  // These are file-based login-keychain items. Delete the exact reference
  // without asking SecItemDelete to edit access rules for the caller.
  let status = SecKeychainItemDelete(reference as! SecKeychainItem)
  guard status == errSecSuccess || status == errSecItemNotFound else {
    throw keychainError(status, action: tr("Eliminar la entrada", "Delete the item"))
  }
}

private func keychainError(_ status: OSStatus, action: String) -> NSError {
  let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus"
  return NSError(
    domain: NSOSStatusErrorDomain, code: Int(status),
    userInfo: [NSLocalizedDescriptionKey: "\(action): \(message) (\(status))"]
  )
}

private func clearKeychain() throws {
  var query = keychainQuery(legacyService)
  query[kSecReturnAttributes] = true
  query[kSecMatchLimit] = kSecMatchLimitAll
  var entries: CFTypeRef?
  let status = SecItemCopyMatching(query as CFDictionary, &entries)
  if status == errSecSuccess {
    for entry in entries as? [[String: Any]] ?? [] {
      if let account = entry[kSecAttrAccount as String] as? String,
        account.hasPrefix("arcade.") {
        try deleteKeychainItem(service: legacyService, account: account)
      }
    }
  } else if status != errSecItemNotFound {
    throw keychainError(status, action: tr("Listar las entradas anteriores",
                                           "List the previous Keychain items"))
  }
  try deleteKeychainItem(service: vaultService, account: "ARCAde")
}

private func alert(_ title: String, _ message: String, style: NSAlert.Style = .informational) {
  let dialog = NSAlert()
  dialog.alertStyle = style
  dialog.messageText = title
  dialog.informativeText = message
  dialog.runModal()
}

private func uninstall() {
  // Use the containing app, so the sandboxed launcher needs no arguments.
  let parent = Bundle.main.bundleURL
    .deletingLastPathComponent() // Helpers
    .deletingLastPathComponent() // Contents
    .deletingLastPathComponent() // ARCAde.app
    .standardizedFileURL.resolvingSymlinksInPath()
  guard Bundle(url: parent)?.bundleIdentifier == bundleID,
        (try? parent.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == false else {
    alert(
      tr("Abrí ARCAde desde Aplicaciones", "Open ARCAde from Applications"),
      tr("La desinstalación requiere una copia instalada en un volumen editable.",
         "Uninstalling requires a copy installed on a writable volume.")
    )
    return
  }

  let dialog = NSAlert()
  dialog.alertStyle = .warning
  dialog.messageText = tr("¿Desinstalar ARCAde?", "Uninstall ARCAde?")
  dialog.informativeText = tr(
    "Se eliminarán los datos locales de esta cuenta de macOS, incluidos borradores sin sincronizar y credenciales del llavero. Tus archivos de Google Drive y respaldos exportados se conservarán.",
    "Local data for this macOS account will be deleted, including unsynced drafts and Keychain credentials. Your Google Drive files and exported backups will be kept."
  )
  dialog.addButton(withTitle: tr("Cancelar", "Cancel"))
  dialog.addButton(withTitle: tr("Desinstalar", "Uninstall"))
  guard dialog.runModal() == .alertSecondButtonReturn else { return }

  let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
  for instance in running where
    instance.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path == parent.path {
    instance.terminate()
  }
  let deadline = Date().addingTimeInterval(10)
  while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
  }
  guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
    alert(
      tr("ARCAde está abierto", "ARCAde is open"),
      tr("Cerrá las otras copias de ARCAde y volvé a intentar.",
         "Quit the other copies of ARCAde and try again.")
    )
    return
  }

  let files = FileManager.default
  let home = files.homeDirectoryForCurrentUser
  let library = home.appendingPathComponent("Library", isDirectory: true)
  do {
    try clearKeychain()
    for relativePath in [
      "Containers/\(bundleID)",
      "Application Support/\(bundleID)",
      "Caches/\(bundleID)",
      "Preferences/\(bundleID).plist",
      "Saved Application State/\(bundleID).savedState",
    ] {
      do {
        try files.removeItem(at: library.appendingPathComponent(relativePath))
      } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
        [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
        continue
      }
    }

    let previousHelper = parent.deletingLastPathComponent()
      .appendingPathComponent("Desinstalar ARCAde.app", isDirectory: true)
    if Bundle(url: previousHelper)?.bundleIdentifier == uninstallerID {
      try files.trashItem(at: previousHelper, resultingItemURL: nil)
    }
    try files.trashItem(at: parent, resultingItemURL: nil)
    alert(
      tr("ARCAde desinstalado", "ARCAde uninstalled"),
      tr("Los datos locales se eliminaron y ARCAde se movió a la Papelera.",
         "Local data was deleted and ARCAde was moved to the Trash.")
    )
  } catch {
    alert(
      tr("Desinstalación incompleta", "Uninstall incomplete"),
      error.localizedDescription,
      style: .critical
    )
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
uninstall()
