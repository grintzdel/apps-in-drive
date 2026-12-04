import Foundation

public enum StorageCost {
  struct Rate {
    let name: String
    let usdPerGBMonth: Double
    var freeGB: Double = 0
    var minimumGB: Double = 0
  }

  // Published list prices, December 2026: R2 Standard, B2 pay-as-you-go, Wasabi (1 TB minimum), S3 Standard us-east-1.
  static let rates: [String: Rate] = [
    "cloudflare": Rate(name: "Cloudflare R2", usdPerGBMonth: 0.015, freeGB: 10),
    "backblaze": Rate(name: "Backblaze B2", usdPerGBMonth: 0.00695),
    "wasabi": Rate(name: "Wasabi", usdPerGBMonth: 0.00799, minimumGB: 1000),
    "aws": Rate(name: "Amazon S3", usdPerGBMonth: 0.023),
  ]

  public static func monthlyUSD(storage: String?, kb: Int64) -> Double? {
    guard let storage, let rate = rates[storage] else { return nil }
    let gb = max(Double(kb) * 1024 / 1_000_000_000, rate.minimumGB)
    return max(gb - rate.freeGB, 0) * rate.usdPerGBMonth
  }

  public static func text(storage: String?, kb: Int64, locale: Locale = .current) -> String? {
    guard let storage, let rate = rates[storage], let usd = monthlyUSD(storage: storage, kb: kb) else { return nil }
    if usd == 0 { return String(localized: "free on \(rate.name) (first \(Int(rate.freeGB)) GB)") }
    let format = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).precision(.fractionLength(2))
    if usd < 0.01 { return String(localized: "under \(0.01.formatted(format))/month on \(rate.name)") }
    return String(localized: "≈ \(usd.formatted(format))/month on \(rate.name)")
  }

  public static func appText(storage: String?, kb: Int64, locale: Locale = .current) -> String? {
    guard let storage, let rate = rates[storage] else { return nil }
    let usd = Double(kb) * 1024 / 1_000_000_000 * rate.usdPerGBMonth
    let format = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale).precision(.fractionLength(2))
    if usd < 0.01 { return String(localized: "under \(0.01.formatted(format))/month") }
    return String(localized: "≈ \(usd.formatted(format))/month")
  }
}
