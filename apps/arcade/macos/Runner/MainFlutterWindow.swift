import AuthenticationServices
import Cocoa
import FlutterMacOS
import PDFKit

class MainFlutterWindow: NSWindow, ASWebAuthenticationPresentationContextProviding {
  private var pdfWindow: NSWindow?
  private var oauthSession: (
    id: UUID, session: ASWebAuthenticationSession, reply: FlutterResult
  )?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
       let icon = NSImage(contentsOf: iconURL) {
      NSApp.applicationIconImage = icon
    }

    let cryptoChannel = FlutterMethodChannel(
      name: "arcade/macos_crypto",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    cryptoChannel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_arguments", message: nil, details: nil))
        return
      }
      let method = call.method
      DispatchQueue.global(qos: .userInitiated).async {
        let response: Any?
        do {
          response = try MainFlutterWindow.arcaCrypto(method, args)
        } catch {
          switch method {
          case "validate": response = nil
          case "matches": response = false
          default:
            response = FlutterError(code: "arca_crypto_failed", message: nil, details: nil)
          }
        }
        DispatchQueue.main.async { result(response) }
      }
    }

    let windowChannel = FlutterMethodChannel(
      name: "arcade/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "startUpdate" {
        let helper = Bundle.main.bundleURL.appendingPathComponent(
          "Contents/Helpers/Actualizar ARCAde.app", isDirectory: true
        )
        guard let args = call.arguments as? [String: String],
              let version = args["version"], let asset = args["asset"],
              Bundle(url: helper)?.bundleIdentifier == "com.mattkingst.arcade.update" else {
          result(false)
          return
        }
        let files = FileManager.default
        let request: URL
        do {
          let caches = try files.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
          )
          let directory = caches.appendingPathComponent("com.example.arcade.update-requests", isDirectory: true)
          try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
          let document = directory.appendingPathComponent(UUID().uuidString + ".arcade-update-request")
          let bundlePath = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
          let data = try JSONEncoder().encode(["version": version, "asset": asset, "bundlePath": bundlePath])
          try data.write(to: document, options: .withoutOverwriting)
          do {
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: document.path)
          } catch {
            try? files.removeItem(at: document)
            throw error
          }
          request = document
        } catch {
          result(false)
          return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        // Launch Services delivers the document to the helper even from App Sandbox.
        NSWorkspace.shared.open([request], withApplicationAt: helper, configuration: configuration) { app, error in
          DispatchQueue.main.async {
            guard let app, error == nil else {
              try? files.removeItem(at: request)
              result(false)
              return
            }
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { timer in
              guard app.isTerminated else { return }
              timer.invalidate()
              try? files.removeItem(at: request)
              result(true)
            }
          }
        }
        return
      }
      if call.method == "showPDF" {
        guard let self = self,
              let bytes = call.arguments as? FlutterStandardTypedData,
              let document = PDFDocument(data: bytes.data) else {
          result(FlutterError(code: "invalid_pdf", message: nil, details: nil))
          return
        }
        let viewer = PDFView()
        viewer.document = document
        viewer.autoScales = true
        let window = self.pdfWindow ?? NSWindow(
          contentRect: NSRect(x: 0, y: 0, width: 760, height: 840),
          styleMask: [.titled, .closable, .resizable, .miniaturizable],
          backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Comprobante · ARCAde"
        window.contentView = viewer
        self.pdfWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        result(nil)
        return
      }
      if call.method == "startOAuth" {
        guard let self = self else {
          result("unavailable")
          return
        }
        self.startOAuth(call.arguments, result: result)
        return
      }
      if call.method == "cancelOAuth" {
        let pending = self?.oauthSession
        self?.oauthSession = nil
        pending?.session.cancel()
        pending?.reply("cancelled")
        result(nil)
        return
      }
      guard call.method == "activate" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = true
      configuration.createsNewApplicationInstance = false
      configuration.addsToRecentItems = false
      NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) {
        _, error in
        DispatchQueue.main.async {
          if error != nil {
            result(FlutterError(code: "activation_failed", message: nil, details: nil))
            return
          }
          self?.deminiaturize(nil)
          self?.makeKeyAndOrderFront(nil)
          result(nil)
        }
      }
    }

    super.awakeFromNib()
  }

  private static func arcaCrypto(_ method: String, _ args: [String: Any]) throws -> Any? {
    func string(_ name: String) throws -> String {
      guard let value = args[name] as? String else { throw ArcaCms.Failure.format }
      return value
    }
    switch method {
    case "generate":
      return try ArcaCms.generate(cuit: string("cuit"), passphrase: string("passphrase"))
    case "matches":
      return try ArcaCms.matches(csr: string("csr"), pem: string("pem"))
    case "validate":
      let status = try ArcaCms.validate(
        key: string("key"), csr: string("csr"), pem: string("pem"), authority: string("authority"),
        expectedCuit: args["cuit"] as? String, passphrase: string("passphrase")
      )
      return ["cuit": status.cuit, "expires": status.expires]
    case "sign":
      guard let content = args["content"] as? FlutterStandardTypedData else {
        throw ArcaCms.Failure.format
      }
      let cms = try ArcaCms.sign(
        key: string("key"), certificate: string("pem"), passphrase: string("passphrase"),
        content: content.data
      )
      return FlutterStandardTypedData(bytes: cms)
    default:
      return FlutterMethodNotImplemented
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    return self
  }

  private func startOAuth(_ arguments: Any?, result: @escaping FlutterResult) {
    guard oauthSession == nil,
          let options = arguments as? [String: String],
          let address = options["url"],
          let url = URL(string: address),
          let scheme = options["callbackScheme"] else {
      result("unavailable")
      return
    }

    let id = UUID()
    let completion: ASWebAuthenticationSession.CompletionHandler = { [weak self] callback, _ in
      DispatchQueue.main.async {
        guard self?.oauthSession?.id == id else { return }
        self?.oauthSession = nil
        result(callback?.scheme == scheme && callback?.host == "finished"
          ? "completed" : "cancelled")
      }
    }
    let session: ASWebAuthenticationSession
    if #available(macOS 14.4, *) {
      session = ASWebAuthenticationSession(
        url: url, callback: .customScheme(scheme), completionHandler: completion)
    } else {
      session = ASWebAuthenticationSession(
        url: url, callbackURLScheme: scheme, completionHandler: completion)
    }
    session.presentationContextProvider = self
    oauthSession = (id, session, result)
    if !session.start() {
      oauthSession = nil
      result("unavailable")
    }
  }
}
