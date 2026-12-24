import ActivityKit
import BackgroundTasks
import Flutter
import UIKit

private struct SyncUpdate {
  let title: String
  let detail: String
  let percent: Int?
  let transferredBytes: Int64
  let totalBytes: Int64
  let events: Int64
  let userInitiated: Bool

  init(_ values: [String: Any]) {
    title = values["title"] as? String ?? "漫画同步"
    detail = values["detail"] as? String ?? "正在同步"
    percent = (values["progress"] as? Int).map { min(100, max(0, $0)) }
    transferredBytes = values["transferredBytes"] as? Int64 ?? 0
    totalBytes = values["totalBytes"] as? Int64 ?? 0
    events = (values["receivedCount"] as? Int64 ?? 0) + (values["sentCount"] as? Int64 ?? 0)
    userInitiated = values["userInitiated"] as? Bool ?? false
  }
}

@MainActor
private protocol SyncLockScreen: AnyObject {
  func show(_ update: SyncUpdate)
  func dismiss()
}

@available(iOS 16.2, *)
@MainActor
private final class LiveSyncDisplay: SyncLockScreen {
  private var activity: Activity<SyncActivityAttributes>?

  init() {
    // A terminated Flutter session cannot continue an old local Live Activity.
    let abandoned = Activity<SyncActivityAttributes>.activities
    Task {
      for activity in abandoned { await activity.end(nil, dismissalPolicy: .immediate) }
    }
  }

  func show(_ update: SyncUpdate) {
    let state = SyncActivityAttributes.ContentState(
      title: update.title, detail: update.detail, percent: update.percent)
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(90))
    if let activity {
      Task { await activity.update(content) }
    } else if UIApplication.shared.applicationState != .background,
              ActivityAuthorizationInfo().areActivitiesEnabled {
      activity = try? Activity.request(
        attributes: SyncActivityAttributes(), content: content, pushType: nil)
    }
  }

  func dismiss() {
    guard let previous = activity else { return }
    activity = nil
    Task { await previous.end(nil, dismissalPolicy: .immediate) }
  }
}

@MainActor
final class SyncBackgroundController: NSObject {
  private var channel: FlutterMethodChannel?
  private var lastUpdate: SyncUpdate?
  private var lockScreen: SyncLockScreen?
  private var backgroundTime: UIBackgroundTaskIdentifier = .invalid
  private var expirationID: UUID?
  private var deadlineCheck: DispatchWorkItem?
  private let taskID = (Bundle.main.bundleIdentifier ?? "com.example.comicReader") + ".sync"
  private var registered = false
  private var attemptedLongTask = false
  private var awaitingLongTask = false
  private var systemTask: BGTask?

  func registerTasks() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(enteredBackground(_:)), name: UIApplication.didEnterBackgroundNotification,
      object: nil)
    if #available(iOS 16.2, *) { lockScreen = LiveSyncDisplay() }
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      registered = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: taskID, using: .main
      ) { [weak self] task in
        guard let self, self.expirationID == nil, self.awaitingLongTask, let latest = self.lastUpdate,
              let task = task as? BGContinuedProcessingTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self.awaitingLongTask = false
        self.systemTask = task
        task.expirationHandler = { [weak self, weak task] in
          DispatchQueue.main.async {
            guard let self, let task, self.systemTask === task else { return }
            self.requestPause(cleanupTime: 1)
          }
        }
        self.lockScreen?.dismiss()
        self.renderSystemTask(task, latest)
        self.releaseBackgroundTime()
      }
    }
    #endif
  }

  func connect(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "comic_reader/sync_background", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(false); return }
      let values = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "update":
        result(self.update(SyncUpdate(values)))
      case "stop":
        // The expiration reply follows the Dart checkpoint writes. A terminal
        // progress event may arrive while those writes are still in flight.
        if self.expirationID == nil {
          self.finish(success: values["phase"] as? String == "completed")
        }
        result(nil)
      case "requestNotificationPermission":
        if #available(iOS 16.2, *) {
          // Live Activities use the system's per-app Live Activities setting.
          result(ActivityAuthorizationInfo().areActivitiesEnabled)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func update(_ value: SyncUpdate) -> Bool {
    guard expirationID == nil else { return false }
    if systemTask == nil, backgroundTime == .invalid {
      backgroundTime = UIApplication.shared.beginBackgroundTask(withName: "漫画同步") { [weak self] in
        guard let self, self.backgroundTime != .invalid else { return }
        // UIKit requires returning the assertion inside this last-chance callback.
        self.requestPause(cleanupTime: 0)
      }
    }
    lastUpdate = value
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      if let task = systemTask as? BGContinuedProcessingTask {
        renderSystemTask(task, value)
        return true
      }
      if registered, value.userInitiated, !attemptedLongTask,
         UIApplication.shared.applicationState == .active {
        attemptedLongTask = true
        let request = BGContinuedProcessingTaskRequest(
          identifier: taskID, title: value.title, subtitle: value.detail)
        // Work already started on the Flutter side. Never enqueue a later job.
        request.strategy = .fail
        awaitingLongTask = true
        do {
          try BGTaskScheduler.shared.submit(request)
          lockScreen?.dismiss()
        } catch {
          awaitingLongTask = false
        }
      }
    }
    #endif
    guard backgroundTime != .invalid || awaitingLongTask else {
      finish(success: false)
      return false
    }
    if !awaitingLongTask { lockScreen?.show(value) }
    if deadlineCheck == nil { monitorBackgroundTime() }
    return true
  }

  #if compiler(>=6.2)
  @available(iOS 26.0, *)
  private func renderSystemTask(_ task: BGContinuedProcessingTask, _ value: SyncUpdate) {
    task.updateTitle(value.title, subtitle: value.detail)
    if value.totalBytes > 0 {
      task.progress.totalUnitCount = value.totalBytes
      task.progress.completedUnitCount = min(value.transferredBytes, value.totalBytes)
    } else if let percent = value.percent {
      task.progress.totalUnitCount = 100
      task.progress.completedUnitCount = Int64(percent)
    } else {
      // The metadata protocol reports processed records but no final count.
      task.progress.totalUnitCount = -1
      task.progress.completedUnitCount = value.events
    }
  }
  #endif

  @objc private func enteredBackground(_ notification: Notification) {
    monitorBackgroundTime()
  }

  private func monitorBackgroundTime() {
    deadlineCheck?.cancel()
    deadlineCheck = nil
    guard expirationID == nil, lastUpdate != nil, backgroundTime != .invalid,
          UIApplication.shared.applicationState == .background else { return }
    let remaining = UIApplication.shared.backgroundTimeRemaining
    if remaining <= 4 {
      requestPause(cleanupTime: min(3, max(0, remaining - 0.5)))
      return
    }
    // UIKit can revise this estimate. Check again as the deadline approaches.
    let check = DispatchWorkItem { [weak self] in self?.monitorBackgroundTime() }
    deadlineCheck = check
    DispatchQueue.main.asyncAfter(deadline: .now() + min(5, remaining - 4), execute: check)
  }

  private func requestPause(cleanupTime: TimeInterval) {
    guard lastUpdate != nil else { return }
    if expirationID == nil {
      let id = UUID()
      expirationID = id
      channel?.invokeMethod("expired", arguments: nil) { [weak self] _ in
        guard let self, self.expirationID == id else { return }
        self.finish(success: false)
      }
      if cleanupTime > 0 {
        DispatchQueue.main.asyncAfter(deadline: .now() + cleanupTime) { [weak self] in
          guard let self, self.expirationID == id else { return }
          self.finish(success: false)
        }
      }
    }
    if cleanupTime <= 0 { finish(success: false) }
  }

  private func finish(success: Bool) {
    expirationID = nil
    lastUpdate = nil
    if awaitingLongTask {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
    }
    awaitingLongTask = false
    attemptedLongTask = false
    if let task = systemTask {
      systemTask = nil
      task.expirationHandler = nil
      task.setTaskCompleted(success: success)
    }
    lockScreen?.dismiss()
    releaseBackgroundTime()
  }

  private func releaseBackgroundTime() {
    deadlineCheck?.cancel()
    deadlineCheck = nil
    if backgroundTime != .invalid {
      let lease = backgroundTime
      backgroundTime = .invalid
      UIApplication.shared.endBackgroundTask(lease)
    }
  }
}
