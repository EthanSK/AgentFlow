import AppKit
import Foundation

#if canImport(Sparkle)
import Sparkle

@MainActor
final class BridgeUpdater: NSObject, SPUUpdaterDelegate {
  private let isLocallyIdle: () -> Bool
  private let readinessDidChange: () -> Void
  private var controller: SPUStandardUpdaterController?
  private var pendingInstall: (() -> Void)?
  private var isCheckingReadiness = false
  private var observers: [NSObjectProtocol] = []
  private var workspaceObservers: [NSObjectProtocol] = []
  private var queryObserver: NSObjectProtocol?
  private var queryGeneration = UUID()
  private var queryCompletion: ((Bool) -> Void)?
  private(set) var isPreparingRelaunch = false
  var hasPendingUpdate: Bool { pendingInstall != nil || isPreparingRelaunch }

  init(isLocallyIdle: @escaping () -> Bool, readinessDidChange: @escaping () -> Void) {
    self.isLocallyIdle = isLocallyIdle
    self.readinessDidChange = readinessDidChange
    super.init()
  }

  var canCheckForUpdates: Bool { controller?.updater.canCheckForUpdates == true }

  func start() {
    guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
          Data(base64Encoded: key)?.count == 32,
          let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
          URL(string: feed)?.scheme == "https" else { return }
    let instance = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    controller = instance
    // Recheck a pending installation on the producer's actual state-change events.
    let center = DistributedNotificationCenter.default()
    for name in ["com.ethansk.AgentFlow.updateReadiness.changed.v1",
                 VoiceInkRecordingNotification.started.rawValue,
                 VoiceInkRecordingNotification.stopped.rawValue,
                 VoiceInkRecordingNotification.stoppedPreservingPlayback.rawValue] {
      observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in
          self?.activityChanged()
          self?.readinessDidChange()
        }
      })
    }
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name,
        object: nil, queue: .main) { [weak self] notification in
          guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                app.bundleIdentifier == "com.ethansk.VoiceInkPlusPlus" else { return }
          Task { @MainActor in self?.readinessDidChange() }
        })
    }
    instance.startUpdater()
  }

  func checkForUpdates() {
    if pendingInstall != nil { activityChanged(); return }
    if canCheckForUpdates { controller?.checkForUpdates(nil) }
  }

  func activityChanged() {
    guard pendingInstall != nil, !isCheckingReadiness, isLocallyIdle() else { return }
    isCheckingReadiness = true
    checkAgentFlow { [weak self] ready in
      guard let self else { return }
      self.isCheckingReadiness = false
      guard ready, self.isLocallyIdle(), let install = self.pendingInstall else { return }
      self.pendingInstall = nil
      self.isPreparingRelaunch = true
      install()
    }
  }

  // Reuse Agent Flow's existing read-only all-session readiness handshake. It does not
  // stop a recording, consume a speech grant, or infer idle from a running process.
  func checkAgentFlow(_ complete: @escaping (Bool) -> Void) {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.ethansk.VoiceInkPlusPlus")
      .filter { !$0.isTerminated }
    guard apps.count <= 1 else { complete(false); return }
    guard let app = apps.first else { complete(true); return }
    guard queryObserver == nil else { complete(false); return }
    let token = UUID()
    let pid = app.processIdentifier
    let center = DistributedNotificationCenter.default()
    queryGeneration = token
    queryCompletion = complete
    queryObserver = center.addObserver(forName: Notification.Name("com.ethansk.AgentFlow.updateReadiness.reply.v1"),
      object: nil, queue: .main) { [weak self] note in
        guard let text = note.object as? String, let data = text.data(using: .utf8),
              let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              reply["requestID"] as? String == token.uuidString else { return }
        Task { @MainActor in
          guard let self, self.queryGeneration == token else { return }
          self.finishQuery(reply["schema"] as? Int == 1 && reply["appPID"] as? Int32 == pid
            && reply["ready"] as? Bool == true && !app.isTerminated)
        }
      }
    center.postNotificationName(Notification.Name("com.ethansk.AgentFlow.updateReadiness.request.v1"),
      object: token.uuidString, userInfo: nil, deliverImmediately: true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
      guard let self, self.queryGeneration == token else { return }
      self.finishQuery(false)
    }
  }

  private func finishQuery(_ ready: Bool) {
    if let queryObserver { DistributedNotificationCenter.default().removeObserver(queryObserver) }
    queryObserver = nil
    queryGeneration = UUID()
    let complete = queryCompletion
    queryCompletion = nil
    complete?(ready)
  }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
               untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
    pendingInstall = installHandler
    activityChanged()
    return true
  }

  func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
               immediateInstallationBlock installHandler: @escaping () -> Void) -> Bool {
    pendingInstall = installHandler
    activityChanged()
    return true
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    pendingInstall = nil
    isPreparingRelaunch = false
  }

  func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
    isPreparingRelaunch = true
  }
}
#endif
