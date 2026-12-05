import Foundation

public enum BackgroundDownload {
  public static let tag = "background"

  public static func isRunning(_ download: DownloadProgress?) -> Bool {
    guard let download else { return false }
    return download.totalBytes > 0 && download.doneBytes < download.totalBytes
  }

  public static func title(app: String) -> String { String(localized: "Downloading what \(app) reads later") }

  public static func explanation(app: String) -> String {
    String(localized: "\(app) is open. What it usually reads later, such as a loading screen, downloads in the background so it waits less for it.")
  }
}
