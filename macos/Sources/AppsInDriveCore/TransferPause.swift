import Foundation

public enum TransferPause: String, Equatable, Sendable {
  case offline, unreachable

  public enum Change: Equatable, Sendable {
    case paused(TransferPause)
    case resumed
  }

  public static func change(in line: String) -> Change? {
    if line == "@resumed" { return .resumed }
    guard line == "@paused" || line.hasPrefix("@paused ") else { return nil }
    let reason = line.split(separator: " ").first { $0.hasPrefix("reason=") }.map { String($0.dropFirst("reason=".count)) }
    return .paused(reason.flatMap(TransferPause.init(rawValue:)) ?? .unreachable)
  }

  public var title: String {
    switch self {
    case .offline: String(localized: "Paused: this Mac is offline")
    case .unreachable: String(localized: "Paused: the drive does not answer")
    }
  }

  public var text: String {
    switch self {
    case .offline: String(localized: "The transfer resumes by itself once the network is back.")
    case .unreachable: String(localized: "The transfer resumes by itself once the drive answers again.")
    }
  }

  public static let notifyAfterSeconds = 120

  public func notification(task: String) -> (title: String, body: String) {
    let body =
      switch self {
      case .offline: String(localized: "This Mac is offline. It goes on by itself once the network is back.")
      case .unreachable: String(localized: "The drive does not answer. It goes on by itself once it answers.")
      }
    return (String(localized: "\(task) is paused"), body)
  }

  public var longState: String {
    switch self {
    case .offline: String(localized: "Paused until the network is back")
    case .unreachable: String(localized: "Paused until the drive answers")
    }
  }

  public var state: String {
    switch self {
    case .offline: String(localized: "paused until the network is back")
    case .unreachable: String(localized: "paused until the drive answers")
    }
  }

  public var symbol: String {
    switch self {
    case .offline: "wifi.slash"
    case .unreachable: "pause.circle"
    }
  }
}
