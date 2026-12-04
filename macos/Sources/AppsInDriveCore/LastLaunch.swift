import Foundation

public enum LastLaunch {
  public static func text(seconds: Double, locale: Locale = .current) -> String {
    if seconds < 10 {
      return String(localized: "\(seconds.formatted(.number.precision(.fractionLength(1)).locale(locale))) s")
    }
    let whole = Int(seconds.rounded())
    if whole < 60 { return String(localized: "\(whole) s") }
    return String(localized: "\(whole / 60) min \(whole % 60) s")
  }
}
