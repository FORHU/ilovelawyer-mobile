import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingExport: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "ilovelawyer/evidence_export",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
      guard let self, self.pendingExport == nil,
            let args = call.arguments as? [String: String], let path = args["path"],
            let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      else { result(FlutterError(code: "save_unavailable", message: "Files is unavailable.", details: nil)); return }
      let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let folder = source.deletingLastPathComponent()
      guard folder.deletingLastPathComponent().path == cache.resolvingSymlinksInPath().path,
            folder.lastPathComponent.hasPrefix("shared-evidence-"), source.lastPathComponent == args["name"],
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
      presenter.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    pendingExport?(!urls.isEmpty)
    pendingExport = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingExport?(false)
    pendingExport = nil
  }
}
