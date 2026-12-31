import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let syncBackground = SyncBackgroundController()
  private var fileChannel: FlutterMethodChannel?
  private var pendingFiles: [[String: String]] = []
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    syncBackground.registerTasks()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    syncBackground.connect(to: engineBridge.applicationRegistrar.messenger())
    PageTextRecognition.register(with: engineBridge.applicationRegistrar.messenger())
    ComicPDF.register(with: engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(name: "comic_reader/files", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    fileChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in self?.handleFiles(call: call, result: result) }
  }

  override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    receiveFiles([url]); return true
  }

  func receiveFiles(_ urls: [URL]) {
    let sources = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      var entries: [[String: String]] = []
      for (url, scoped) in sources {
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let id = UUID().uuidString
        var directory: URL?
        do {
          let suffixes = [".zip", ".cbz", ".tar", ".cbt", ".pdf", ".rar", ".cbr", ".7z", ".cb7",
                          ".epub", ".tgz", ".tbz", ".tbz2", ".txz", ".tar.gz", ".tar.bz2", ".tar.xz"]
          let name = url.lastPathComponent.lowercased()
          guard url.isFileURL, suffixes.contains(where: { name.hasSuffix($0) }) else {
            throw NSError(domain: "ComicReader", code: 1, userInfo: [NSLocalizedDescriptionKey: "请选择支持的漫画文件"])
          }
          let targetDir = FileManager.default.temporaryDirectory.appendingPathComponent("incoming-open/\(id)", isDirectory: true)
          directory = targetDir
          try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
          let destination = targetDir.appendingPathComponent(url.lastPathComponent)
          var coordinationError: NSError?
          var copyError: Error?
          NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { source in
            do { try FileManager.default.copyItem(at: source, to: destination) } catch { copyError = error }
          }
          if let error = coordinationError ?? copyError as NSError? { throw error }
          entries.append(["id": id, "path": destination.path, "originalPath": url.path])
        } catch {
          if let directory = directory { try? FileManager.default.removeItem(at: directory) }
          entries.append(["id": id, "path": "", "error": "系统文件无法导入：\(error.localizedDescription)"])
        }
      }
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.pendingFiles.append(contentsOf: entries)
        self.fileChannel?.invokeMethod("filesChanged", arguments: nil)
      }
    }
  }

  private func handleFiles(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "takePendingFiles": result(pendingFiles)
    case "complete":
      if let id = args["id"] as? String, let index = pendingFiles.firstIndex(where: { $0["id"] == id }) {
        let file = pendingFiles.remove(at: index)
        if let path = file["path"], !path.isEmpty {
          try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).deletingLastPathComponent())
        }
      }
      result(nil)
    case "shareFile":
      guard let path = args["path"] as? String, FileManager.default.fileExists(atPath: path),
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
            let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
        result(FlutterError(code: "SHARE", message: "分享文件或窗口不可用", details: nil)); return
      }
      var presenter = root
      while let presented = presenter.presentedViewController { presenter = presented }
      let sheet = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
      sheet.popoverPresentationController?.sourceView = presenter.view
      sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
      presenter.present(sheet, animated: true) { result(true) }
    default: result(FlutterMethodNotImplemented)
    }
  }
}
