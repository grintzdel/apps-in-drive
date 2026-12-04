import AppsInDriveCore

public struct RowBadge: Equatable, Sendable {
  public let word: String
  public let symbol: String
  public let tone: Tone
  public let detail: String?

  init(_ status: AppStatus, detail: String? = nil) {
    self.init(word: status.word, symbol: status.symbol, tone: status.tone, detail: detail)
  }

  init(word: String, symbol: String, tone: Tone, detail: String? = nil) {
    self.word = word
    self.symbol = symbol
    self.tone = tone
    self.detail = detail
  }
}

public enum AppRowModel {
  public static func label(name: String, version: String) -> String {
    version.isEmpty ? name : String(localized: "\(name), version \(version)")
  }

  public static func badges(for app: DriveApp, hasOriginal: Bool, isOpening: Bool) -> [RowBadge] {
    var badges = [
      hasOriginal
        ? RowBadge(word: String(localized: "On both"), symbol: "square.on.square", tone: .drive) : RowBadge(.onDrive)
    ]
    if app.keepsWholeApp {
      badges.append(RowBadge(.keptOnMac, detail: String(localized: "The whole app stays in the cache on this Mac")))
    }
    if let failed = app.failedCheck {
      badges.append(RowBadge(.checkFailed, detail: String(localized: "Checked on \(CheckDate.text(failed))")))
    } else if let checked = app.lastCheck {
      badges.append(RowBadge(.checked, detail: String(localized: "Checked on \(CheckDate.text(checked))")))
    }
    if !isOpening && app.isMounted { badges.append(RowBadge(.inUse)) }
    return badges
  }

  public static func value(attention: String?, words: [String], lines: [String]) -> String {
    let lines = lines.map(spoken).filter { !$0.isEmpty }
    let head = [attention, words.isEmpty ? nil : words.joined(separator: ", ")].compactMap { $0 }
    return (head + lines).joined(separator: ". ")
  }

  public static func spoken(_ line: String) -> String {
    line.replacingOccurrences(of: " · ", with: ", ")
  }
}
