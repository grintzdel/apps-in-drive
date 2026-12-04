import Foundation

public struct DriveCost: Equatable, Sendable {
  public let text: String
  public let formula: String?

  public init(text: String, formula: String?) {
    self.text = text
    self.formula = formula
  }
}

public struct DriveHealthRow: Equatable, Identifiable, Sendable {
  public enum Tone: Equatable, Sendable { case ok, warning, error, unknown }

  public let id: String
  public let name: String
  public let symbol: String
  public let reachable: String
  public let readWrite: String
  public let tone: Tone
  public let usedKB: Int64
  public let localKB: Int64
}

public enum DriveHealth {
  public static func rows(
    drives: [DriveInfo], apps: [DriveApp], reports: [String: CheckReport], unreachable: [String: String]
  ) -> [DriveHealthRow] {
    drives.map { drive in
      let held = apps.filter { $0.drive == drive.id }
      let (reachable, readWrite, tone) = status(reports[drive.id], unreachable: unreachable[drive.id] != nil)
      return DriveHealthRow(
        id: drive.id, name: drive.displayName, symbol: drive.symbol, reachable: reachable, readWrite: readWrite,
        tone: tone, usedKB: held.reduce(0) { $0 + $1.driveKB + ($1.previousVersionKB ?? 0) },
        localKB: held.reduce(0) { $0 + $1.localKB })
    }
  }

  private static func status(_ report: CheckReport?, unreachable: Bool) -> (String, String, DriveHealthRow.Tone) {
    guard let report else {
      return unreachable ? ("Does not answer", "—", .error) : ("Not checked yet", "—", .unknown)
    }
    let answered = report.milliseconds.map { "Answered in \($0) ms" } ?? "Answered"
    switch report.kind {
    case "ok": return (answered, "Read and write", .ok)
    case "readonly": return (answered, "Read only", .warning)
    case "nokeys": return (report.summary, "—", .warning)
    default: return (report.summary, "—", .error)
    }
  }

  public static func cost(of drive: DriveInfo, kb: Int64, locale: Locale = .current) -> DriveCost {
    if drive.provider == "icloud" { return DriveCost(text: "Part of your iCloud+ plan", formula: nil) }
    let storage = drive.provider == "r2" ? "cloudflare" : drive.storage
    guard let storage, let rate = StorageCost.rates[storage] else {
      return DriveCost(text: "No price known for this service", formula: nil)
    }
    let gb = Double(kb) * 1024 / 1_000_000_000
    let price = "$\(rate.usdPerGBMonth) per GB"
    if gb < rate.minimumGB {
      return DriveCost(
        text: about(rate.minimumGB * rate.usdPerGBMonth, locale),
        formula: "\(gbText(rate.minimumGB)) billed at least × \(price)")
    }
    if rate.freeGB > 0 {
      guard gb > rate.freeGB else {
        return DriveCost(text: "free, under the first \(gbText(rate.freeGB))", formula: nil)
      }
      return DriveCost(
        text: about((gb - rate.freeGB) * rate.usdPerGBMonth, locale),
        formula: "(\(gbText(gb)) − \(gbText(rate.freeGB)) free) × \(price)")
    }
    return DriveCost(text: about(gb * rate.usdPerGBMonth, locale), formula: "\(gbText(gb)) × \(price)")
  }

  public static func costNote(of drive: DriveInfo) -> String {
    if drive.provider == "icloud" { return "iCloud Drive is not billed per app." }
    let storage = drive.provider == "r2" ? "cloudflare" : drive.storage
    switch storage {
    case "cloudflare": return "Storage only. R2 does not bill downloads; requests are not counted."
    case let known? where StorageCost.rates[known] != nil:
      return "Storage only, at the service's list price. Downloads and requests may be billed too, and are not counted."
    default: return "Apps in Drive knows the prices of R2, B2, Wasabi and Amazon S3 only."
    }
  }

  public static func leftoversText(_ report: CheckReport?) -> String {
    guard let report else { return "Not checked yet" }
    let folders = report.leftovers
    switch folders.count {
    case 0: return "None found"
    case 1: return "1 folder with no app in it: \(folders[0])"
    default: return "\(folders.count) folders with no app in them: \(folders.joined(separator: ", "))"
    }
  }

  private static func about(_ usd: Double, _ locale: Locale) -> String {
    let format = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).precision(.fractionLength(2))
    return usd < 0.01 ? "under \(0.01.formatted(format)) per month" : "about \(usd.formatted(format)) per month"
  }

  private static func gbText(_ gb: Double) -> String {
    let rounded = (gb * 10).rounded() / 10
    return rounded == rounded.rounded() ? "\(Int(rounded)) GB" : "\(rounded) GB"
  }
}
