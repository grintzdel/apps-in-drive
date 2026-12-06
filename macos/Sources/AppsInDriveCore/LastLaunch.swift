import Foundation

public enum LastLaunch {
  public static func text(seconds: Double, locale: Locale = .current) -> String {
    if seconds < 10 { return DurationText.short(seconds: seconds, [.seconds], fraction: 1, locale: locale) }
    return DurationText.short(seconds: seconds.rounded(), [.minutes, .seconds], locale: locale)
  }
}
