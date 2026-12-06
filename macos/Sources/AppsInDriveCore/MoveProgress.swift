import Foundation

public struct MoveProgress: Equatable, Sendable {
  public enum Step: String, CaseIterable, Sendable {
    case copy, check, upload, verify

    public var number: Int { Step.allCases.firstIndex(of: self)! + 1 }

    public var title: String {
      switch self {
      case .copy: String(localized: "Copying the app into an image")
      case .check: String(localized: "Checking the copy")
      case .upload: String(localized: "Uploading to the drive")
      case .verify: String(localized: "Checking the image on the drive")
      }
    }
  }

  public private(set) var step: Step = .copy
  public private(set) var fraction: Double?
  public private(set) var transfer: DownloadProgress?

  public init() {}

  public mutating func read(_ line: String, at now: Date = Date()) {
    if line.hasPrefix("@"), let next = Step(rawValue: String(line.dropFirst())) {
      step = next
      fraction = nil
      transfer = nil
    } else if step == .upload, let value = RcloneProgress.fraction(in: line) {
      fraction = value
      if let bytes = RcloneProgress.bytes(in: line), bytes.total > 0 {
        var next = transfer ?? DownloadProgress()
        next.record(done: bytes.done, total: bytes.total, at: now)
        transfer = next
      }
    }
  }

  public mutating func restartEstimate() { transfer?.restartEstimate() }

  public mutating func copied(bytes: Int64, of total: Int64) {
    guard step == .copy, total > 0 else { return }
    fraction = min(Double(bytes) / Double(total), 0.99)
  }
}
