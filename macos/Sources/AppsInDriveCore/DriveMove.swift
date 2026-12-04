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

  public init(appName: String, from: String, to: String) {
    self.appName = appName
    self.from = from
    self.to = to
  }

  public func title(_ step: Step) -> String {
    switch step {
    case .copy: "Copying to \(to)"
    case .check: "Checking the copy on \(to)"
    case .switch: "Switching \(appName) to \(to)"
    case .remove: "Removing the copy on \(from)"
    }
  }

  public var stepLine: String { "Step \(step.number) of \(Step.allCases.count) · \(title(step))" }

  public mutating func read(_ line: String) {
    if line.hasPrefix("@") {
      if let next = Step(rawValue: String(line.dropFirst())) {
        step = next
        fraction = nil
      }
    } else if step == .copy, let value = RcloneProgress.fraction(in: line) {
      fraction = value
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
    drives.map { DriveMoveTarget(drive: $0, reason: unreachable.contains($0.id) ? "Does not answer" : nil) }
  }

  public static func firstChoice(_ targets: [DriveMoveTarget]) -> String? {
    targets.first { $0.reason == nil }?.drive.id
  }

  public static func blocker(_ app: DriveApp, targets: [DriveMoveTarget]) -> String? {
    if app.isMounted { return "Quit \(app.displayName) first." }
    if app.shadowKB > 0 { return "Put this Mac's changes on the drive first, or roll them back." }
    if !targets.contains(where: { $0.reason == nil }) { return "No other drive answers." }
    return nil
  }

  public static func failure(
    at step: DriveMoveProgress.Step, appName: String, from: String, to: String
  ) -> DriveMoveFailure {
    switch step {
    case .remove:
      DriveMoveFailure(
        title: "\(appName) is on \(to)", text: "Its old copy on \(from) could not be removed. Nothing is lost.",
        retryTitle: "Remove the old copy", canDropCopy: false, dropTitle: "")
    case .switch:
      DriveMoveFailure(
        title: "Moving \(appName) stopped", text: "The copy on \(to) is checked. Try again to finish the move.",
        retryTitle: "Try again", canDropCopy: false, dropTitle: "")
    case .copy, .check:
      DriveMoveFailure(
        title: "Moving \(appName) stopped", text: "\(appName) stays on \(from) and opens from there as before.",
        retryTitle: "Try again", canDropCopy: true, dropTitle: "Remove the copy on \(to)")
    }
  }
}
