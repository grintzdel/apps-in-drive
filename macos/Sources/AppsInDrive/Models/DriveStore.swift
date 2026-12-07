import Accessibility
import AppsInDriveCore
import AppKit
import Foundation
import Observation

struct Problem {
  let text: String
  var code: String?
  var app: String?
  var details: String?
  var retry: (@MainActor () async -> Void)?
  var reveal: URL?
  var discard: (@MainActor () async -> Void)?
}

struct Notice {
  let text: String
  var checked = false
  var uninstall: String?
}

enum Activity: Equatable {
  case opening(isOpen: Bool, download: DownloadProgress?, label: String?)
  case moving(MoveProgress, appName: String, detail: String?)
  case working(label: String, detail: String?, download: DownloadProgress? = nil)
  case relocating(DriveMoveProgress)
  case waiting(title: String, appName: String)
}

struct PausedLaunch {
  let app: DriveApp
  let download: DownloadProgress?
  let label: String?
  let startedAt: Date
}

struct PausedMove {
  let app: InstalledApp
  let sizeBytes: Int64
  let name: String
  let launcher: URL?
  let target: String
  let progress: MoveProgress
  let startedAt: Date
}

struct StalledMove: Equatable {
  let target: String
  let progress: DriveMoveProgress
  let failure: DriveMoveFailure
}

@MainActor @Observable
final class DriveStore {
  private(set) var apps: [DriveApp] = []
  private(set) var summary: DriveSummary?
  private(set) var drives: [DriveInfo] = []
  private(set) var unreachable: [String: String] = [:]
  private(set) var stalledMoves: [String: StalledMove] = [:]
  private var pendingAttach: [String: EngineTask] = [:]
  private var replaying: Set<String> = []
  private var pickedUpTasks = false
  private(set) var emptyingDrive: String?
  private(set) var finishedMoves: [String: String] = [:]
  private(set) var healthReports: [String: CheckReport] = [:]
  private(set) var healthCheckedAt: Date?
  private(set) var checkingHealth = false
  private(set) var settings: DriveSettings = .empty
  private(set) var hasKeys = false
  private(set) var activities: [String: Activity] = [:] {
    didSet {
      updateSleepGuard()
      scheduleNextTransfer()
      if needsYou.keys.contains(where: { activities[$0] == nil }) {
        needsYou = needsYou.filter { activities[$0.key] != nil }
      }
      if transferPauses.keys.contains(where: { activities[$0] == nil }) {
        transferPauses = transferPauses.filter { activities[$0.key] != nil }
      }
    }
  }
  private(set) var transferPauses: [String: TransferPause] = [:]
  private var transferQueue = TransferQueue()
  private var queuedStarts: [String: @MainActor () -> Void] = [:]
  private var transferWork: Set<String> = []
  private var startingNext = false
  private(set) var startedAt: [String: Date] = [:]
  private(set) var pausedLaunches: [String: PausedLaunch] = [:] { didSet { savePaused() } }
  private(set) var pausedMoves: [String: PausedMove] = [:] { didSet { savePaused() } }
  private var restoredPaused = false
  private var moveTasks: [String: Task<Void, Never>] = [:]
  private var moveTargets: [String: String] = [:]
  private var launchTasks: [String: Task<Void, Never>] = [:]
  private var stopRequests: [String: Bool] = [:]
  private var workTasks: [String: Task<Void, Never>] = [:]
  private var stoppableWork: Set<String> = [] { didSet { updateSleepGuard() } }
  private(set) var log: ActivityLog
  @ObservationIgnored private var speeds: DriveSpeeds
  var showsActivity = false
  var showsAppRequest: String?
  private(set) var hasLoaded = false
  private var list = DriveListTracker()
  private(set) var listFailed = false
  private var silentRetries = SilentRetry.drive
  private var notListedChecks = SilentRetry.notListed
  var shownNotice: Notice?
  var problem: Problem?
  private(set) var rowProblems: [String: Problem] = [:]
  private var writeKinds: [String: RunningWrite.Kind] = [:] { didSet { updateSleepGuard() } }
  private let sleepGuard = SleepGuard()
  private(set) var keepsMacAwake = false
  private(set) var retries: [UUID: @MainActor () async -> Void] = [:]
  private var pauseNotified: Set<String> = []
  private(set) var needsYou: [String: String] = [:]
  private var stoppedBackgrounds: Set<String> = []
  var activityFocus: UUID?
  private(set) var windowRequests = 0

  var error: String? {
    get { problem?.text }
    set { problem = newValue.map { Problem(text: $0) } }
  }

  var notice: String? {
    get { shownNotice?.text }
    set { shownNotice = newValue.map { Notice(text: $0) } }
  }

  let home: URL
  let notifier = Notifier()
  private let engine: AppsInDriveEngine
  private var launcherObserver: NSObjectProtocol?

  init(home: URL = AppsInDriveHome.url, script: URL = AppsInDriveHome.script) {
    self.home = home
    self.log = ActivityLog.load(from: home.appendingPathComponent("activity.json"), now: Date())
    self.speeds = DriveSpeeds.load(from: home.appendingPathComponent("drive-speeds.json"))
    Keychain.migrate()
    self.engine = AppsInDriveEngine(script: script, tasks: home.appendingPathComponent("state/tasks")) {
      EngineEnvironment.make(
        base: ProcessInfo.processInfo.environment, keys: Keychain.storageKeys(),
        driveKeys: Keychain.otherDriveKeys(home: home))
    }
    loadSettings()
    notifier.onShow = { [weak self] taskID in self?.showActivity(focusing: taskID) }
    notifier.onAction = { [weak self] action, taskID in self?.notificationAction(action, taskID: taskID) }
    launcherObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      guard let url = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleURL
      else { return }
      MainActor.assumeIsolated { self?.launcherOpened(url) }
    }
  }

  private func launcherOpened(_ url: URL) {
    for app in LauncherOpened.apps(opened: url, in: apps) where activities[app.name] == nil && !isUnreachable(app) {
      launch(app, launcherIsOpen: true)
    }
  }

  var listLoaded: Bool { list.isKnown }

  var runningWrites: [RunningWrite] {
    activities.compactMap { key, activity in
      switch activity {
      case .moving(_, let appName, _): RunningWrite(appName: appName, kind: .move)
      case .relocating(let progress): RunningWrite(appName: progress.appName, kind: .relocate)
      case .working:
        writeKinds[key].map { RunningWrite(appName: apps.first { $0.name == key }?.displayName ?? key, kind: $0) }
      case .opening, .waiting: nil
      }
    }
  }

  func stopWritesForQuit() {
    for task in engine.running() where RunningWrite.Kind(arguments: task.arguments) != nil && !task.hasEnded {
      engine.stop(task)
    }
  }

  func dismissProblem(_ rowID: String) {
    rowProblems[rowID] = nil
  }
  var busyNames: Set<String> { Set(activities.keys.filter { !$0.hasPrefix("move:") }) }
  var movingAppNames: Set<String> {
    var names = Set<String>()
    for (key, activity) in activities {
      switch activity {
      case .moving(_, let appName, _): names.insert(appName)
      case .waiting(_, let appName) where key.hasPrefix("move:"): names.insert(appName)
      default: break
      }
    }
    return names
  }
  var driveKB: Int64 { apps.reduce(0) { $0 + $1.driveKB + ($1.previousVersionKB ?? 0) } }
  var isConfigured: Bool {
    guard summary?.hasDrive ?? true else { return false }
    return settings.provider == .icloud || settings.provider == .rclone || hasKeys
  }

  func loadSettings() {
    if let text = try? String(contentsOf: home.appendingPathComponent("drive.conf"), encoding: .utf8) {
      settings = DriveSettings.parse(text)
    } else if let legacy = try? String(contentsOf: home.appendingPathComponent("remote"), encoding: .utf8) {
      settings = DriveSettings(
        provider: .rclone, endpoint: "", region: "", bucket: "",
        remote: legacy.trimmingCharacters(in: .whitespacesAndNewlines), cacheMax: "20G")
    } else {
      settings = .empty
    }
    hasKeys = Keychain.storageKeys() != nil
  }

  var hasSeveralDrives: Bool { drives.count > 1 }

  func drive(of app: DriveApp) -> DriveInfo? { drives.first { $0.id == app.drive } }

  func driveName(of app: DriveApp) -> String? {
    hasSeveralDrives ? drive(of: app)?.displayName ?? app.drive : nil
  }

  func isUnreachable(_ app: DriveApp) -> Bool { unreachable[app.drive] != nil }

  func apps(on drive: String) -> [DriveApp] { apps.filter { $0.drive == drive } }

  func doesNotAnswer(_ shown: String?) -> Bool {
    hasLoaded
      && Library.driveDoesNotAnswer(
        listFailed: listFailed, drives: drives.map(\.id), unreachable: Set(unreachable.keys), shown: shown)
  }

  private func retriesSilently(_ error: Error, key: String, _ again: @escaping @MainActor () async -> Void) -> Bool {
    guard silentRetries.shouldRetry(key, code: (error as? EngineError)?.code) else { return false }
    Task {
      try? await Task.sleep(for: .seconds(SilentRetry.delaySeconds))
      await again()
    }
    return true
  }

  func refresh() async {
    let ticket = list.ticket
    do {
      let newDrives = Porcelain.drives(try await engine.output(["drives", "--porcelain"]))
      if ticket == list.ticket {
        drives = newDrives
        apps = DriveScan.keep(apps, drives: newDrives.map(\.id))
        unreachable = unreachable.filter { entry in newDrives.contains { $0.id == entry.key } }
      }
      let newSummary = Porcelain.drive(try await engine.output(["drive", "--porcelain"]))
      if ticket == list.ticket {
        summary = newSummary
        if newSummary?.migrationPending == true, problem == nil { report(Self.migrationBlocked, app: nil, retry: finishMigration) }
      }
      let engine = engine
      await withTaskGroup(of: Listing.self) { group in
        for drive in newDrives {
          let arguments =
            drive.id == DriveInfo.mainID ? ["list", "--porcelain"] : ["--drive", drive.id, "list", "--porcelain"]
          group.addTask {
            do {
              let output = try await TimeLimit.run(seconds: 60) { try await engine.output(arguments) }
              return Listing(drive: drive.id, apps: Porcelain.apps(output), message: nil, code: nil, details: nil)
            } catch {
              return Listing(
                drive: drive.id, apps: nil, message: error.localizedDescription, code: (error as? EngineError)?.code,
                details: (error as? EngineError)?.details)
            }
          }
        }
        for await listing in group {
          if newDrives.count == 1, let message = listing.message {
            list.failed(ticket: ticket)
            listFailed = true
            guard !silentRetries.shouldRetry("refresh", code: listing.code) else {
              Task {
                try? await Task.sleep(for: .seconds(SilentRetry.delaySeconds))
                await self.refresh()
              }
              continue
            }
            problem = Problem(
              text: message, code: listing.code, details: listing.details, retry: { await self.refresh() })
          } else if list.loaded(ticket: ticket) {
            listFailed = false
            silentRetries.ended("refresh")
            apps = DriveScan.merge(apps, drive: listing.drive, listed: listing.apps)
            unreachable[listing.drive] = listing.message
          }
        }
      }
    } catch {
      list.failed(ticket: ticket)
      listFailed = true
      if !retriesSilently(error, key: "refresh", { await self.refresh() }) {
        report(error, app: nil, retry: { await self.refresh() })
      }
    }
    if !hasLoaded { loadSettings() }
    hasLoaded = true
    pickUpStoppedMoves()
    if listLoaded, !restoredPaused {
      restoredPaused = true
      restorePaused()
    }
    if listLoaded, !pickedUpTasks {
      pickedUpTasks = true
      pickUpRunningTasks()
    }
  }

  private func pickUpRunningTasks() {
    for task in engine.running() {
      if let resumed = ResumedTask(arguments: task.arguments), resume(resumed, from: task) { continue }
      if task.hasEnded { try? FileManager.default.removeItem(at: task.folder) }
    }
  }

  private func resume(_ resumed: ResumedTask, from task: EngineTask) -> Bool {
    if case .move(let name, let target, let retry) = resumed {
      guard let source = task.context["source"], let installed = InstalledApps.read(URL(fileURLWithPath: source)) else {
        return false
      }
      let key = "move:\(name)"
      guard activities[key] == nil else { return false }
      pendingAttach[key] = task
      startMove(
        installed, key: key, image: home.appendingPathComponent("staging/\(name).sparsebundle"),
        sizeBytes: task.context["sizeBytes"].flatMap { Int64($0) } ?? 0, name: name,
        launcher: task.context["launcher"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }, target: target,
        retry: retry)
      return true
    }
    let name: String
    switch resumed {
    case .launch(let n, _, _), .update(let n), .check(let n, _, _), .keepChanges(let n), .rollback(let n), .freeUp(let n),
      .keepWhole(let n, _), .other(let n), .move(let n, _, _):
      name = n
    }
    guard let app = apps.first(where: { $0.name == name }), activities[name] == nil else { return false }
    pendingAttach[name] = task
    switch resumed {
    case .launch(_, let launcherIsOpen, let direct): launch(app, launcherIsOpen: launcherIsOpen, direct: direct)
    case .update: update(app)
    case .check(_, let deep, let against): verify(app, installedCopy: against.map { URL(fileURLWithPath: $0) }, deep: deep)
    case .keepChanges: keepChanges(app)
    case .rollback: rollback(app)
    case .freeUp: evict([app])
    case .keepWhole(_, let keep):
      if keep { transferWork.insert(name) }
      startKeepsWholeApp(keep, for: app)
    case .other, .move:
      perform(app, label: String(localized: "Finishing a task on \(app.displayName)…"),
        done: String(localized: "The task on \(app.displayName) is done"),
        failed: String(localized: "The task on \(app.displayName) stopped"), task.arguments)
    }
    return true
  }

  private func taskLines(_ arguments: [String], key: String, context: [String: String] = [:]) -> FollowedLines {
    guard let task = pendingAttach.removeValue(forKey: key) else {
      return FollowedLines(source: engine.lines(arguments, context: context)) {}
    }
    replaying.insert(key)
    startedAt[key] = task.startedAt
    return FollowedLines(source: engine.attach(task)) { self.replaying.remove(key) }
  }

  private var pausedFile: URL { home.appendingPathComponent("state/paused.json") }

  private func savePaused() {
    guard restoredPaused else { return }
    let launches = pausedLaunches.values.map {
      PausedTask.launch(
        name: $0.app.name, doneBytes: $0.download?.doneBytes ?? 0, totalBytes: $0.download?.totalBytes ?? 0,
        label: $0.label, startedAt: $0.startedAt)
    }
    let moves = pausedMoves.values.map {
      PausedTask.move(
        name: $0.name, source: $0.app.url.path, sizeBytes: $0.sizeBytes, launcher: $0.launcher?.path, target: $0.target,
        step: $0.progress.step, startedAt: $0.startedAt)
    }
    PausedTask.save((launches + moves).sorted { $0.startedAt < $1.startedAt }, to: pausedFile)
  }

  private func restorePaused() {
    for task in PausedTask.load(from: pausedFile) {
      switch task.kind {
      case .launch:
        guard let app = apps.first(where: { $0.name == task.name }), activities[task.name] == nil else { continue }
        pausedLaunches[task.name] = PausedLaunch(app: app, download: task.download, label: task.label, startedAt: task.startedAt)
      case .move:
        guard let source = task.source, let app = InstalledApps.read(URL(fileURLWithPath: source)),
          activities["move:\(task.name)"] == nil
        else { continue }
        pausedMoves["move:\(task.name)"] = PausedMove(
          app: app, sizeBytes: task.sizeBytes, name: task.name, launcher: task.launcherURL, target: task.target,
          progress: task.moveProgress, startedAt: task.startedAt)
      }
    }
    savePaused()
  }

  private func pickUpStoppedMoves() {
    let state = home.appendingPathComponent("state")
    let files = (try? FileManager.default.contentsOfDirectory(at: state, includingPropertiesForKeys: nil)) ?? []
    for file in files where file.pathExtension == "move" {
      let name = file.deletingPathExtension().lastPathComponent
      guard stalledMoves[name] == nil, activities[name] == nil,
        let journal = (try? String(contentsOf: file, encoding: .utf8)).flatMap(MoveJournal.parse),
        journal.hasStopped(isAlive: { kill($0, 0) == 0 || errno == EPERM })
      else { continue }
      let appName = apps.first { $0.name == name }?.displayName ?? name
      let from = drives.first { $0.id == journal.from }?.displayName ?? journal.from
      let to = drives.first { $0.id == journal.to }?.displayName ?? journal.to
      let progress = journal.progress(appName: appName, from: from, to: to)
      stalledMoves[name] = StalledMove(
        target: journal.to, progress: progress,
        failure: DriveMove.failure(at: progress.step, appName: appName, from: from, to: to))
    }
  }

  private struct Listing: Sendable {
    let drive: String
    let apps: [DriveApp]?
    let message: String?
    let code: String?
    let details: String?
  }

  func launch(_ app: DriveApp, launcherIsOpen: Bool = false, direct: Bool = false) {
    guard activities[app.name] == nil else { return }
    pausedLaunches[app.name] = nil
    stoppedBackgrounds.remove(app.name)
    start(app.name, .opening(isOpen: false, download: nil, label: nil))
    launchTasks[app.name] = Task {
      var download = DownloadProgress()
      var background = DownloadProgress()
      var label: String?
      var opened = false
      var started = false
      let ready = {
        started = true
        let end = LaunchActivity.finished(app: app.displayName, label: label, bytes: download.totalBytes)
        self.finish(app.name, app: app.displayName, appID: app.name, title: end.title, text: end.text, outcome: .done,
          recorded: download.totalBytes > 0, offersShow: false)
      }
      do {
        for try await line in taskLines(LaunchArguments.make(name: app.name, launcherIsOpen: launcherIsOpen, direct: direct), key: app.name) {
          if notePause(line, key: app.name) {
            if line == "@resumed" {
              download.restartEstimate()
              background.restartEstimate()
            }
            continue
          }
          if line == "@open" {
            opened = true
          } else if line == "@started" {
            ready()
            activities[app.name] = .opening(isOpen: true, download: nil, label: nil)
          } else if let waiting = WaitingForApp(line: line) {
            startedAt[app.name] = startedAt[app.name] ?? Date()
            wait(for: waiting, key: app.name, app: app.displayName)
          } else if opened, let code = BackgroundDownload.failure(in: line) {
            transferPauses[app.name] = nil
            background = DownloadProgress()
            finish(app.name, app: app.displayName, appID: app.name, title: BackgroundDownload.stoppedTitle(app: app.displayName),
              text: BackgroundDownload.stopped(app: app.displayName, code: code), outcome: .failed, details: code, quiet: true)
            activities[app.name] = .opening(isOpen: true, download: nil, label: nil)
          } else if started, !stoppedBackgrounds.contains(app.name), background.read(line, tag: BackgroundDownload.tag) {
            speeds.remember(background.bytesPerSecond, .download, drive: app.drive)
            activities[app.name] = .opening(isOpen: true, download: background, label: nil)
          } else if let found = DownloadProgress.label(in: line) {
            label = found
          } else if download.read(line) {
            speeds.remember(download.bytesPerSecond, .download, drive: app.drive)
            activities[app.name] = .opening(isOpen: false, download: download, label: label)
          }
        }
        if opened && !started { ready() }
        silentRetries.ended(app.name)
      } catch let error as EngineError
        where stopRequests[app.name] == nil && !opened && TransferPause.leavesTaskPaused(code: error.code)
      {
        stopRequests[app.name] = true
      } catch where stopRequests[app.name] == nil {
        let retry: (@MainActor () async -> Void)? =
          opened ? nil : { self.launch(app, launcherIsOpen: launcherIsOpen, direct: direct) }
        if !(retry.map { retriesSilently(error, key: app.name, $0) } ?? false) {
          report(error, app: app, retry: retry)
          finish(app.name, app: app.displayName, appID: app.name,
            title: opened ? String(localized: "Ejecting \(app.displayName) after it quit stopped") : String(localized: "Opening \(app.displayName) stopped"),
            text: describe(error, app: app.displayName), outcome: .failed, details: details(error), retry: retry)
        }
      } catch {}
      if let pause = stopRequests.removeValue(forKey: app.name) {
        transferPauses[app.name] = nil
        if pause {
          pausedLaunches[app.name] = PausedLaunch(
            app: app, download: download.totalBytes > 0 ? download : nil, label: label,
            startedAt: startedAt[app.name] ?? Date())
        } else {
          let end = LaunchActivity.stopped(app: app.displayName, label: label)
          finish(app.name, app: app.displayName, appID: app.name, title: end.title, text: end.text, outcome: .stopped,
            retry: { self.launch(app) })
        }
      }
      startedAt[app.name] = nil
      activities[app.name] = nil
      launchTasks[app.name] = nil
      // A pause or a stop cancels this task, and a refresh inside it would be cancelled with it.
      await Task { await self.refresh() }.value
    }
  }

  func showActivity(focusing taskID: UUID? = nil) {
    activityFocus = taskID
    windowRequests += 1
    showsActivity = true
  }

  private func notificationAction(_ action: NotificationAction, taskID: UUID?) {
    guard let taskID, let task = log.finished.first(where: { $0.id == taskID }) else {
      return showActivity(focusing: taskID)
    }
    switch action {
    case .tryAgain: retry(task)
    case .show:
      windowRequests += 1
      showsAppRequest = task.appID
    }
  }

  func canStopWork(_ name: String) -> Bool { stoppableWork.contains(name) && workTasks[name] != nil }

  func stopWork(_ name: String) {
    guard canStopWork(name), let task = workTasks[name] else { return }
    stopRequests[name] = false
    task.cancel()
  }

  func stopBackground(_ name: String) {
    guard case .opening(true, let download, _)? = activities[name], BackgroundDownload.isRunning(download) else { return }
    stoppedBackgrounds.insert(name)
    transferPauses[name] = nil
    activities[name] = .opening(isOpen: true, download: nil, label: nil)
    Task { _ = try? await engine.output(["stop-background", name]) }
  }

  var runningTransferTitle: String? {
    activities.keys.sorted().lazy.compactMap { key in
      self.transferKeyRunning(key) ? self.taskTitle(key)?.title : nil
    }.first
  }

  private func transferKeyRunning(_ key: String) -> Bool {
    switch activities[key] {
    case .moving?, .relocating?: true
    case .opening(false, let download, _)?: BackgroundDownload.isRunning(download)
    case .working?: transferWork.contains(key)
    default: false
    }
  }

  func canStopLaunch(_ name: String) -> Bool {
    guard launchTasks[name] != nil, case .opening(false, let download, _)? = activities[name] else { return false }
    return LaunchActivity.canStop(download)
  }

  func stopLaunch(_ name: String, pause: Bool) {
    guard canStopLaunch(name), let task = launchTasks[name] else { return }
    stopRequests[name] = pause
    task.cancel()
  }

  func resumeLaunch(_ name: String) {
    guard let paused = pausedLaunches[name] else { return }
    launch(paused.app)
  }

  func stopPausedLaunch(_ name: String) {
    guard let paused = pausedLaunches.removeValue(forKey: name) else { return }
    let end = LaunchActivity.stopped(app: paused.app.displayName, label: paused.label)
    startedAt[name] = paused.startedAt
    finish(name, app: paused.app.displayName, appID: name, title: end.title, text: end.text, outcome: .stopped,
      retry: { self.launch(paused.app) })
  }

  func verify(_ app: DriveApp, installedCopy: URL?, deep: Bool = false) {
    let arguments = VerifyArguments.make(for: app, installedCopy: installedCopy, deep: deep)
    let label = app.hasFingerprint && !deep
      ? String(localized: "Checking \(app.displayName) on the drive…")
      : String(localized: "Full check of \(app.displayName) (reads the whole app)…")
    perform(app, label: label, done: String(localized: "\(app.displayName) is checked"), failed: String(localized: "Checking \(app.displayName) stopped"),
      arguments) { _ in
      self.shownNotice = Notice(
        text: AppMessage.checked(app: app.displayName, full: !(app.hasFingerprint && !deep)), checked: true)
    }
  }

  func update(_ app: DriveApp) {
    perform(app, label: String(localized: "Updating \(app.displayName): open it, let it update, then quit it"),
      done: String(localized: "\(app.displayName) is updated on the drive"), failed: String(localized: "Updating \(app.displayName) stopped"),
      ["run", app.name, "--update"])
  }

  func eject(_ app: DriveApp) {
    perform(app, label: String(localized: "Unmounting \(app.displayName)…"), done: String(localized: "\(app.displayName) is ejected"),
      failed: String(localized: "Ejecting \(app.displayName) stopped"), ["eject", app.name])
  }

  func evict(_ app: DriveApp) {
    evict([app])
  }

  func evict(_ apps: [DriveApp]) {
    Task {
      var freedKB: Int64 = 0
      var freed = 0
      for app in apps where activities[app.name] == nil {
        let label = String(localized: "Freeing up space for \(app.displayName)…")
        start(app.name, .working(label: label, detail: nil))
        do {
          var result: FreedSpace?
          for try await line in taskLines(["evict", app.name], key: app.name) {
            if let reported = FreedSpace(line: line) { result = reported }
            guard !line.hasPrefix("@") else { continue }
            activities[app.name] = .working(label: label, detail: Self.readable(line))
          }
          let space = result ?? FreedSpace(kb: app.localKB, leftKB: 0)
          freedKB += space.kb
          if space.kb > 0 { freed += 1 }
          finish(app.name, app: app.displayName, appID: app.name, title: String(localized: "Space freed for \(app.displayName)"),
            text: space.text(app: app.displayName), outcome: .done, quiet: true)
          if space.leftKB > 0 {
            rowProblems[Self.rowID(drive: app.name)] = Problem(
              text: space.text(app: app.displayName), code: AppProblem.icloudPartial, app: app.name, retry: { self.evict(app) })
          }
          activities[app.name] = nil
        } catch {
          report(error, app: app, retry: { self.evict(app) })
          finish(app.name, app: app.displayName, appID: app.name,
            title: String(localized: "Freeing up space for \(app.displayName) stopped"),
            text: describe(error, app: app.displayName), outcome: .failed, details: details(error),
            retry: { self.evict(app) }, quiet: true)
          activities[app.name] = nil
          break
        }
      }
      if freed > 0 {
        let freedText = Bytes.text(kb: freedKB)
        notice = freed == 1
          ? String(localized: "\(freedText) freed on this Mac. The app is still on the drive.")
          : String(localized: "\(freedText) freed on this Mac. The apps are still on the drive.")
      }
      await refresh()
    }
  }

  func setCacheMax(_ value: String) async {
    var changed = settings
    changed.cacheMax = value
    if await save(changed, keys: nil) {
      notice = String(localized: "The cache can now hold \(CacheSize.label(value)) on this Mac.")
    }
  }

  func setKeepsWholeApp(_ keep: Bool, for app: DriveApp) {
    guard keep else { return startKeepsWholeApp(false, for: app) }
    guard activities[app.name] == nil else { return }
    runOrQueue(app.name, title: String(localized: "Keeping \(app.displayName) whole on this Mac"), appName: app.displayName) {
      self.transferWork.insert(app.name)
      self.startKeepsWholeApp(true, for: app)
    }
  }

  private func startKeepsWholeApp(_ keep: Bool, for app: DriveApp) {
    let label = keep ? String(localized: "Keeping \(app.displayName) whole on this Mac…") : String(localized: "Keeping only what \(app.displayName) reads…")
    perform(app, label: label,
      done: keep ? String(localized: "\(app.displayName) is kept whole on this Mac") : String(localized: "\(app.displayName) keeps only what it reads"),
      failed: String(localized: "Changing what \(app.displayName) keeps stopped"), ["set", app.name, "cache", keep ? "all" : "read"], quiet: !keep)
  }

  func setCacheLimit(_ kb: Int64?, for app: DriveApp) {
    let label = kb.map { String(localized: "Keeping at most \(Bytes.text(kb: $0)) of \(app.displayName) on this Mac…") }
      ?? String(localized: "Removing the cache limit of \(app.displayName)…")
    perform(app, label: label, done: String(localized: "The cache limit of \(app.displayName) changed"),
      failed: String(localized: "Changing the cache limit of \(app.displayName) stopped"),
      ["set", app.name, "cache-limit", CacheLimit.argument(kb)], quiet: true)
  }

  func rollback(_ app: DriveApp) {
    perform(app, label: String(localized: "Rolling \(app.displayName) back to its previous version…"),
      done: String(localized: "\(app.displayName) is back to its previous version"), failed: String(localized: "Rolling \(app.displayName) back stopped"),
      ["rollback", app.name]) { _ in
      self.notice = String(localized: "\(app.displayName) is back to its previous version. Rolling it back again returns to the version it replaced.")
    }
  }

  func keepChanges(_ app: DriveApp) {
    perform(app, label: String(localized: "Putting the changes \(app.displayName) made on this Mac on the drive…"),
      done: String(localized: "The changes of \(app.displayName) are on the drive"),
      failed: String(localized: "Putting the changes of \(app.displayName) on the drive stopped"), ["keep-changes", app.name]) { _ in
      self.notice = AppMessage.changesKept(app: app.displayName)
    }
  }

  func unlock(_ app: DriveApp) {
    perform(app, label: String(localized: "Removing the write lock of \(app.displayName)…"), done: String(localized: "The write lock of \(app.displayName) is removed"),
      failed: String(localized: "Removing the write lock of \(app.displayName) stopped"), ["unlock", app.name]) { _ in
      self.notice = String(localized: "The write lock on \(app.displayName) is removed. It can be updated from this Mac.")
    }
  }

  func repairLink(_ app: DriveApp) {
    guard let link = app.link else { return }
    perform(app, label: String(localized: "Repairing the link to \(app.displayName)…"), done: String(localized: "The link to \(app.displayName) is repaired"),
      failed: String(localized: "Repairing the link to \(app.displayName) stopped"), ["link", app.name, link]) { _ in }
  }

  func remove(_ app: DriveApp) {
    perform(app, label: String(localized: "Removing \(app.displayName) from the drive…"), done: String(localized: "\(app.displayName) is removed from the drive"),
      failed: String(localized: "Removing \(app.displayName) from the drive stopped"), ["remove", app.name]) { _ in
      self.notice = String(localized: "\(app.displayName) is no longer on the drive, for every Mac.")
    }
  }

  func sessions(for app: DriveApp) async -> [AppSession] {
    guard let output = try? await engine.output(["stats", app.name, "--porcelain"]) else { return [] }
    return SessionHistory.parse(output)
  }

  func setLauncher(_ launcher: URL?, for app: DriveApp) {
    perform(app, label: String(localized: "Setting the launcher…"), done: String(localized: "The launcher of \(app.displayName) is set"),
      failed: String(localized: "Setting the launcher of \(app.displayName) stopped"), ["set", app.name, "launch", launcher?.path ?? ""], quiet: true)
  }

  func icon(for app: DriveApp) -> NSImage? {
    let file = home.appendingPathComponent("icons/\(app.name).png")
    if let image = NSImage(contentsOf: file) { return image }
    guard let id = app.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
      return nil
    }
    let image = NSWorkspace.shared.icon(forFile: url.path)
    saveIcon(image, name: app.name)
    return image
  }

  func move(
    _ app: InstalledApp, sizeBytes: Int64, name: String, launcher: URL?, to target: String = DriveInfo.mainID,
    retry: MoveRetry = .again
  ) {
    let key = "move:\(name)"
    guard activities[key] == nil, activities[name] == nil else { return }
    if pausedMoves[key] != nil { return resumeMove(key) }
    guard listLoaded || retry == .checkingUpload else {
      error = String(localized: "The list of apps on the drive is not loaded yet: try again in a moment.")
      return
    }
    if retry != .replacingCopy && retry != .checkingUpload {
      if let copy = InstalledApps.driveCopy(of: app, in: apps) {
        error = String(localized: "\(app.name) is already on the drive as \"\(copy.name)\".")
        return
      }
      if let problem = InstalledApps.nameProblem(name, driveApps: apps) {
        error = String(localized: "\(app.name) cannot be moved: \(problem).")
        return
      }
    }
    let image = home.appendingPathComponent("staging/\(name).sparsebundle")
    if retry != .checkingUpload {
      let leftover = retry == .removingLeftover ? stagedBytes(name: name) : 0
      guard freeBytesHere + leftover > sizeBytes + MoveSheetCheck.marginBytes else {
        error = String(localized: "Not enough free space: \(Bytes.text(sizeBytes + 1_000_000_000)) is needed while the image is prepared.")
        return
      }
    }
    runOrQueue(key, title: String(localized: "Moving \(app.name) to the drive"), appName: app.name) {
      self.startMove(
        app, key: key, image: image, sizeBytes: sizeBytes, name: name, launcher: launcher, target: target, retry: retry)
    }
  }

  var freeBytesHere: Int64 {
    (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage) ?? 0
  }

  func moveLeftoverBytes(name: String) -> Int64? {
    guard !name.isEmpty,
      FileManager.default.fileExists(atPath: home.appendingPathComponent("staging/\(name).sparsebundle").path)
    else { return nil }
    return stagedBytes(name: name)
  }

  private func stagedBytes(name: String) -> Int64 {
    InstalledApps.allocatedSize(of: home.appendingPathComponent("staging/\(name).sparsebundle"))
      + InstalledApps.allocatedSize(of: home.appendingPathComponent("staging/\(name)"))
  }

  func moveAgain(_ app: InstalledApp, replacing copy: DriveApp, sizeBytes: Int64) {
    let launcher = copy.launcher.map(URL.init(fileURLWithPath:)).flatMap {
      FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
    }
    move(app, sizeBytes: sizeBytes, name: copy.name, launcher: launcher, to: copy.drive, retry: .replacingCopy)
  }

  private func cancelMove(_ app: InstalledApp, name: String, target: String) async {
    do {
      _ = try await engine.output(PackArguments.clean(name: name, target: target))
      rowProblems[Self.rowID(installed: app.url)] = nil
      notice = String(localized: "What was copied of \(app.name) is removed. \(app.name) is unchanged on this Mac.")
    } catch {
      rowProblems[Self.rowID(installed: app.url)] = Problem(
        text: describe(error, app: app.name), code: (error as? EngineError)?.code, details: details(error),
        retry: { await self.cancelMove(app, name: name, target: target) })
    }
    await refresh()
  }

  private func startMove(
    _ app: InstalledApp, key: String, image: URL, sizeBytes: Int64, name: String, launcher: URL?, target: String,
    retry: MoveRetry
  ) {
    saveIcon(NSWorkspace.shared.icon(forFile: app.url.path), name: name)
    var progress = MoveProgress(sizeBytes: sizeBytes, uploadSpeed: speeds.bytesPerSecond(.upload, drive: target))
    if retry == .checkingUpload { progress.read("@upload") }
    rowProblems[Self.rowID(installed: app.url)] = nil
    rowProblems[Self.rowID(drive: name)] = nil
    start(key, .moving(progress, appName: app.name, detail: nil))
    let watcher = Task.detached(priority: .utility) {
      while !Task.isCancelled {
        let bytes = InstalledApps.allocatedSize(of: image)
        await MainActor.run {
          guard case .moving(var current, let appName, let detail) = self.activities[key] else { return }
          current.copied(bytes: bytes, of: sizeBytes)
          self.activities[key] = .moving(current, appName: appName, detail: detail)
        }
        try? await Task.sleep(for: .seconds(1))
      }
    }
    moveTargets[key] = target
    moveTasks[key] = Task {
      defer { watcher.cancel() }
      var moved = false
      do {
        let arguments = PackArguments.make(source: app.url.path, name: name, target: target, retry: retry)
        let context = ["source": app.url.path, "sizeBytes": "\(sizeBytes)", "launcher": launcher?.path ?? ""]
        for try await line in taskLines(arguments, key: key, context: context) {
          if case .moving(let current, _, _) = activities[key] { progress = current }
          if notePause(line, key: key) {
            if line == "@resumed" {
              progress.restartEstimate()
              activities[key] = .moving(progress, appName: app.name, detail: nil)
            }
            continue
          }
          progress.read(line)
          speeds.remember(progress.transfer?.bytesPerSecond, .upload, drive: target)
          activities[key] = .moving(progress, appName: app.name, detail: line.hasPrefix("@") ? nil : Self.readable(line))
        }
        moved = true
        silentRetries.ended(key)
        notListedChecks.ended(key)
      } catch let error as EngineError where stopRequests[key] == nil && TransferPause.leavesTaskPaused(code: error.code) {
        stopRequests[key] = true
      } catch where stopRequests[key] == nil {
        let engineError = error as? EngineError
        let code = engineError?.code
        let sameAgain: @MainActor () async -> Void = {
          self.move(app, sizeBytes: sizeBytes, name: name, launcher: launcher, to: target, retry: retry)
        }
        if !retriesSilently(error, key: key, sameAgain) {
          let next = MoveRetry.after(code)
          let again: @MainActor () async -> Void = {
            self.move(app, sizeBytes: sizeBytes, name: name, launcher: launcher, to: target, retry: next)
          }
          let checksAgain = notListedChecks.shouldRetry(key, code: code)
          let text: String =
            if code == "move.not-listed-yet" {
              EngineMessage.notListedYet(app: app.name, checksAgain: checksAgain)
            } else if code != nil {
              describe(error, app: app.name)
            } else {
              String(localized: "Moving \(app.name): \(error.localizedDescription)")
            }
          var problem = Problem(text: text, code: code, details: engineError?.details, retry: again)
          if code == "move.upload-interrupted" {
            problem.discard = { await self.cancelMove(app, name: name, target: target) }
          }
          rowProblems[Self.rowID(installed: app.url)] = problem
          finish(key, app: app.name, title: String(localized: "Moving \(app.name) stopped"), text: text,
            outcome: .failed, details: details(error) ?? error.localizedDescription, retry: again, quiet: checksAgain)
          if checksAgain {
            Task {
              try? await Task.sleep(for: .seconds(SilentRetry.delaySeconds))
              guard self.rowProblems[Self.rowID(installed: app.url)]?.code == code else { return }
              await again()
            }
          }
        }
      } catch {}
      if let pause = stopRequests.removeValue(forKey: key) {
        transferPauses[key] = nil
        if pause {
          pausedMoves[key] = PausedMove(
            app: app, sizeBytes: sizeBytes, name: name, launcher: launcher, target: target, progress: progress,
            startedAt: startedAt[key] ?? Date())
          startedAt[key] = nil
        } else {
          activities[key] = .moving(progress, appName: app.name, detail: nil)
          await clean(key: key, app: app, sizeBytes: sizeBytes, name: name, launcher: launcher, target: target)
        }
      }
      if moved {
        let place = hasSeveralDrives ? drives.first { $0.id == target }?.displayName ?? target : String(localized: "the drive")
        shownNotice = Notice(
          text: AppMessage.moved(app: app.name, place: place, sizeBytes: sizeBytes), checked: true, uninstall: name)
        finish(key, app: app.name, appID: name, title: String(localized: "\(app.name) is on \(place)"),
          text: String(localized: "Its image is checked. You can uninstall it from this Mac."), outcome: .done)
        if let launcher { await setLauncherAfterMove(launcher, app: app.name, name: name) }
      }
      moveTasks[key] = nil
      moveTargets[key] = nil
      activities[key] = nil
      await refresh()
    }
  }

  func canPauseMove(_ key: String) -> Bool {
    guard moveTasks[key] != nil, case .moving(let progress, _, _)? = activities[key] else { return false }
    let target = moveTargets[key] ?? DriveInfo.mainID
    let provider = drives.first { $0.id == target }?.provider ?? summary?.kind
    return MoveActivity.canPause(at: progress.step, isICloud: provider == "icloud")
  }

  func canStopMove(_ key: String) -> Bool {
    guard moveTasks[key] != nil, case .moving(let progress, _, _)? = activities[key] else { return false }
    return MoveActivity.canStop(at: progress.step)
  }

  func stopMove(_ key: String, pause: Bool) {
    guard pause ? canPauseMove(key) : canStopMove(key), let task = moveTasks[key] else { return }
    stopRequests[key] = pause
    task.cancel()
  }

  func resumeMove(_ key: String) {
    guard let paused = pausedMoves.removeValue(forKey: key) else { return }
    let image = home.appendingPathComponent("staging/\(paused.name).sparsebundle")
    runOrQueue(key, title: String(localized: "Moving \(paused.app.name) to the drive"), appName: paused.app.name) {
      self.startMove(
        paused.app, key: key, image: image, sizeBytes: paused.sizeBytes, name: paused.name, launcher: paused.launcher,
        target: paused.target, retry: .again)
    }
  }

  func stopPausedMove(_ key: String) {
    guard let paused = pausedMoves.removeValue(forKey: key) else { return }
    startedAt[key] = paused.startedAt
    activities[key] = .moving(paused.progress, appName: paused.app.name, detail: nil)
    Task {
      await clean(
        key: key, app: paused.app, sizeBytes: paused.sizeBytes, name: paused.name, launcher: paused.launcher,
        target: paused.target)
      activities[key] = nil
    }
  }

  private func clean(key: String, app: InstalledApp, sizeBytes: Int64, name: String, launcher: URL?, target: String) async {
    _ = try? await engine.output(PackArguments.clean(name: name, target: target))
    let end = MoveActivity.stopped(app: app.name)
    finish(key, app: app.name, title: end.title, text: end.text, outcome: .stopped,
      retry: { self.move(app, sizeBytes: sizeBytes, name: name, launcher: launcher, to: target) },
      againTitle: String(localized: "Move again"))
  }

  private func setLauncherAfterMove(_ launcher: URL, app: String, name: String) async {
    do {
      _ = try await engine.output(["set", name, "launch", launcher.path])
    } catch {
      let text = AppMessage.launcherNotSet(
        app: app, launcher: launcher.deletingPathExtension().lastPathComponent,
        found: FileManager.default.fileExists(atPath: launcher.path))
      rowProblems[Self.rowID(drive: name)] = Problem(
        text: text, code: AppProblem.launcherNotSet, app: name, details: details(error) ?? error.localizedDescription)
      finish("launcher:\(name)", app: app, appID: name, title: String(localized: "Setting the launcher of \(app) stopped"),
        text: text, outcome: .failed, details: details(error) ?? error.localizedDescription)
    }
  }

  func moveTargets(for app: DriveApp) -> [DriveMoveTarget] {
    DriveMove.targets(from: app.drive, drives: drives, unreachable: Set(unreachable.keys))
  }

  func otherDrive(for app: DriveApp) -> OtherDrive {
    guard hasSeveralDrives else { return .none }
    return DriveMove.blocker(app, targets: moveTargets(for: app)).map(OtherDrive.blocked) ?? .ready
  }

  func relocate(_ app: DriveApp, to target: String) {
    guard activities[app.name] == nil else { return }
    let to = drives.first { $0.id == target }?.displayName ?? target
    runOrQueue(app.name, title: String(localized: "Moving \(app.displayName) to \(to)"), appName: app.displayName) {
      Task { await self.relocation(of: app, to: target) }
    }
  }

  @discardableResult private func relocation(of app: DriveApp, to target: String) async -> Bool {
    guard activities[app.name] == nil else { return false }
    let from = drive(of: app)?.displayName ?? app.drive
    let to = drives.first { $0.id == target }?.displayName ?? target
    var progress = DriveMoveProgress(appName: app.displayName, from: from, to: to)
    stalledMoves[app.name] = nil
    finishedMoves[app.name] = nil
    start(app.name, .relocating(progress))
    var moved = false
    do {
      for try await line in engine.lines(["move", app.name, "--to", target]) {
        if notePause(line, key: app.name) { continue }
        progress.read(line)
        activities[app.name] = .relocating(progress)
      }
      moved = true
      finishedMoves[app.name] = target
      notice = String(localized: "\(app.displayName) is on \(to). What it needs on this Mac is downloaded again at the next launch.")
      finish(app.name, app: app.displayName, appID: app.name, title: String(localized: "\(app.displayName) is on \(to)"),
        text: String(localized: "Its copy on \(from) is removed."), outcome: .done)
    } catch {
      let failure = DriveMove.failure(
        at: progress.step, appName: app.displayName, from: from, to: to, code: (error as? EngineError)?.code)
      stalledMoves[app.name] = StalledMove(target: target, progress: progress, failure: failure)
      finish(app.name, app: app.displayName, title: failure.title, text: failure.text, outcome: .failed,
        details: details(error) ?? error.localizedDescription, retry: { self.relocate(app, to: target) })
    }
    activities[app.name] = nil
    await refresh()
    return moved
  }

  func moveAppsAndRemove(_ id: String, to target: String) async {
    guard emptyingDrive == nil else { return }
    emptyingDrive = id
    defer { emptyingDrive = nil }
    for app in apps(on: id) {
      guard await relocation(of: app, to: target) else {
        error = String(localized: "\(app.displayName) could not be moved, so the drive is not removed. Its other apps that moved stay where they are now.")
        return
      }
    }
    await removeDrive(id)
  }

  func forgetFinishedMove(of app: DriveApp) {
    finishedMoves[app.name] = nil
  }

  func dropMoveCopy(_ app: DriveApp) async {
    guard let stalled = stalledMoves[app.name] else { return }
    do {
      _ = try await engine.output(["move", app.name, "--cancel"])
      stalledMoves[app.name] = nil
      notice = String(localized: "The copy of \(app.displayName) on \(stalled.progress.to) is removed. \(app.displayName) stays on \(stalled.progress.from).")
    } catch {
      switch DriveMove.afterCancel(failedWith: (error as? EngineError)?.code) {
      case .forget:
        stalledMoves[app.name] = nil
        report(error, app: app)
      case .finish:
        let progress = stalled.progress
        stalledMoves[app.name] = StalledMove(
          target: stalled.target, progress: progress,
          failure: DriveMove.failure(at: .switch, appName: progress.appName, from: progress.from, to: progress.to))
        report(error, app: app) { self.relocate(app, to: stalled.target) }
      case .keep:
        report(error, app: app) { await self.dropMoveCopy(app) }
      }
    }
    await refresh()
  }

  func uninstall(
    _ app: InstalledApp, copy: DriveApp, sizeBytes: Int64?, keepLink: Bool,
    then uninstalled: @escaping @MainActor () async -> Void
  ) async {
    do {
      try FileManager.default.trashItem(at: app.url, resultingItemURL: nil)
    } catch {
      problem = Problem(
        text: AppMessage.trashFailed(app: app.name), code: AppProblem.trashFailed, details: error.localizedDescription,
        retry: { await self.uninstall(app, copy: copy, sizeBytes: sizeBytes, keepLink: keepLink, then: uninstalled) },
        reveal: app.url)
      return
    }
    notice = sizeBytes.map {
      String(
        localized:
          "\(app.name) is uninstalled from the Mac and still opens from Apps in Drive. Empty the Trash to get back \(Bytes.text($0)).")
    } ?? String(localized: "\(app.name) is uninstalled from the Mac and still opens from Apps in Drive. Empty the Trash.")
    if keepLink { await link(app, to: copy) }
    await uninstalled()
  }

  private func link(_ app: InstalledApp, to copy: DriveApp) async {
    do {
      _ = try await engine.output(["link", copy.name, app.url.path])
    } catch {
      let folder = app.url.deletingLastPathComponent()
      problem = Problem(
        text: AppMessage.linkFailed(app: app.name, folder: folder.lastPathComponent), code: AppProblem.linkFailed,
        details: details(error) ?? error.localizedDescription, retry: { await self.link(app, to: copy) },
        reveal: FileManager.default.fileExists(atPath: app.url.path) ? app.url : folder)
    }
  }

  private static func readable(_ line: String) -> String {
    guard let range = line.range(of: "NOTICE:") else { return line }
    return line[range.upperBound...].trimmingCharacters(in: .whitespaces)
  }

  func save(_ newSettings: DriveSettings, keys: StorageKeys?) async -> Bool {
    list.driveChanged()
    do {
      _ = try await engine.output(["stop"])
      if let keys { try Keychain.save(keys) }
      try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
      try newSettings.serialized.write(to: home.appendingPathComponent("drive.conf"), atomically: true, encoding: .utf8)
      loadSettings()
      await refresh()
      return true
    } catch {
      problem = Problem(text: describe(error, app: nil), details: details(error))
      await refresh()
      return false
    }
  }

  private func confURL(_ id: String) -> URL {
    id == DriveInfo.mainID
      ? home.appendingPathComponent("drive.conf")
      : home.appendingPathComponent("drives/\(id)/drive.conf")
  }

  func settings(of id: String) -> DriveSettings? {
    (try? String(contentsOf: confURL(id), encoding: .utf8)).map(DriveSettings.parse)
  }

  func saveDrive(id: String?, name: String, settings: DriveSettings, keys: StorageKeys?) async -> String? {
    var taken = Set(drives.map(\.id))
    if let folders = try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("drives").path) {
      taken.formUnion(folders)
    }
    let id = id ?? DriveID.make(name: name, taken: taken)
    var named = settings
    named.name = name
    do {
      if let keys { try Keychain.save(keys, drive: id) }
      let url = confURL(id)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try named.serialized.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      self.error = error.localizedDescription
      return nil
    }
    await refresh()
    return id
  }

  func rename(_ id: String, to name: String) async {
    guard var settings = settings(of: id) else { return }
    let clean = name.trimmingCharacters(in: .whitespaces)
    settings.name = clean.isEmpty ? nil : clean
    do {
      try settings.serialized.write(to: confURL(id), atomically: true, encoding: .utf8)
    } catch {
      self.error = error.localizedDescription
    }
    if id == DriveInfo.mainID { loadSettings() }
    await refresh()
  }

  func check(_ id: String) async -> CheckReport {
    let arguments = id == DriveInfo.mainID ? ["check", "--porcelain"] : ["--drive", id, "check", "--porcelain"]
    let report: CheckReport
    do {
      let output = try await TimeLimit.run(seconds: 60) { [engine] in try await engine.output(arguments) }
      report = CheckReport.parse(output) ?? CheckReport(kind: "error", detail: output)
    } catch is TimeLimit.Exceeded {
      report = CheckReport(kind: "unreachable")
    } catch let error as EngineError where error.code == "setup.rclone-missing" {
      report = CheckReport(kind: "norclone")
    } catch {
      report = CheckReport(kind: "error", detail: (error as? EngineError)?.message ?? error.localizedDescription)
    }
    healthReports[id] = report
    return report
  }

  func checkAllDrives() async {
    guard !checkingHealth else { return }
    checkingHealth = true
    await withTaskGroup(of: Void.self) { group in
      for id in drives.map(\.id) {
        group.addTask { _ = await self.check(id) }
      }
    }
    healthCheckedAt = Date()
    checkingHealth = false
  }

  var healthRows: [DriveHealthRow] {
    DriveHealth.rows(drives: drives, apps: apps, reports: healthReports, unreachable: unreachable)
  }

  func removeDrive(_ id: String, choice: DriveRemovalChoice? = nil) async {
    let name = drives.first { $0.id == id }?.displayName ?? id
    do {
      _ = try await engine.output(["drives", "remove", id] + (choice?.engineArguments ?? []))
      Keychain.deleteStorageKeys(drive: id)
      notice =
        choice == .delete
        ? String(localized: "\(name) is removed from this Mac, and its apps are deleted from it.")
        : String(localized: "\(name) is removed from this Mac. What is stored on it was not touched.")
    } catch {
      self.error = describe(error, app: nil)
    }
    await refresh()
  }

  var setupPostponed: Bool {
    get { UserDefaults.standard.bool(forKey: "setupPostponed") }
    set { UserDefaults.standard.set(newValue, forKey: "setupPostponed") }
  }

  var hasNoDrive: Bool { summary.map { !$0.hasDrive } ?? false }

  var homebrew: URL? {
    ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].map(URL.init(fileURLWithPath:))
      .first { FileManager.default.isExecutableFile(atPath: $0.path) }
  }

  func testDrive(_ draft: SetupDraft) async -> CheckReport {
    guard let settings = draft.driveSettings else { return CheckReport(kind: "error", detail: String(localized: "Incomplete settings")) }
    if settings.provider == .icloud {
      let cloudDocs = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
      guard FileManager.default.fileExists(atPath: cloudDocs.path) else { return CheckReport(kind: "noicloud") }
    }
    let conf = FileManager.default.temporaryDirectory.appendingPathComponent("apps-in-drive-setup-\(UUID().uuidString).conf")
    defer { try? FileManager.default.removeItem(at: conf) }
    let keys = draft.keys
    let candidate = AppsInDriveEngine(script: engine.script) {
      EngineEnvironment.make(base: ProcessInfo.processInfo.environment, keys: keys)
    }
    do {
      try settings.serialized.write(to: conf, atomically: true, encoding: .utf8)
      var arguments = ["check", "--porcelain", "--conf", conf.path]
      if settings.provider != .icloud { arguments.append("--speed") }
      let output = try await candidate.output(arguments)
      return CheckReport.parse(output) ?? CheckReport(kind: "error", detail: output)
    } catch {
      return CheckReport(failure: error)
    }
  }

  func installRclone() async -> String? {
    guard let brew = homebrew else { return String(localized: "Homebrew is not on this Mac.") }
    let process = Process()
    process.executableURL = brew
    process.arguments = ["install", "rclone"]
    process.environment = EngineEnvironment.make(base: ProcessInfo.processInfo.environment, keys: nil)
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("apps-in-drive-brew-\(UUID().uuidString).log")
    FileManager.default.createFile(atPath: log.path, contents: nil)
    guard let handle = try? FileHandle(forWritingTo: log) else { return String(localized: "Could not start Homebrew.") }
    process.standardError = handle
    process.standardOutput = handle
    return await withCheckedContinuation { continuation in
      process.terminationHandler = { finished in
        try? handle.close()
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: log)
        let last = text.split(separator: "\n").last.map(String.init) ?? String(localized: "Homebrew stopped.")
        continuation.resume(returning: finished.terminationStatus == 0 ? nil : last)
      }
      do { try process.run() } catch { continuation.resume(returning: error.localizedDescription) }
    }
  }

  func importFromRclone(remote: String) async -> RcloneImportOutcome {
    guard Rclone.path != nil else { return .noRclone }
    guard let dump = try? await Rclone.output(["config", "dump"]) else { return .unreadable }
    return RcloneImport.lookup(named: remote, inDump: Data(dump.utf8))
  }

  func deleteRcloneRemote(_ remote: String) async -> Bool {
    do {
      _ = try await Rclone.output(["config", "delete", remote])
      return true
    } catch {
      return false
    }
  }

  private func notePause(_ line: String, key: String) -> Bool {
    switch TransferPause.change(in: line) {
    case .paused(let reason)?:
      transferPauses[key] = reason
      notifyPauseLater(key)
    case .resumed?: transferPauses[key] = nil
    case nil: return false
    }
    return true
  }

  private func notifyPauseLater(_ key: String) {
    guard !pauseNotified.contains(key), let started = startedAt[key] else { return }
    Task {
      try? await Task.sleep(for: .seconds(TransferPause.notifyAfterSeconds))
      guard startedAt[key] == started, let reason = transferPauses[key], !pauseNotified.contains(key),
        let task = taskTitle(key)
      else { return }
      pauseNotified.insert(key)
      if !Notifier.appIsInFront {
        let note = reason.notification(task: task.title)
        notifier.post(id: key, title: note.title, body: note.body, thread: task.app)
      }
    }
  }

  private func taskTitle(_ key: String) -> (title: String, app: String)? {
    let app = apps.first { $0.name == key }?.displayName ?? key
    switch activities[key] {
    case .opening(false, _, let label)?: return (LaunchActivity.title(app: app, label: label), app)
    case .opening(true, _, _)?: return nil
    case .moving(_, let appName, _)?: return (String(localized: "Moving \(appName) to the drive"), appName)
    case .relocating(let progress)?: return (String(localized: "Moving \(progress.appName) to \(progress.to)"), progress.appName)
    case .working(let label, _, _)?: return (label.trimmingCharacters(in: CharacterSet(charactersIn: "…")), app)
    case .waiting?, nil: return nil
    }
  }

  private func perform(
    _ app: DriveApp, label: String, done: String, failed: String, _ arguments: [String], quiet: Bool = false,
    onSuccess: ((String?) -> Void)? = nil
  ) {
    let key = app.name
    guard activities[key] == nil else { return }
    start(key, .working(label: label, detail: nil))
    writeKinds[key] = RunningWrite.Kind(arguments: arguments)
    if CheckActivity.canStop(arguments: arguments) { stoppableWork.insert(key) }
    let retry: @MainActor () async -> Void = {
      self.perform(app, label: label, done: done, failed: failed, arguments, quiet: quiet, onSuccess: onSuccess)
    }
    workTasks[key] = Task {
      var last: String?
      var download = DownloadProgress()
      do {
        for try await line in taskLines(arguments, key: key) {
          if notePause(line, key: key) {
            if line == "@resumed" { download.restartEstimate() }
            continue
          }
          if let waiting = WaitingForApp(line: line) {
            wait(for: waiting, key: key, app: app.displayName)
          } else if download.read(line) {
            speeds.remember(download.bytesPerSecond, .download, drive: app.drive)
            activities[key] = .working(label: label, detail: nil, download: download)
          } else if !line.hasPrefix("@") {
            last = line
            if let fraction = download.fraction, fraction >= 1 { download = DownloadProgress() }
            activities[key] = .working(
              label: label, detail: Self.readable(line), download: download.fraction == nil ? nil : download)
          }
        }
        if stopRequests[key] != nil { throw CancellationError() }
        silentRetries.ended(key)
        onSuccess?(last)
        finish(key, app: app.displayName, appID: app.name, title: done, text: last.map(Self.readable) ?? "", outcome: .done,
          quiet: quiet)
      } catch where stopRequests[key] == nil {
        if !retriesSilently(error, key: key, retry) {
          report(error, app: app, retry: retry)
          finish(key, app: app.displayName, appID: app.name, title: failed, text: describe(error, app: app.displayName),
            outcome: .failed, details: details(error), retry: retry, quiet: quiet)
        }
      } catch {}
      if stopRequests.removeValue(forKey: key) != nil {
        let end = CheckActivity.stopped(app: app.displayName, arguments: arguments)
        finish(key, app: app.displayName, appID: app.name, title: end.title, text: end.text, outcome: .stopped,
          retry: retry, againTitle: String(localized: "Check again"))
      }
      writeKinds[key] = nil
      stoppableWork.remove(key)
      transferWork.remove(key)
      workTasks[key] = nil
      activities[key] = nil
      await Task { await self.refresh() }.value
    }
  }

  private func wait(for waiting: WaitingForApp, key: String, app: String) {
    activities[key] = .working(label: waiting.label, detail: waiting.detail(app: app))
    let note = waiting.notification(app: app)
    needsYou[key] = note.title
    AccessibilityNotification.Announcement("\(note.title). \(note.body)").post()
    if !Notifier.appIsInFront, !replaying.contains(key) {
      notifier.post(id: key, title: note.title, body: note.body, thread: app, category: NotificationActions.needsYou, sound: true)
    }
  }

  private func updateSleepGuard() {
    let transfers = activities.filter { isTransfer($0.value, key: $0.key) }.count
    let needed = KeepAwake.isNeeded(transfers: transfers, onPower: transfers > 0 && KeepAwake.isOnPower)
    sleepGuard.hold(needed, reason: String(localized: "Apps in Drive is moving data to or from the drive"))
    if keepsMacAwake != sleepGuard.isHeld { keepsMacAwake = sleepGuard.isHeld }
  }

  private func isTransfer(_ activity: Activity, key: String) -> Bool {
    switch activity {
    case .opening(_, let download, _): BackgroundDownload.isRunning(download)
    case .moving, .relocating: true
    case .working: writeKinds[key] != nil || stoppableWork.contains(key)
    case .waiting: false
    }
  }

  private var transferRunning: Bool {
    activities.contains { key, activity in
      switch activity {
      case .moving, .relocating: true
      case .opening(false, let download, _): BackgroundDownload.isRunning(download)
      case .working: transferWork.contains(key)
      case .opening, .waiting: false
      }
    }
  }

  private func runOrQueue(_ key: String, title: String, appName: String, _ start: @escaping @MainActor () -> Void) {
    guard transferQueue.mustWait(busy: transferRunning) else { return start() }
    transferQueue.add(key)
    queuedStarts[key] = start
    startedAt[key] = Date()
    activities[key] = .waiting(title: title, appName: appName)
  }

  var waitingTransfers: [(key: String, title: String)] {
    transferQueue.order.compactMap { key in
      if case .waiting(let title, _)? = activities[key] { (key, title) } else { nil }
    }
  }

  func removeWaiting(_ key: String) {
    transferQueue.remove(key)
    queuedStarts[key] = nil
    if case .waiting? = activities[key] { activities[key] = nil }
  }

  private func scheduleNextTransfer() {
    guard !startingNext, !transferQueue.order.isEmpty, !transferRunning else { return }
    startingNext = true
    Task {
      startingNext = false
      guard let key = transferQueue.next(busy: transferRunning), let start = queuedStarts.removeValue(forKey: key) else {
        return
      }
      activities[key] = nil
      start()
    }
  }

  private func start(_ key: String, _ activity: Activity) {
    rowProblems[Self.rowID(drive: key)] = nil
    pauseNotified.remove(key)
    activities[key] = activity
    startedAt[key] = Date()
    notifier.askOnce()
  }

  private func describe(_ error: Error, app: String?) -> String {
    (error as? EngineError)?.text(app: app, names: Dictionary(apps.map { ($0.name, $0.displayName) }) { first, _ in first })
      ?? error.localizedDescription
  }

  private func details(_ error: Error) -> String? {
    (error as? EngineError)?.details ?? (error as? KeychainError)?.details
  }

  private func report(_ error: Error, app: DriveApp?, retry: (@MainActor () async -> Void)? = nil) {
    let engineError = error as? EngineError
    let found = Problem(
      text: describe(error, app: app?.displayName), code: engineError?.code, app: app?.name,
      details: engineError?.details, retry: retry, reveal: engineError.flatMap(EngineMessage.revealPath).map(Self.revealable))
    if let app { rowProblems[Self.rowID(drive: app.name)] = found } else { problem = found }
  }

  private static let migrationBlocked = EngineError(message: "", code: "legacy.migrate-blocked")

  private func finishMigration() async {
    do {
      _ = try await engine.output(["migrate"])
      if problem?.code == Self.migrationBlocked.code { problem = nil }
    } catch {
      report(error, app: nil, retry: finishMigration)
    }
    await refresh()
  }

  static func rowID(drive name: String) -> String { "drive:\(name)" }

  private static func revealable(_ path: String) -> URL {
    let url = URL(fileURLWithPath: path)
    return (try? url.checkResourceIsReachable()) == true ? url : url.deletingLastPathComponent()
  }

  static func rowID(installed url: URL) -> String { "mac:\(url.path)" }

  private func finish(
    _ key: String, app: String, appID: String? = nil, title: String, text: String, outcome: FinishedTask.Outcome,
    details: String? = nil, recorded: Bool = true, retry: (@MainActor () async -> Void)? = nil,
    againTitle: String? = nil, offersShow: Bool = true, quiet: Bool = false
  ) {
    guard !replaying.contains(key) else { return }
    let now = Date()
    try? speeds.save(to: home.appendingPathComponent("drive-speeds.json"))
    let seconds = Int(now.timeIntervalSince(startedAt.removeValue(forKey: key) ?? now))
    if outcome == .done, let appID {
      if problem?.app == appID { problem = nil }
      rowProblems[Self.rowID(drive: appID)] = nil
    }
    guard recorded, outcome != .done || seconds >= 2 else { return }
    let task = FinishedTask(
      appName: app, appID: appID, title: title, text: text, outcome: outcome, endedAt: now, seconds: seconds,
      details: details, againTitle: againTitle)
    if let retry { retries[task.id] = retry }
    log.add(task, now: now)
    saveLog()
    AccessibilityNotification.Announcement("\(title). \(text)").post()
    if NotificationRule.shouldNotify(outcome, seconds: seconds, inFront: Notifier.appIsInFront, quiet: quiet) {
      notifier.post(
        id: key, title: title, body: text, thread: app, taskID: task.id,
        category: NotificationActions.category(outcome: outcome, hasApp: appID != nil && offersShow, canRetry: retry != nil))
    }
  }

  func markActivitySeen() {
    guard log.hasUnseenFailure else { return }
    log.markSeen()
    saveLog()
  }

  func retry(_ task: FinishedTask) {
    guard let retry = retries.removeValue(forKey: task.id) else { return }
    Task { await retry() }
  }

  func clearFinished() {
    retries = [:]
    log.clear()
    saveLog()
  }

  private func saveLog() {
    try? log.save(to: home.appendingPathComponent("activity.json"))
  }

  private func saveIcon(_ image: NSImage, name: String) {
    let dir = home.appendingPathComponent("icons")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { return }
    try? png.write(to: dir.appendingPathComponent("\(name).png"))
  }
}

enum AppsInDriveHome {
  static let url = HomeFolder.url(
    environment: ProcessInfo.processInfo.environment, userHome: FileManager.default.homeDirectoryForCurrentUser)

  static var script: URL {
    if let override = ProcessInfo.processInfo.environment["APPS_IN_DRIVE_BIN"] { return URL(fileURLWithPath: override) }
    return Bundle.main.url(forResource: "apps-in-drive", withExtension: nil) ?? URL(fileURLWithPath: "/usr/local/bin/apps-in-drive")
  }
}

enum Rclone {
  static var path: String? {
    ["/opt/homebrew/bin/rclone", "/usr/local/bin/rclone"].first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func output(_ arguments: [String]) async throws -> String {
    guard let path else { throw EngineError(message: "rclone not found: install it with \"brew install rclone\"") }
    return try await Task.detached {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = arguments
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      try process.run()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { throw EngineError(message: "rclone \(arguments.first ?? "") failed") }
      return String(decoding: data, as: UTF8.self)
    }.value
  }
}
