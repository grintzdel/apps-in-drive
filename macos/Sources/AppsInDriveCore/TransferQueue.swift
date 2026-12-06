import Foundation

public struct TransferQueue: Equatable, Sendable {
  public private(set) var order: [String] = []

  public init() {}

  public func mustWait(busy: Bool) -> Bool { busy || !order.isEmpty }

  public mutating func add(_ key: String) {
    if !order.contains(key) { order.append(key) }
  }

  public mutating func remove(_ key: String) { order.removeAll { $0 == key } }

  public mutating func next(busy: Bool) -> String? {
    guard !busy, !order.isEmpty else { return nil }
    return order.removeFirst()
  }

  public static func waitingText(after running: String?) -> String {
    guard let running else {
      return String(localized: "Starts once the transfer before it ends. One transfer runs at a time, so each gets the full speed.")
    }
    return String(localized: "Starts once “\(running)” ends. One transfer runs at a time, so each gets the full speed.")
  }

  public static var rowText: String { String(localized: "Waiting for the transfer before it") }
}
