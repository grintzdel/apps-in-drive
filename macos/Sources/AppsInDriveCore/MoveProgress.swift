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
  private var copy = DownloadProgress()
  private var resumed = false
  private let sizeBytes: Int64
  private let uploadSpeed: Double?

  public init(sizeBytes: Int64 = 0, uploadSpeed: Double? = nil) {
    self.sizeBytes = sizeBytes
    self.uploadSpeed = uploadSpeed
  }

  public var secondsLeft: Int? {
    let checkHere = CheckTime.onThisMac(bytes: sizeBytes), checkThere = CheckTime.onTheDrive(bytes: sizeBytes)
    switch step {
    case .copy:
      guard let copying = copy.secondsLeft, let uploading = upload(sizeBytes) else { return nil }
      return copying + checkHere + uploading + checkThere
    case .check:
      return upload(sizeBytes).map { checkHere + $0 + checkThere }
    case .upload:
      let left = transfer.map { $0.totalBytes - $0.doneBytes } ?? sizeBytes
      return (transfer?.secondsLeft ?? (resumed ? nil : upload(left))).map { $0 + checkThere }
    case .verify:
      return checkThere
    }
  }

  public mutating func read(_ line: String, at now: Date = Date()) {
    if line.hasPrefix("@"), let next = Step(rawValue: String(line.dropFirst())) {
      step = next
      fraction = nil
      transfer = nil
      resumed = false
    } else if step == .upload, let value = RcloneProgress.fraction(in: line) {
      fraction = value
      if let bytes = RcloneProgress.bytes(in: line), bytes.total > 0 {
        var next = transfer ?? DownloadProgress()
        next.record(done: bytes.done, total: bytes.total, at: now)
        transfer = next
      }
    }
  }

  public mutating func restartEstimate() {
    transfer?.restartEstimate()
    resumed = true
  }

  public mutating func copied(bytes: Int64, of total: Int64, at now: Date = Date()) {
    guard step == .copy, total > 0 else { return }
    fraction = min(Double(bytes) / Double(total), 0.99)
    copy.record(done: min(bytes, total), total: total, at: now)
  }

  private func upload(_ bytes: Int64) -> Int? {
    guard let uploadSpeed, uploadSpeed > 0 else { return nil }
    return Int((Double(max(bytes, 0)) / uploadSpeed).rounded())
  }
}
