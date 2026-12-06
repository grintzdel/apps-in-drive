import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct SummaryBar: View {
  let providerLabel: String
  let summary: DriveSummary?
  let driveKB: Int64
  let appCount: Int
  let keptKB: Int64
  var column = DriveColumn.known

  var body: some View {
    HStack(spacing: Spacing.xxl) {
      stat(String(localized: "Drive"), providerLabel, detail: summary?.remote)
      switch column {
      case .known: stat(String(localized: "On the drive"), Bytes.text(kb: driveKB), detail: driveDetail)
      case .reading: stat(String(localized: "On the drive"), "—", detail: String(localized: "Reading the drive…"))
      case .unknown: stat(String(localized: "On the drive"), "—", detail: nil)
      }
      if let summary, summary.kind != "icloud" {
        StorageGauge(
          title: String(localized: "Cache on this Mac"),
          model: StorageGaugeModel(
            usedBytes: summary.cacheKB * 1024, limitBytes: CacheSize.bytes(summary.cacheMax), keptBytes: keptKB * 1024)
        )
        .frame(minWidth: 200, idealWidth: 240, maxWidth: 320)
      }
      stat(String(localized: "Free on the Mac"), summary.map { Bytes.text(kb: $0.freeKB) } ?? "—", detail: nil)
      Spacer()
    }
    .padding(.horizontal, Spacing.xl)
    .padding(.vertical, Spacing.m)
  }

  private var driveDetail: String {
    let apps = appCount == 1 ? String(localized: "1 app") : String(localized: "\(appCount) apps")
    guard let cost = StorageCost.text(storage: summary?.storage, kb: driveKB) else { return apps }
    return "\(apps) · \(cost)"
  }

  private func stat(_ title: String, _ value: String, detail: String?) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title).font(.caption).foregroundStyle(Palette.inkMuted)
      Text(value).font(.headline)
      if let detail { Text(detail).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true) }
    }
  }
}

enum CacheSize {
  static let choices = ["10G", "20G", "50G", "100G"]

  static func bytes(_ value: String) -> Int64 {
    let units: [Character: Int64] = ["K": 1 << 10, "M": 1 << 20, "G": 1 << 30, "T": 1 << 40]
    guard let unit = value.last.flatMap({ units[$0] }), let n = Int64(value.dropLast()) else { return Int64(value) ?? 0 }
    return n * unit
  }

  static func label(_ value: String) -> String {
    guard let unit = value.last, "MGT".contains(unit), let n = Int(value.dropLast()) else { return value }
    return switch unit {
    case "M": String(localized: "\(n) MB")
    case "T": String(localized: "\(n) TB")
    default: String(localized: "\(n) GB")
    }
  }
}
