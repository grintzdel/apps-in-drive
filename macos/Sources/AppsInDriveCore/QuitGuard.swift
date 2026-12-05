import Foundation

public struct RunningWrite: Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case move, relocate, keepChanges, update, rollback, remove

    public init?(arguments: [String]) {
      var words = arguments[...]
      if words.first == "--drive" { words = words.dropFirst(2) }
      switch words.first {
      case "pack": self = .move
      case "move" where words.contains("--to"): self = .relocate
      case "keep-changes": self = .keepChanges
      case "rollback": self = .rollback
      case "remove": self = .remove
      case "run" where words.contains("--update"): self = .update
      default: return nil
      }
    }
  }

  public let appName: String
  public let kind: Kind

  public init(appName: String, kind: Kind) {
    self.appName = appName
    self.kind = kind
  }

  var phrase: String {
    switch kind {
    case .move: String(localized: "\(appName) moves to the drive")
    case .relocate: String(localized: "\(appName) moves to another drive")
    case .keepChanges: String(localized: "the changes of \(appName) go to the drive")
    case .update: String(localized: "\(appName) updates on the drive")
    case .rollback: String(localized: "\(appName) rolls back")
    case .remove: String(localized: "\(appName) is removed from the drive")
    }
  }
}

public struct QuitAlert: Equatable, Sendable {
  public let title: String
  public let text: String
}

public enum QuitGuard {
  public static func alert(for writes: [RunningWrite]) -> QuitAlert? {
    guard let first = writes.first else { return nil }
    if writes.count == 1 {
      return QuitAlert(
        title: String(localized: "Quit while \(first.phrase)?"),
        text: String(localized: "Quitting now stops it partway, and you will have to start it again. Quit when done closes Apps in Drive as soon as it ends."))
    }
    let names = ListFormatter.localizedString(byJoining: writes.map(\.appName).sorted())
    return QuitAlert(
      title: String(localized: "Quit while \(writes.count) tasks write to the drive?"),
      text: String(localized: "\(names) are still being written to the drive. Quitting now stops them partway, and you will have to start them again. Quit when done closes Apps in Drive as soon as they end."))
  }
}
