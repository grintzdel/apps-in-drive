import Foundation

public enum ResumedTask: Equatable, Sendable {
  case launch(name: String, launcherIsOpen: Bool, direct: Bool)
  case update(name: String)
  case move(name: String, target: String, retry: MoveRetry)
  case check(name: String, deep: Bool, against: String?)
  case keepChanges(name: String)
  case rollback(name: String)
  case freeUp(name: String)
  case keepWhole(name: String, Bool)
  case other(name: String)

  public init?(arguments: [String]) {
    var target = DriveInfo.mainID
    var args = arguments
    if args.first == "--drive", args.count > 2 {
      target = args[1]
      args.removeFirst(2)
    }
    guard let verb = args.first else { return nil }
    if verb == "pack" {
      guard let at = args.firstIndex(of: "--name"), at + 1 < args.count else { return nil }
      let retry: MoveRetry =
        args.contains("--check-upload") ? .checkingUpload
        : args.contains("--replace") ? .replacingCopy
        : args.contains("--remove-leftover") ? .removingLeftover : .again
      self = .move(name: args[at + 1], target: target, retry: retry)
      return
    }
    guard args.count > 1, !args[1].hasPrefix("-") else { return nil }
    let name = args[1]
    switch verb {
    case "run" where args.contains("--update"): self = .update(name: name)
    case "run": self = .launch(name: name, launcherIsOpen: args.contains("--attach"), direct: args.contains("--direct"))
    case "verify":
      let against = args.firstIndex(of: "--against").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
      self = .check(name: name, deep: args.contains("--deep"), against: against)
    case "keep-changes": self = .keepChanges(name: name)
    case "rollback": self = .rollback(name: name)
    case "evict": self = .freeUp(name: name)
    case "set" where args.count > 3 && args[2] == "cache": self = .keepWhole(name: name, args[3] == "all")
    default: self = .other(name: name)
    }
  }
}
