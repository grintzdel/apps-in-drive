import Foundation

public enum CheckActivity {
  public static func canStop(arguments: [String]) -> Bool { arguments.first == "verify" }

  public static func stopped(app: String, arguments: [String]) -> (title: String, text: String) {
    arguments.contains("--deep")
      ? (
        String(localized: "Full check of \(app) stopped"),
        String(localized: "What was downloaded stays on this Mac, and nothing changed on the drive. Check it again when you like.")
      )
      : (
        String(localized: "Check of \(app) stopped"),
        String(localized: "Nothing changed on the drive. Check it again when you like.")
      )
  }
}

public enum NotificationAction: String, Sendable {
  case show, tryAgain

  public var title: String {
    switch self {
    case .show: String(localized: "Show")
    case .tryAgain: String(localized: "Try again")
    }
  }
}

public struct NotificationCategory: Equatable, Sendable {
  public let id: String
  public let actions: [NotificationAction]
}

public enum NotificationActions {
  public static let all = [
    NotificationCategory(id: "show", actions: [.show]),
    NotificationCategory(id: "retry", actions: [.tryAgain]),
    NotificationCategory(id: "retry-show", actions: [.tryAgain, .show]),
  ]

  public static func category(outcome: FinishedTask.Outcome, hasApp: Bool, canRetry: Bool) -> NotificationCategory? {
    let retry = outcome == .failed && canRetry
    switch (retry, hasApp) {
    case (true, true): return all[2]
    case (true, false): return all[1]
    case (false, true): return all[0]
    case (false, false): return nil
    }
  }
}
