import Foundation

public enum AppAction: Hashable, Sendable {
  case launch, showInfo, check, fullCheck, update, keepChanges, rollback, eject, freeUpSpace, keepWhole
  case chooseLauncher, openDirectly, moveToDrive, moveToOtherDrive, uninstall, showInFinder, repairLink
}

public struct AppMenuItem: Equatable, Sendable {
  public let action: AppAction
  public let title: String
  public let isEnabled: Bool
  public let isOn: Bool?

  public init(_ action: AppAction, _ title: String, enabled: Bool, isOn: Bool? = nil) {
    self.action = action
    self.title = title
    self.isEnabled = enabled
    self.isOn = isOn
  }
}

public enum AppMenu {
  public static func sections(
    for item: LibraryApp?, isBusy: Bool, moveBlocker: String?, otherDrive: OtherDrive = .none,
    runsFromImage: Bool = false
  ) -> [[AppMenuItem]] {
    guard let item else {
      return [[AppMenuItem(.launch, String(localized: "Open"), enabled: false), AppMenuItem(.showInfo, String(localized: "Show Info"), enabled: false)]]
    }
    let free = !isBusy && item.place != .moving
    let installed = item.installed
    guard let app = item.drive else {
      return [
        [
          AppMenuItem(.launch, String(localized: "Open \(item.name)"), enabled: free && installed != nil),
          AppMenuItem(.showInfo, String(localized: "Show Info"), enabled: false),
        ],
        [
          AppMenuItem(.moveToDrive, String(localized: "Move App to Drive…"), enabled: free && moveBlocker == nil),
          AppMenuItem(.showInFinder, String(localized: "Show in Finder"), enabled: installed != nil),
        ],
      ]
    }
    let open = app.isMounted
    var checks: [AppMenuItem] = []
    if app.hasFingerprint {
      let check = open ? String(localized: "Check the Image (Quit \(app.displayName) First)") : String(localized: "Check the Image")
      checks.append(AppMenuItem(.check, check, enabled: free && !open))
    }
    let fullCheck = open ? String(localized: "Full Check… (Quit \(app.displayName) First)") : String(localized: "Full Check…")
    checks.append(AppMenuItem(.fullCheck, fullCheck, enabled: free && !open))
    checks.append(AppMenuItem(.update, String(localized: "Update…"), enabled: free))
    checks.append(
      AppMenuItem(
        .keepChanges, String(localized: "Put This Mac's Changes on the Drive…"),
        enabled: free && LocalChanges.canKeep(shadowKB: app.shadowKB, isMounted: open)))
    if app.hasPreviousVersion {
      checks.append(AppMenuItem(.rollback, String(localized: "Roll Back to Previous Version…"), enabled: free && !open))
    }
    let eject = runsFromImage ? String(localized: "Eject (\(app.displayName) Is Open)") : String(localized: "Eject")
    checks.append(AppMenuItem(.eject, eject, enabled: free && open && !runsFromImage))
    checks.append(
      AppMenuItem(
        .freeUpSpace,
        open ? String(localized: "Free Up Space (Quit \(app.displayName) First)") : String(localized: "Free Up Space on This Mac"),
        enabled: free && !open))
    checks.append(AppMenuItem(.keepWhole, String(localized: "Keep the Whole App on This Mac"), enabled: free, isOn: app.keepsWholeApp))
    if otherDrive != .none {
      checks.append(AppMenuItem(.moveToOtherDrive, String(localized: "Move to Another Drive…"), enabled: free && otherDrive == .ready))
    }
    var launcher = [AppMenuItem(.chooseLauncher, String(localized: "Choose the App That Opens It…"), enabled: free)]
    if app.launcher != nil { launcher.append(AppMenuItem(.openDirectly, String(localized: "Open It Directly"), enabled: free)) }
    var place = [
      AppMenuItem(.moveToDrive, String(localized: "Move App to Drive…"), enabled: false),
      AppMenuItem(.uninstall, String(localized: "Uninstall from This Mac…"), enabled: free && installed != nil),
    ]
    if installed != nil { place.append(AppMenuItem(.showInFinder, String(localized: "Show in Finder"), enabled: true)) }
    return [
      [
        AppMenuItem(.launch, String(localized: "Open \(app.displayName)"), enabled: free),
        AppMenuItem(.showInfo, String(localized: "Show Info"), enabled: item.place != .moving),
      ],
      checks, launcher, place,
    ]
  }

  public static func runsFromImage(bundlePaths: [String], mountPoint: String) -> Bool {
    bundlePaths.contains { $0.hasPrefix(mountPoint + "/") }
  }
}

public enum AppAttention {
  public static func title(for app: DriveApp) -> String? {
    if app.failedCheck != nil { return String(localized: "Check of \(app.displayName) failed") }
    if let lock = app.writeLock, lock.state == .abandoned { return String(localized: "\(lock.holder) left \(app.displayName) locked") }
    if LocalChanges.looksLikeAnUpdate(shadowKB: app.shadowKB, isMounted: app.isMounted) {
      return String(localized: "\(app.displayName) changed \(Bytes.text(kb: app.shadowKB)) on this Mac")
    }
    return nil
  }
}

public struct MenuBarTask: Equatable, Sendable {
  public let key: String
  public let title: String
  public let subtitle: String?
  public let fraction: Double?
  public let secondsLeft: Int?

  public init(key: String, title: String, subtitle: String?, fraction: Double?, secondsLeft: Int?) {
    self.key = key
    self.title = title
    self.subtitle = subtitle
    self.fraction = fraction
    self.secondsLeft = secondsLeft
  }

  public static func moving(key: String, app: String, progress: MoveProgress) -> MenuBarTask {
    var parts = [String(localized: "Step \(progress.step.number) of \(MoveProgress.Step.allCases.count)")]
    if let fraction = progress.fraction { parts.append(String(localized: "\(Int(fraction * 100))%")) }
    if let seconds = progress.secondsLeft { parts.append(TimeLeft.text(seconds: seconds)) }
    return MenuBarTask(
      key: key, title: String(localized: "Moving \(app) to the drive"), subtitle: parts.joined(separator: " · "),
      fraction: progress.fraction, secondsLeft: progress.secondsLeft)
  }

  public static func relocating(key: String, progress: DriveMoveProgress) -> MenuBarTask {
    var parts = [String(localized: "Step \(progress.step.number) of \(DriveMoveProgress.Step.allCases.count)")]
    if let fraction = progress.fraction { parts.append(String(localized: "\(Int(fraction * 100))%")) }
    return MenuBarTask(
      key: key, title: String(localized: "Moving \(progress.appName) to \(progress.to)"),
      subtitle: parts.joined(separator: " · "),
      fraction: progress.fraction, secondsLeft: nil)
  }

  public static func opening(key: String, app: String, label: String?, download: DownloadProgress?) -> MenuBarTask {
    let subtitle = download.flatMap { download -> String? in
      guard download.totalBytes > 0 else { return nil }
      let left = TimeLeft.text(seconds: LaunchActivity.secondsLeft(download: download, label: label))
      guard LaunchActivity.isFirstLaunch(label) else {
        return String(localized: "\(Bytes.text(download.doneBytes)) of \(Bytes.text(download.totalBytes)) · \(left)")
      }
      if download.doneBytes >= download.totalBytes {
        return String(localized: "Step 2 of 2 · macOS checks the app and opens it")
      }
      let percent = Int((download.fraction ?? 0) * 100)
      return String(localized: "Step 1 of 2 · \(percent)% · \(left)")
    }
    return MenuBarTask(
      key: key, title: LaunchActivity.title(app: app, label: label), subtitle: subtitle, fraction: download?.fraction,
      secondsLeft: LaunchActivity.secondsLeft(download: download, label: label))
  }

  public static func working(key: String, label: String, download: DownloadProgress? = nil) -> MenuBarTask {
    let fraction = download?.fraction
    let subtitle = download.flatMap { download -> String? in
      guard fraction != nil else { return nil }
      let sizes = String(localized: "\(Bytes.text(download.doneBytes)) of \(Bytes.text(download.totalBytes))")
      guard let seconds = download.secondsLeft else { return sizes }
      return "\(sizes) · \(TimeLeft.text(seconds: seconds))"
    }
    return MenuBarTask(
      key: key, title: label.hasSuffix("…") ? String(label.dropLast()) : label, subtitle: subtitle,
      fraction: fraction, secondsLeft: fraction == nil ? nil : download?.secondsLeft)
  }
}

public struct MenuBarAlert: Hashable, Sendable {
  public let title: String
  public let rowID: String?

  public init(title: String, rowID: String?) {
    self.title = title
    self.rowID = rowID
  }

  public var driveName: String? {
    guard let rowID, rowID.hasPrefix(Self.drivePrefix) else { return nil }
    return String(rowID.dropFirst(Self.drivePrefix.count))
  }

  public static let drivePrefix = "drive:"

  static func problem(rowID: String, apps: [DriveApp]) -> MenuBarAlert {
    let name: String
    if rowID.hasPrefix(drivePrefix) {
      let driveName = String(rowID.dropFirst(drivePrefix.count))
      name = apps.first { $0.name == driveName }?.displayName ?? driveName
    } else {
      name = URL(fileURLWithPath: String(rowID.drop { $0 != ":" }.dropFirst())).deletingPathExtension().lastPathComponent
    }
    return MenuBarAlert(title: String(localized: "\(name) needs attention"), rowID: rowID)
  }
}

public struct MenuBarMenu: Equatable, Sendable {
  public enum State: Equatable, Sendable { case noDrive, unreachable, noApps, apps }

  public enum Icon: String, Sendable {
    case idle = "externaldrive"
    case inUse = "externaldrive.fill"
    case attention = "externaldrive.trianglebadge.exclamationmark"
  }

  public static let launchCount = 8

  public let state: State
  public let inProgress: [MenuBarTask]
  public let attention: [MenuBarAlert]
  public let inUse: [DriveApp]
  public let launch: [DriveApp]
  public let allApps: [DriveApp]
  public let busy: [String: String]
  public let icon: Icon
  public let percent: Int?

  public static func make(
    apps: [DriveApp], tasks: [MenuBarTask], unseenFailure: FinishedTask?, hasNoDrive: Bool, isUnreachable: Bool,
    unreachableDrives: Set<String> = [], problemRows: [String] = [], needsYou: [MenuBarAlert] = []
  ) -> MenuBarMenu {
    let byName = { (a: DriveApp, b: DriveApp) in
      a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
    }
    let inUse = apps.filter(\.isMounted).sorted(by: byName)
    let launchable = apps.filter {
      !$0.isMounted && (!isUnreachable || $0.keepsWholeApp) && !unreachableDrives.contains($0.drive)
    }
    let recent = launchable.sorted { a, b in
      switch (a.lastUsed, b.lastUsed) {
      case let (x?, y?) where x != y: x > y
      case (.some, nil): true
      case (nil, .some): false
      default: byName(a, b)
      }
    }
    var attention = needsYou
    attention += unseenFailure.map { task in
      [MenuBarAlert(title: task.title, rowID: task.appID.map { MenuBarAlert.drivePrefix + $0 })]
    } ?? []
    attention += apps.sorted(by: byName).compactMap { app in
      AppAttention.title(for: app).map { MenuBarAlert(title: $0, rowID: MenuBarAlert.drivePrefix + app.name) }
    }
    let listed = Set(attention.compactMap(\.rowID))
    attention += Set(problemRows).subtracting(listed).map { MenuBarAlert.problem(rowID: $0, apps: apps) }
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    let state: State =
      hasNoDrive ? .noDrive : isUnreachable ? .unreachable : apps.isEmpty ? .noApps : .apps
    let icon: Icon = !attention.isEmpty || isUnreachable ? .attention : inUse.isEmpty ? .idle : .inUse
    let lead = tasks.filter { $0.fraction != nil }.max { ($0.secondsLeft ?? -1) < ($1.secondsLeft ?? -1) }
    return MenuBarMenu(
      state: state, inProgress: tasks, attention: attention, inUse: inUse,
      launch: Array(recent.prefix(launchCount)),
      allApps: launchable.count > launchCount ? launchable.sorted(by: byName) : [],
      busy: Dictionary(tasks.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first }),
      icon: icon, percent: lead?.fraction.map { Int($0 * 100) })
  }
}

public struct DockMenuItem: Equatable, Sendable {
  public let title: String
  public let subtitle: String?
  public let appName: String?
  public let isEnabled: Bool
  public let submenu: [DockMenuItem]
}

extension MenuBarMenu {
  public var dockItems: [DockMenuItem] {
    let item = { (app: DriveApp) -> DockMenuItem in
      let task = busy[app.name]
      let kept = state == .unreachable && app.keepsWholeApp ? String(localized: "Kept on this Mac") : nil
      return DockMenuItem(title: app.displayName, subtitle: task ?? kept, appName: app.name, isEnabled: task == nil, submenu: [])
    }
    let all = allApps.isEmpty
      ? []
      : [DockMenuItem(title: String(localized: "All Apps"), subtitle: nil, appName: nil, isEnabled: true, submenu: allApps.map(item))]
    return launch.map(item) + all
  }
}

public enum Diagnostics {
  public static let logLines = 50
  private static let removed = "‹removed›"
  private static let patterns = [
    "\\b[0-9a-f]{32}\\b", "\\b(AKIA|ASIA)[0-9A-Z]{16}\\b", "\\b[A-Za-z0-9/+=]{40,}\\b",
  ]

  public static func redact(_ line: String, secrets: [String], home: String? = nil) -> String {
    var clean = line
    if let home, home.count > 1 {
      clean = clean.replacingOccurrences(
        of: NSRegularExpression.escapedPattern(for: home) + "(?![A-Za-z0-9._-])", with: "~", options: .regularExpression)
    }
    for secret in secrets where secret.count >= 3 {
      clean = clean.replacingOccurrences(of: secret, with: removed)
    }
    for pattern in patterns {
      clean = clean.replacingOccurrences(of: pattern, with: removed, options: .regularExpression)
    }
    return clean
  }

  public static func secrets(driveLocations: [String]) -> [String] {
    driveLocations.filter { !$0.hasPrefix("/") }.flatMap { location in
      location.split(whereSeparator: { $0 == ":" || $0 == "/" }).map(String.init)
    }
  }

  public static func text(
    appVersion: String, system: String, provider: String, appCount: Int, log: [String],
    failures: [FinishedTask] = [], secrets: [String], home: String? = nil
  ) -> String {
    let header = [
      "Apps in Drive \(appVersion)", system, "Drive: \(provider), \(appCount) app\(appCount == 1 ? "" : "s")",
    ]
    var engine: [String] = []
    for task in failures where task.outcome == .failed {
      let lines = [task.title] + (task.details ?? "").split(separator: "\n").map(String.init)
      guard engine.count + lines.count <= logLines else { break }
      engine += lines
    }
    let engineSection = engine.isEmpty ? [] : ["Engine lines of the last failed tasks:"] + engine
    let logSection = ["Last \(logLines) lines of the drive log:"] + log.suffix(logLines)
    return (header + (engineSection + logSection).map { redact($0, secrets: secrets, home: home) }).joined(separator: "\n")
  }
}

public struct RowButton: Equatable, Sendable {
  public let action: AppAction
  public let title: String
  public let spokenTitle: String

  public static func `for`(_ item: LibraryApp) -> RowButton? {
    switch item.place {
    case .moving: return nil
    case .mac:
      return RowButton(
        action: .moveToDrive, title: String(localized: "Move to the drive…"),
        spokenTitle: String(localized: "Move \(item.name) to the drive"))
    case .drive, .both:
      guard let app = item.drive else { return nil }
      return self.for(app, name: item.name, hasOriginal: item.installed != nil)
    }
  }

  public static func `for`(_ app: DriveApp, name: String, hasOriginal: Bool) -> RowButton {
    if !hasOriginal {
      return RowButton(action: .launch, title: String(localized: "Open"), spokenTitle: String(localized: "Open \(name)"))
    }
    if app.lastCheck != nil && app.failedCheck == nil {
      return RowButton(
        action: .uninstall, title: String(localized: "Remove the original…"),
        spokenTitle: String(localized: "Remove the original of \(name)"))
    }
    return RowButton(
      action: app.hasFingerprint ? .check : .fullCheck, title: String(localized: "Check the copy"),
      spokenTitle: String(localized: "Check the copy of \(name)"))
  }

  public func isEnabled(in sections: [[AppMenuItem]]) -> Bool {
    sections.joined().first { $0.action == action }?.isEnabled == true
  }
}
