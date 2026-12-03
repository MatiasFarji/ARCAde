import Cocoa
import CryptoKit
import Darwin

private let bundleID = "com.example.arcade"
private let repository = "MatiasFarji/ARCAde"
private let files = FileManager.default
private let spanish = Locale.preferredLanguages.first?.hasPrefix("es") == true

private func tr(_ es: String, _ en: String) -> String { spanish ? es : en }

private struct UpdateError: LocalizedError {
  let message: String
  var errorDescription: String? { message }

  init(_ es: String, _ en: String) { message = tr(es, en) }
}

private struct GitHubRelease: Decodable {
  struct Asset: Decodable {
    let name: String
    let size: Int
    let digest: String?
  }

  let tag_name: String
  let draft: Bool
  let prerelease: Bool
  let assets: [Asset]
}

private func command(_ executable: String, _ arguments: [String]) throws -> String {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  process.standardOutput = output
  process.standardError = output
  try process.run()
  let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  process.waitUntilExit()
  guard process.terminationStatus == 0 else {
    throw UpdateError(
      "Falló una operación del instalador (\(process.terminationStatus)).",
      "An installer operation failed (\(process.terminationStatus))."
    )
  }
  return result
}

private func versionParts(_ version: String) -> [Int]? {
  guard version.range(of: #"^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$"#,
                      options: .regularExpression) != nil else { return nil }
  return version.split(separator: ".").compactMap { Int($0) }
}

private func fetchDiskImage(version: String, name: String) async throws -> URL {
  let config = URLSessionConfiguration.ephemeral
  config.timeoutIntervalForRequest = 30
  config.timeoutIntervalForResource = 600
  let session = URLSession(configuration: config)
  defer { session.finishTasksAndInvalidate() }

  let tag = "v\(version)"
  let metadata = URL(string: "https://api.github.com/repos/\(repository)/releases/tags/\(tag)")!
  let (data, response) = try await session.data(from: metadata)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else {
    throw UpdateError("No se pudo consultar la versión publicada.", "Could not look up the published release.")
  }
  let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
  guard release.tag_name == tag, !release.draft, !release.prerelease,
        let asset = release.assets.first(where: { $0.name == name }),
        asset.size > 0, let digest = asset.digest,
        digest.range(of: #"^sha256:[0-9a-f]{64}$"#, options: .regularExpression) != nil else {
    throw UpdateError("La versión no tiene una imagen verificable.", "The release has no verifiable disk image.")
  }

  let url = URL(string: "https://github.com/\(repository)/releases/download/\(tag)/\(name)")!
  let (temporary, downloadResponse) = try await session.download(from: url)
  guard (downloadResponse as? HTTPURLResponse)?.statusCode == 200 else {
    throw UpdateError("No se pudo descargar la actualización.", "Could not download the update.")
  }
  let downloaded = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".dmg")
  try files.moveItem(at: temporary, to: downloaded)
  do {
    let input = try FileHandle(forReadingFrom: downloaded)
    defer { try? input.close() }
    var sha256 = SHA256()
    var size = 0
    while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
      size += chunk.count
      sha256.update(data: chunk)
    }
    let actual = "sha256:" + sha256.finalize().map { String(format: "%02x", $0) }.joined()
    guard size == asset.size, actual == digest else {
      throw UpdateError("La imagen descargada no coincide con la publicada.", "The downloaded image does not match the published one.")
    }
    return downloaded
  } catch {
    try? files.removeItem(at: downloaded)
    throw error
  }
}

private func signingTeam(_ url: URL) throws -> String? {
  let details = try command("/usr/bin/codesign", ["--display", "--verbose=4", url.path])
  let key = "TeamIdentifier="
  guard let line = details.split(separator: "\n").first(where: { $0.hasPrefix(key) }) else {
    return nil
  }
  let team = String(line.dropFirst(key.count))
  return team == "not set" ? nil : team
}

private func swapBundles(_ installed: URL, _ staged: URL) throws {
  try installed.withUnsafeFileSystemRepresentation { current in
    try staged.withUnsafeFileSystemRepresentation { replacement in
      guard let current, let replacement else { throw POSIXError(.EINVAL) }
      guard renameatx_np(AT_FDCWD, current, AT_FDCWD, replacement, UInt32(RENAME_SWAP)) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      }
    }
  }
}

@MainActor
private func reopen(_ url: URL) async throws {
  let configuration = NSWorkspace.OpenConfiguration()
  configuration.activates = true
  configuration.createsNewApplicationInstance = false
  _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
}

private var installedBundleURL: URL {
  Bundle.main.bundleURL
    .deletingLastPathComponent() // Helpers
    .deletingLastPathComponent() // Contents
    .deletingLastPathComponent() // ARCAde.app
    .standardizedFileURL.resolvingSymlinksInPath()
}

@MainActor
private func install(version: String, name: String) async throws {
  let installed = installedBundleURL
  guard let bundle = Bundle(url: installed), bundle.bundleIdentifier == bundleID,
        let currentVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        let currentParts = versionParts(currentVersion),
        let requestedParts = versionParts(version),
        !requestedParts.lexicographicallyPrecedes(currentParts),
        ["universal", "arm64", "x64"].contains(where: { name == "ARCAde-\(version)-macos-\($0).dmg" }) else {
    throw UpdateError("No se pudo identificar una actualización para esta copia de ARCAde.",
                      "No update could be verified for this copy of ARCAde.")
  }
  guard files.isWritableFile(atPath: installed.deletingLastPathComponent().path) else {
    throw UpdateError("macOS no permite reemplazar ARCAde en su ubicación actual.",
                      "macOS does not allow ARCAde to be replaced in its current location.")
  }

  let disk = try await fetchDiskImage(version: version, name: name)
  defer { try? files.removeItem(at: disk) }
  let mount = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try files.createDirectory(at: mount, withIntermediateDirectories: false)
  var attached = false
  defer {
    if !attached || (try? command("/usr/bin/hdiutil", ["detach", mount.path])) != nil {
      try? files.removeItem(at: mount)
    }
  }

  _ = try command("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", mount.path, disk.path])
  attached = true
  let source = mount.appendingPathComponent("ARCAde.app", isDirectory: true)
  guard source.resolvingSymlinksInPath().path == source.standardizedFileURL.path,
        let candidate = Bundle(url: source), candidate.bundleIdentifier == bundleID,
        candidate.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else {
    throw UpdateError("La imagen no contiene la versión esperada de ARCAde.",
                      "The image does not contain the expected version of ARCAde.")
  }

  // The replacement directory is on the same volume so the final swap is atomic.
  let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                              appropriateFor: installed, create: true)
  var cleanStaging = true
  defer { if cleanStaging { try? files.removeItem(at: staging) } }
  let staged = staging.appendingPathComponent("ARCAde.app", isDirectory: true)
  _ = try command("/usr/bin/ditto", [source.path, staged.path])
  _ = try command("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
  if let team = try signingTeam(installed), try signingTeam(staged) != team {
    throw UpdateError("La firma de la actualización no corresponde a esta instalación.",
                      "The update signature does not match this installation.")
  }

  let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
    $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path == installed.path
  }
  for instance in running { instance.terminate() }
  let deadline = Date().addingTimeInterval(15)
  while running.contains(where: { !$0.isTerminated }) && Date() < deadline {
    try await Task.sleep(nanoseconds: 100_000_000)
  }
  guard running.allSatisfy(\.isTerminated) else {
    throw UpdateError("ARCAde sigue abierto y no se pudo reemplazar.", "ARCAde is still running and could not be replaced.")
  }

  do {
    try swapBundles(installed, staged)
  } catch {
    try? await reopen(installed)
    throw error
  }
  do {
    try await reopen(installed)
  } catch {
    cleanStaging = false
    try swapBundles(installed, staged)
    cleanStaging = true
    try? await reopen(installed)
    throw error
  }
}

private struct UpdateRequest: Decodable {
  let version: String
  let asset: String
  let bundlePath: String

  static func read(from url: URL) throws -> Self {
    let accessing = url.startAccessingSecurityScopedResource()
    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
    let home = files.homeDirectoryForCurrentUser
    let cacheDirectories = [
      home.appendingPathComponent("Library/Containers/\(bundleID)/Data/Library/Caches"),
      home.appendingPathComponent("Library/Caches"),
    ]
    let requestDirectories = cacheDirectories.map {
      $0.appendingPathComponent("\(bundleID).update-requests").resolvingSymlinksInPath().path
    }
    let request = url.resolvingSymlinksInPath()
    let invalid = UpdateError("No se pudo leer la solicitud de actualización de ARCAde.",
                              "Could not read the ARCAde update request.")
    guard url.isFileURL, request.pathExtension == "arcade-update-request",
          requestDirectories.contains(request.deletingLastPathComponent().path),
          UUID(uuidString: request.deletingPathExtension().lastPathComponent) != nil else {
      throw invalid
    }
    let attributes = try request.resourceValues(
      forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
    )
    guard attributes.isRegularFile == true, let size = attributes.fileSize, size > 0, size <= 4096,
          let timestamp = attributes.contentModificationDate, abs(timestamp.timeIntervalSinceNow) < 600 else {
      throw invalid
    }
    let payload = try JSONDecoder().decode(Self.self, from: Data(contentsOf: request))
    guard payload.bundlePath == installedBundleURL.path else { throw invalid }
    try? files.removeItem(at: request)
    return payload
  }
}

@MainActor
private final class UpdateReceiver: NSObject, NSApplicationDelegate {
  private var receivedRequest = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    // The open-document event can arrive before or after this callback.
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 10_000_000_000)
      guard !receivedRequest else { return }
      receivedRequest = true
      fail(UpdateError("No se recibió la solicitud de actualización de ARCAde.",
                       "No update request was received from ARCAde."))
    }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard !receivedRequest, urls.count == 1, let url = urls.first else { return }
    receivedRequest = true
    do {
      let request = try UpdateRequest.read(from: url)
      let progress = makeProgressPanel()
      Task { @MainActor in
        do {
          try await install(version: request.version, name: request.asset)
          application.terminate(nil)
        } catch {
          progress.orderOut(nil)
          fail(error)
        }
      }
    } catch {
      fail(error)
    }
  }

  private func makeProgressPanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 360, height: 84),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    panel.title = tr("Actualizando ARCAde…", "Updating ARCAde…")
    let indicator = NSProgressIndicator(frame: NSRect(x: 24, y: 32, width: 312, height: 20))
    indicator.isIndeterminate = true
    panel.contentView?.addSubview(indicator)
    indicator.startAnimation(nil)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    NSApplication.shared.activate(ignoringOtherApps: true)
    return panel
  }

  private func fail(_ error: Error) {
    let app = NSApplication.shared
    app.activate(ignoringOtherApps: true)
    let alert = NSAlert(error: error)
    alert.messageText = tr("No se pudo actualizar ARCAde", "Could not update ARCAde")
    alert.informativeText = error.localizedDescription
    alert.runModal()
    app.terminate(nil)
  }
}

@main
private enum UpdateApplication {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    let receiver = UpdateReceiver()
    app.setActivationPolicy(.accessory)
    app.delegate = receiver
    withExtendedLifetime(receiver) { app.run() }
  }
}
