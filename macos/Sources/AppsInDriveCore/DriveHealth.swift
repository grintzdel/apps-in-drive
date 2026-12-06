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
      return unreachable ? (String(localized: "Does not answer"), "—", .error) : (String(localized: "Not checked yet"), "—", .unknown)
    }
    let answered = report.milliseconds.map { String(localized: "Answered in \($0) ms") } ?? String(localized: "Answered")
    switch report.kind {
    case "ok": return (answered, String(localized: "Read and write"), .ok)
    case "readonly": return (answered, String(localized: "Read only"), .warning)
    case "nokeys": return (report.summary, "—", .warning)
    default: return (report.summary, "—", .error)
    }
  }

  public static func cost(of drive: DriveInfo, kb: Int64, locale: Locale = .current) -> DriveCost {
    if drive.provider == "icloud" { return DriveCost(text: String(localized: "Part of your iCloud+ plan"), formula: nil) }
    let storage = drive.provider == "r2" ? "cloudflare" : drive.storage
    guard let storage, let rate = StorageCost.rates[storage] else {
      return DriveCost(text: String(localized: "No price known for this service"), formula: nil)
    }
    let gb = Double(kb) * 1024 / 1_000_000_000
    let rateText = rate.usdPerGBMonth.formatted(.currency(code: "USD").locale(locale).precision(.fractionLength(2...5)))
    let price = String(localized: "\(rateText) per GB")
    if gb < rate.minimumGB {
      return DriveCost(
        text: about(rate.minimumGB * rate.usdPerGBMonth, locale),
        formula: String(localized: "\(gbText(rate.minimumGB, locale)) billed at least × \(price)"))
    }
    if rate.freeGB > 0 {
      guard gb > rate.freeGB else {
        return DriveCost(text: String(localized: "free, under the first \(gbText(rate.freeGB, locale))"), formula: nil)
      }
      return DriveCost(
        text: about((gb - rate.freeGB) * rate.usdPerGBMonth, locale),
        formula: String(localized: "(\(gbText(gb, locale)) − \(gbText(rate.freeGB, locale)) free) × \(price)"))
    }
    return DriveCost(text: about(gb * rate.usdPerGBMonth, locale), formula: "\(gbText(gb, locale)) × \(price)")
  }

  public static func costNote(of drive: DriveInfo) -> String {
    if drive.provider == "icloud" { return String(localized: "iCloud Drive is not billed per app.") }
    let storage = drive.provider == "r2" ? "cloudflare" : drive.storage
    switch storage {
    case "cloudflare": return String(localized: "Storage only. R2 does not bill downloads; requests are not counted.")
    case let known? where StorageCost.rates[known] != nil:
      return String(localized: "Storage only, at the service's list price. Downloads and requests may be billed too, and are not counted.")
    default: return String(localized: "Apps in Drive knows the prices of R2, B2, Wasabi and Amazon S3 only.")
    }
  }

  public static func leftoversText(_ report: CheckReport?) -> String {
    guard let report else { return String(localized: "Not checked yet") }
    let folders = report.leftovers
    switch folders.count {
    case 0: return String(localized: "None found")
    case 1: return String(localized: "1 folder with no app in it: \(folders[0])")
    default: return String(localized: "\(folders.count) folders with no app in them: \(folders.joined(separator: ", "))")
    }
  }

  private static func about(_ usd: Double, _ locale: Locale) -> String {
    let format = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).precision(.fractionLength(2))
    return usd < 0.01
      ? String(localized: "under \(0.01.formatted(format)) per month")
      : String(localized: "about \(usd.formatted(format)) per month")
  }

  private static func gbText(_ gb: Double, _ locale: Locale) -> String {
    let number = gb.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    return String(localized: "\(number) GB")
  }
}

public struct SettingsCheckStatus: Equatable, Sendable {
  public let ok: Bool
  public let text: String
  public let detail: String?
}

public struct DashboardLink: Equatable, Sendable {
  public let title: String
  public let url: URL
}

public enum SettingsSave {
  public static func blocker(openApps: [String]) -> String? {
    switch openApps.count {
    case 0: return nil
    case 1: return String(localized: "The drive cannot change while \(openApps[0]) is open from it. Quit \(openApps[0]) to save.")
    default:
      let list = openApps.formatted(.list(type: .and))
      return String(localized: "The drive cannot change while these apps are open from it: \(list). Quit them to save.")
    }
  }
}

public enum SettingsCheck {
  public static func dashboardLink(kind: String, provider: Provider) -> DashboardLink? {
    guard provider == .r2 else { return nil }
    switch kind {
    case "keys":
      return DashboardLink(
        title: String(localized: "Open R2 API tokens"), url: URL(string: "https://dash.cloudflare.com/?to=/:account/r2/api-tokens")!)
    case "nobucket":
      return DashboardLink(title: String(localized: "Open R2"), url: URL(string: "https://dash.cloudflare.com/?to=/:account/r2/overview")!)
    default:
      return nil
    }
  }

  public static func status(_ report: CheckReport) -> SettingsCheckStatus {
    let detail = report.detail.isEmpty ? nil : report.detail
    let text: String
    switch report.kind {
    case "ok": return SettingsCheckStatus(ok: true, text: report.summary, detail: nil)
    case "readonly":
      text = String(
        localized:
          "The keys can read the storage but not write to it. Moving apps and saving updates need writing: make a token with the Object Read & Write permission and enter its keys."
      )
    case "keys":
      text = String(
        localized: "The storage refused the keys. Copy both keys again from the page where the token was made, or make a new token.")
    case "nokeys": text = String(localized: "No keys are saved on this Mac. Enter the Access Key ID and the Secret Access Key.")
    case "nobucket": text = String(localized: "The bucket or folder was not found. Create it, or correct its name.")
    case "unreachable":
      text = String(localized: "The storage does not answer. The address may have a typo, or the network blocks it.")
    case "offline": text = String(localized: "This Mac is not connected to the internet. Connect to a network, then test again.")
    case "norclone":
      text = String(localized: "rclone is not on this Mac. Install it with Homebrew (brew install rclone), then test again.")
    default: text = String(localized: "The test stopped before the end. Try again in a moment.")
    }
    return SettingsCheckStatus(ok: false, text: text, detail: detail)
  }
}
