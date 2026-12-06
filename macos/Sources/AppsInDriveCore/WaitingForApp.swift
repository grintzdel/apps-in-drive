import Foundation

public struct WaitingForApp: Equatable, Sendable {
  public let other: String

  public init?(line: String) {
    let prefix = "@waiting app="
    guard line.hasPrefix(prefix) else { return nil }
    let value = String(line.dropFirst(prefix.count))
    let other = value.removingPercentEncoding ?? value
    guard !other.isEmpty else { return nil }
    self.other = other
  }

  public var label: String { String(localized: "Waiting for \(other) to quit") }

  public func detail(app: String) -> String {
    String(localized: "\(other) still uses the files of \(app). Quit it to finish.")
  }

  public func notification(app: String) -> (title: String, body: String) {
    (
      String(localized: "Quit \(other) so \(app) can finish"),
      String(localized: "\(app) goes on as soon as \(other) quits.")
    )
  }
}
