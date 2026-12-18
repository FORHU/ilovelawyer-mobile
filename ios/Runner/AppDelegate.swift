import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingExport: FlutterResult?
  private var pendingExportId: String?
  private weak var exportPicker: UIDocumentPickerViewController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // A web page in the browser, such as the source an AI reply cites. Web addresses only.
    let browser = FlutterMethodChannel(name: "ilovelawyer/browser",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    browser.setMethodCallHandler { call, result in
      guard call.method == "open" else { result(FlutterMethodNotImplemented); return }
      guard let text = (call.arguments as? [String: Any])?["url"] as? String,
            let url = URL(string: text), url.scheme == "https" || url.scheme == "http"
      else { result(false); return }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    }
    // Where the phone is, for the first run's region: its time zone. iOS no longer tells apps
    // the mobile network's country, and this needs no permission.
    let region = FlutterMethodChannel(name: "ilovelawyer/region",
                                      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    region.setMethodCallHandler { call, result in
      guard call.method == "signals" else { result(FlutterMethodNotImplemented); return }
      result(["timeZone": TimeZone.current.identifier])
    }
    // The system share sheet for a line of text, such as a lawyer invite link.
    let share = FlutterMethodChannel(name: "ilovelawyer/share",
                                     binaryMessenger: engineBridge.applicationRegistrar.messenger())
    share.setMethodCallHandler { call, result in
      guard call.method == "text" else { result(FlutterMethodNotImplemented); return }
      guard let text = (call.arguments as? [String: Any])?["text"] as? String, !text.isEmpty,
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
            var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
      else { result(FlutterError(code: "share_unavailable", message: "Sharing is unavailable.", details: nil)); return }
      while let presented = presenter.presentedViewController { presenter = presented }
      let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
      if let popover = sheet.popoverPresentationController {
        // iPad shows the sheet as a popover, which needs somewhere to point.
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY,
                                    width: 0, height: 0)
        popover.permittedArrowDirections = []
      }
      presenter.present(sheet, animated: true)
      result(true)
    }
    let channel = FlutterMethodChannel(name: "ilovelawyer/evidence_export",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "cancel" {
        let id = (call.arguments as? [String: Any])?["id"] as? String
        if let self, let id, self.pendingExportId == id {
          let picker = self.exportPicker
          self.finishExport(false)
          picker?.dismiss(animated: true)
        }
        result(nil)
        return
      }
      guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
      guard let self, self.pendingExport == nil,
            let args = call.arguments as? [String: Any], let path = args["path"] as? String,
            let id = args["id"] as? String, let name = args["name"] as? String,
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      else { result(FlutterError(code: "save_unavailable", message: "Files is unavailable.", details: nil)); return }
      let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let folder = source.deletingLastPathComponent()
      guard folder.deletingLastPathComponent().path == cache.resolvingSymlinksInPath().path,
            folder.lastPathComponent.hasPrefix("shared-evidence-"), source.lastPathComponent == name,
            FileManager.default.fileExists(atPath: source.path),
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
            var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
      else { result(FlutterError(code: "save_unavailable", message: "Files is unavailable.", details: nil)); return }
      while let presented = presenter.presentedViewController { presenter = presented }
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        picker = UIDocumentPickerViewController(forExporting: [source], asCopy: true)
      } else {
        picker = UIDocumentPickerViewController(url: source, in: .exportToService)
      }
      picker.delegate = self
      self.pendingExport = result
      self.pendingExportId = id
      self.exportPicker = picker
      presenter.present(picker, animated: true)
    }
  }

  private func finishExport(_ saved: Bool) {
    let reply = pendingExport
    pendingExport = nil
    pendingExportId = nil
    exportPicker = nil
    reply?(saved)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if controller === exportPicker { finishExport(!urls.isEmpty) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === exportPicker { finishExport(false) }
  }
}
