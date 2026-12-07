import Foundation

public enum MoveSheetCheck: Equatable, Sendable {
  case ready
  case noSpace(neededBytes: Int64, freeBytes: Int64)
  case leftover(bytes: Int64)

  public static let marginBytes: Int64 = 1_000_000_000

  public static func make(sizeBytes: Int64, freeBytes: Int64, leftoverBytes: Int64?) -> MoveSheetCheck {
    let needed = sizeBytes + marginBytes
    if freeBytes + (leftoverBytes ?? 0) <= needed { return .noSpace(neededBytes: needed, freeBytes: freeBytes) }
    if let leftoverBytes { return .leftover(bytes: leftoverBytes) }
    return .ready
  }

  public func message(app: String) -> String? {
    switch self {
    case .ready: nil
    case .noSpace(let needed, let free):
      String(
        localized:
          "\(app) needs \(Bytes.text(needed)) free on this Mac while it is prepared, and \(Bytes.text(free)) is free. Free up \(Bytes.text(needed - free)), then move it."
      )
    case .leftover(let bytes):
      String(
        localized:
          "An earlier move of \(app) did not finish and left \(Bytes.text(bytes)) of temporary files on this Mac. Remove them to move it again."
      )
    }
  }
}

public enum MoveNameField {
  public static func isOpen(chosen: Bool, problem: String?) -> Bool { chosen || problem != nil }
}
