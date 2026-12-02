import AppsInDriveCore
import SwiftUI

struct SummaryBar: View {
  let providerLabel: String
  let summary: DriveSummary?
  let driveKB: Int64
  let appCount: Int

  var body: some View {
    HStack(spacing: 28) {
      stat("Drive", providerLabel, detail: summary?.remote)
      stat("On the drive", Bytes.text(kb: driveKB), detail: driveDetail)
      if let summary, summary.kind != "icloud" {
        VStack(alignment: .leading, spacing: 4) {
          Text("Cache on the Mac").font(.caption).foregroundStyle(.secondary)
          Text("\(Bytes.text(kb: summary.cacheKB)) of \(CacheSize.label(summary.cacheMax)) max").font(.headline).fixedSize()
          ProgressView(value: min(Double(summary.cacheKB * 1024), Double(CacheSize.bytes(summary.cacheMax))),
            total: Double(max(CacheSize.bytes(summary.cacheMax), 1)))
            .frame(width: 160)
        }
      }
      stat("Free on the Mac", summary.map { Bytes.text(kb: $0.freeKB) } ?? "—", detail: nil)
      Spacer()
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }

  private var driveDetail: String {
    let apps = appCount == 1 ? "1 app" : "\(appCount) apps"
    guard let cost = StorageCost.text(storage: summary?.storage, kb: driveKB) else { return apps }
    return "\(apps) · \(cost)"
  }

  private func stat(_ title: String, _ value: String, detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.headline)
      if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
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
    return "\(n) \(["M": "MB", "G": "GB", "T": "TB"][unit] ?? "")"
  }
}
