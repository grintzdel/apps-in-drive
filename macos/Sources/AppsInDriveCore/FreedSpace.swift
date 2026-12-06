import Foundation

public struct FreedSpace: Equatable, Sendable {
  public let kb: Int64
  public let leftKB: Int64

  public init(kb: Int64, leftKB: Int64) {
    self.kb = kb
    self.leftKB = leftKB
  }

  public init?(line: String) {
    guard line.hasPrefix("@freed ") else { return nil }
    var fields: [String: Int64] = [:]
    for field in line.dropFirst("@freed ".count).split(separator: " ") {
      let parts = field.split(separator: "=", maxSplits: 1)
      guard parts.count == 2, let value = Int64(parts[1]) else { return nil }
      fields[String(parts[0])] = value
    }
    guard let kb = fields["kb"], let left = fields["left"] else { return nil }
    self.init(kb: kb, leftKB: left)
  }

  public func text(app: String) -> String {
    let freed = String(localized: "\(Bytes.text(kb: kb)) freed on this Mac.")
    guard leftKB > 0 else { return freed }
    let left = Bytes.text(kb: leftKB)
    return freed + " "
      + String(
        localized:
          "\(left) of \(app) stays on this Mac because iCloud has not finished uploading it. Free up space again once iCloud is done.")
  }
}
