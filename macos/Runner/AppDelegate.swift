import Cocoa
import FlutterMacOS

/// macOS 沙盒授权持久化（Security-Scoped Bookmark）
///
/// 系统目录面板授予的访问权仅限当前进程，App 重启即失效；
/// 通过 bookmark 持久化授权：
/// - saveBookmark：授权有效期内（选择目录后）生成 bookmark 存 UserDefaults
/// - startAccessing：重启后 resolve bookmark 并恢复访问权
@main
class AppDelegate: FlutterAppDelegate {
  private var accessingURLs: [URL] = []
  private var fileChannel: FlutterMethodChannel?
  private var pendingFiles: [[String: String]] = []
  private var sharingPicker: NSSharingServicePicker?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      PageTextRecognition.register(with: controller.engine.binaryMessenger)
      ComicPDF.register(with: controller.engine.binaryMessenger)
      let channel = FlutterMethodChannel(
        name: "comic_reader/scoped_bookmark",
        binaryMessenger: controller.engine.binaryMessenger)
      channel.setMethodCallHandler { [weak self] (call, result) in
        self?.handle(call: call, result: result)
      }
      let files = FlutterMethodChannel(name: "comic_reader/files", binaryMessenger: controller.engine.binaryMessenger)
      fileChannel = files
      files.setMethodCallHandler { [weak self] call, result in
        self?.handleFiles(call: call, result: result)
      }
    }
    super.applicationDidFinishLaunching(notification)
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    receiveFiles(urls)
  }

  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    receiveFiles(filenames.map { URL(fileURLWithPath: $0) })
    sender.reply(toOpenOrPrint: .success)
  }

  private func receiveFiles(_ urls: [URL]) {
    // Acquire security scopes while the open-document authorization is current.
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
            do { try FileManager.default.copyItem(at: source, to: destination) }
            catch { copyError = error }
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
    case "pickDirectory":
      pickDirectories(
        title: args["title"] as? String,
        initialDirectory: args["initialDirectory"] as? String,
        allowMultiple: false
      ) { result($0.first) }
    case "pickImportDirectories":
      pickDirectories(title: args["title"] as? String, allowMultiple: true) { result($0) }
    case "renameManagedDirectory":
      renameManagedDirectory(
        source: args["source"] as? String,
        destination: args["destination"] as? String,
        result: result
      )
    case "takePendingFiles": result(pendingFiles)
    case "complete":
      if let id = args["id"] as? String, let index = pendingFiles.firstIndex(where: { $0["id"] == id }) {
        let file = pendingFiles.remove(at: index)
        if let path = file["path"], !path.isEmpty {
          try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).deletingLastPathComponent())
        }
      }
      result(nil)
    case "openSourceFolder":
      var directory: ObjCBool = false
      guard let path = args["path"] as? String, (path as NSString).isAbsolutePath,
            FileManager.default.fileExists(atPath: path, isDirectory: &directory) else {
        result(false); return
      }
      if directory.boolValue {
        result(NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)))
      } else {
        result(NSWorkspace.shared.selectFile(path,
          inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent))
      }
    case "shareFile":
      guard let path = args["path"] as? String, FileManager.default.fileExists(atPath: path),
            let view = mainFlutterWindow?.contentView else {
        result(FlutterError(code: "SHARE", message: "分享文件或窗口不可用", details: nil)); return
      }
      let picker = NSSharingServicePicker(items: [URL(fileURLWithPath: path)])
      sharingPicker = picker
      picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1), of: view, preferredEdge: .minY)
      result(true)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func renameManagedDirectory(
    source: String?, destination: String?, result: FlutterResult
  ) {
    guard let source = source, let destination = destination,
          (source as NSString).isAbsolutePath, (destination as NSString).isAbsolutePath,
          !source.contains("\0"), !destination.contains("\0") else {
      result(FlutterError(code: "rename_failed", message: "书库目录路径无效", details: nil))
      return
    }
    let oldURL = URL(fileURLWithPath: source, isDirectory: true).standardizedFileURL
    let newURL = URL(fileURLWithPath: destination, isDirectory: true).standardizedFileURL
    guard oldURL.deletingLastPathComponent().path == newURL.deletingLastPathComponent().path
    else {
      result(FlutterError(code: "rename_failed", message: "书库目录必须在原父目录下改名", details: nil))
      return
    }
    func fail(_ errorNumber: Int32) {
      let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errorNumber))
      result(FlutterError(code: "rename_failed", message: error.localizedDescription, details: Int(errorNumber)))
    }
    var info = stat()
    guard lstat(oldURL.path, &info) == 0 else { fail(errno); return }
    guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { fail(ENOTDIR); return }
    // RENAME_EXCL fails atomically if any entry, including an empty folder or
    // a symlink, has already claimed the destination name.
    guard renamex_np(oldURL.path, newURL.path, UInt32(RENAME_EXCL)) == 0 else {
      fail(errno)
      return
    }
    result(nil)
  }

  private func pickDirectories(
    title: String?, initialDirectory: String? = nil, allowMultiple: Bool,
    onComplete: @escaping ([String]) -> Void
  ) {
    guard let window = mainFlutterWindow else { onComplete([]); return }
    let panel = NSOpenPanel()
    panel.title = title ?? "选择文件夹"
    if let path = initialDirectory, (path as NSString).isAbsolutePath {
      panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true)
    }
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = allowMultiple
    panel.canCreateDirectories = true
    panel.beginSheetModal(for: window) { response in
      onComplete(response == .OK ? panel.urls.map(\.path) : [])
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String else {
      result(FlutterError(code: "bad_args", message: "missing path", details: nil))
      return
    }
    switch call.method {
    case "saveBookmark":
      result(saveBookmark(path: path))
    case "startAccessing":
      result(startAccessing(path: path))
    case "removeBookmark":
      UserDefaults.standard.removeObject(forKey: bookmarkKey(path))
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func bookmarkKey(_ path: String) -> String {
    return "scoped_bookmark:" + path
  }

  /// 在授权有效期内为路径生成 bookmark（选择目录后立即调用）
  private func saveBookmark(path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    do {
      let data = try url.bookmarkData(
        options: [.withSecurityScope],
        includingResourceValuesForKeys: nil,
        relativeTo: nil)
      UserDefaults.standard.set(data, forKey: bookmarkKey(path))
      return true
    } catch {
      NSLog("[ComicReader] saveBookmark failed for \(path): \(error)")
      return false
    }
  }

  /// resolve bookmark 并恢复访问权（App 启动时对全部根目录调用）
  private func startAccessing(path: String) -> Bool {
    let key = bookmarkKey(path)
    guard let data = UserDefaults.standard.data(forKey: key) else {
      NSLog("[ComicReader] no saved bookmark for \(path)")
      return false
    }
    var stale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [.withSecurityScope],
        relativeTo: nil,
        bookmarkDataIsStale: &stale)
      if stale {
        // bookmark 过期：趁授权窗口刷新
        if let refreshed = try? url.bookmarkData(options: [.withSecurityScope]) {
          UserDefaults.standard.set(refreshed, forKey: key)
        }
      }
      if accessingURLs.contains(url) { return true }
      if url.startAccessingSecurityScopedResource() {
        accessingURLs.append(url)
        return true
      }
      NSLog("[ComicReader] startAccessingSecurityScopedResource denied for \(path)")
      return false
    } catch {
      NSLog("[ComicReader] resolve bookmark failed for \(path): \(error)")
      return false
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    for url in accessingURLs {
      url.stopAccessingSecurityScopedResource()
    }
    accessingURLs.removeAll()
  }
}
