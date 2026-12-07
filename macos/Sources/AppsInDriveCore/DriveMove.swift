import Foundation

public struct DriveMoveProgress: Equatable, Sendable {
  public enum Step: String, CaseIterable, Sendable {
    case copy, check, `switch`, remove

    public var number: Int { Step.allCases.firstIndex(of: self)! + 1 }
  }

  public let appName: String
  public let from: String
  public let to: String
  public private(set) var step: Step = .copy
  public private(set) var fraction: Double?
  public private(set) var transfer: DownloadProgress?
  private var sizeBytes: Int64 = 0

  public init(appName: String, from: String, to: String) {
    self.appName = appName
    self.from = from
    self.to = to
  }

  public func title(_ step: Step) -> String {
    switch step {
    case .copy: String(localized: "Copying to \(to)")
    case .check: String(localized: "Checking the copy on \(to)")
    case .switch: String(localized: "Switching \(appName) to \(to)")
    case .remove: String(localized: "Removing the copy on \(from)")
    }
  }

  public var stepLine: String { String(localized: "Step \(step.number) of \(Step.allCases.count) · \(title(step))") }

  public var secondsLeft: Int? {
    switch step {
    case .copy: transfer?.secondsLeft.map { $0 + CheckTime.onTheDrive(bytes: sizeBytes) }
    case .check: sizeBytes > 0 ? CheckTime.onTheDrive(bytes: sizeBytes) : nil
    case .switch, .remove: nil
    }
  }

  public mutating func read(_ line: String, at now: Date = Date()) {
    if line.hasPrefix("@") {
      if let next = Step(rawValue: String(line.dropFirst())) {
        step = next
        fraction = nil
        transfer = nil
      }
    } else if step == .copy, let value = RcloneProgress.fraction(in: line) {
      fraction = value
      if let bytes = RcloneProgress.bytes(in: line), bytes.total > 0 {
        var next = transfer ?? DownloadProgress()
        next.record(done: bytes.done, total: bytes.total, at: now)
        transfer = next
        sizeBytes = bytes.total
      }
    }
  }
}

public struct DriveMoveTarget: Equatable, Sendable {
  public let drive: DriveInfo
  public let reason: String?

  public init(drive: DriveInfo, reason: String?) {
    self.drive = drive
    self.reason = reason
  }
}

public struct DriveMoveFailure: Equatable, Sendable {
  public let title: String
  public let text: String
  public let retryTitle: String
  public let canDropCopy: Bool
  public let dropTitle: String
}

public enum OtherDrive: Equatable, Sendable {
  case none, ready
  case blocked(String)
}

public enum DriveMove {
  public static func targets(from current: String, drives: [DriveInfo], unreachable: Set<String>) -> [DriveMoveTarget] {
    packTargets(drives: drives.filter { $0.id != current }, unreachable: unreachable)
  }

  public static func packTargets(drives: [DriveInfo], unreachable: Set<String>) -> [DriveMoveTarget] {
    drives.map { DriveMoveTarget(drive: $0, reason: unreachable.contains($0.id) ? String(localized: "Does not answer") : nil) }
  }

  public static func firstChoice(_ targets: [DriveMoveTarget]) -> String? {
    targets.first { $0.reason == nil }?.drive.id
  }

  public static func blocker(_ app: DriveApp, targets: [DriveMoveTarget]) -> String? {
    if app.isMounted { return String(localized: "Quit \(app.displayName) first.") }
    if app.shadowKB > 0 { return String(localized: "Put this Mac's changes on the drive first, or roll them back.") }
    if !targets.contains(where: { $0.reason == nil }) { return String(localized: "No other drive answers.") }
    return nil
  }

  public static func failure(
    at step: DriveMoveProgress.Step, appName: String, from: String, to: String, code: String? = nil
  ) -> DriveMoveFailure {
    if let reason = refusal(code, appName: appName, from: from, to: to) {
      return DriveMoveFailure(
        title: String(localized: "Moving \(appName) did not start"), text: reason,
        retryTitle: String(localized: "Try again"), canDropCopy: false, dropTitle: "")
    }
    if code == "move.copy-mismatch" {
      return DriveMoveFailure(
        title: String(localized: "Moving \(appName) stopped"),
        text: String(localized: "The copy on \(to) does not match \(appName). \(appName) stays on \(from) and opens from there as before."),
        retryTitle: String(localized: "Try again"), canDropCopy: true, dropTitle: String(localized: "Remove the copy on \(to)"))
    }
    return switch step {
    case .remove:
      DriveMoveFailure(
        title: String(localized: "\(appName) is on \(to)"), text: String(localized: "Its old copy on \(from) could not be removed. Nothing is lost."),
        retryTitle: String(localized: "Remove the old copy"), canDropCopy: false, dropTitle: "")
    case .switch:
      DriveMoveFailure(
        title: String(localized: "Moving \(appName) stopped"), text: String(localized: "The copy on \(to) is checked. Try again to finish the move."),
        retryTitle: String(localized: "Try again"), canDropCopy: false, dropTitle: "")
    case .copy, .check:
      DriveMoveFailure(
        title: String(localized: "Moving \(appName) stopped"), text: String(localized: "\(appName) stays on \(from) and opens from there as before."),
        retryTitle: String(localized: "Try again"), canDropCopy: true, dropTitle: String(localized: "Remove the copy on \(to)"))
    }
  }
}

extension DriveMove {
  public enum CancelOutcome: Equatable, Sendable {
    case forget, finish, keep
  }

  public static func afterCancel(failedWith code: String?) -> CancelOutcome {
    switch code {
    case "move.not-under-way": .forget
    case "move.already-switched": .finish
    default: .keep
    }
  }

  private static func refusal(_ code: String?, appName: String, from: String, to: String) -> String? {
    switch code {
    case "move.no-drive": String(localized: "\(to) is no longer set up on this Mac.")
    case "move.already-there": String(localized: "\(appName) is already on \(to).")
    case "move.exists-there": String(localized: "\(to) already holds an app with the same name. Remove it there first.")
    case "move.same-storage": String(localized: "\(from) and \(to) use the same storage, so there is nothing to move.")
    case "move.drive-settings": String(localized: "\(to) has no usable settings. Fix them in Settings first.")
    case "move.unfinished":
      String(localized: "An earlier move of \(appName) to another drive did not finish. Try that move again, or remove its copy, first.")
    case "app.in-use": String(localized: "\(appName) is open. Quit it, then try again.")
    default: nil
    }
  }
}

public struct MoveJournal: Equatable, Sendable {
  public let from: String
  public let to: String
  public let step: DriveMoveProgress.Step
  public let pid: Int32?

  public init(from: String, to: String, step: DriveMoveProgress.Step, pid: Int32?) {
    self.from = from
    self.to = to
    self.step = step
    self.pid = pid
  }

  public static func parse(_ text: String) -> MoveJournal? {
    var values: [Substring: Substring] = [:]
    for line in text.split(separator: "\n") {
      guard let equals = line.firstIndex(of: "="), values[line[..<equals]] == nil else { continue }
      values[line[..<equals]] = line[line.index(after: equals)...]
    }
    guard let from = values["from"], let to = values["to"],
      let step = values["step"].flatMap({ DriveMoveProgress.Step(rawValue: String($0)) })
    else { return nil }
    return MoveJournal(from: String(from), to: String(to), step: step, pid: values["pid"].flatMap { Int32($0) })
  }

  public func hasStopped(isAlive: (Int32) -> Bool) -> Bool {
    pid.map { !isAlive($0) } ?? true
  }

  public func progress(appName: String, from fromName: String, to toName: String) -> DriveMoveProgress {
    var progress = DriveMoveProgress(appName: appName, from: fromName, to: toName)
    progress.read("@\(step.rawValue)")
    return progress
  }
}
