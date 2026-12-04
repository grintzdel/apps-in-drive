import AppsInDriveCore

public struct StorageGaugeModel: Equatable, Sendable {
  public let value: String
  public let fraction: Double?
  public let keptDoNotFit: Bool
  public let note: String

  public init(usedBytes: Int64?, limitBytes: Int64, keptBytes: Int64) {
    keptDoNotFit = keptBytes > limitBytes
    guard let usedBytes else {
      value = "—"
      fraction = nil
      note = "Reading the cache…"
      return
    }
    value = "\(Bytes.text(usedBytes)) of \(Bytes.text(limitBytes))"
    fraction = limitBytes > 0 ? min(Double(usedBytes) / Double(limitBytes), 1) : nil
    note = keptDoNotFit
      ? "Apps kept whole need \(Bytes.text(keptBytes)), more than the limit."
      : "Full is normal: the cache makes room by removing what was read longest ago."
  }
}
