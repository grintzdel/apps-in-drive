import Foundation

public enum BackgroundDownload {
  public static let tag = "background"

  public static func isRunning(_ download: DownloadProgress?) -> Bool {
    guard let download else { return false }
    return download.totalBytes > 0 && download.doneBytes < download.totalBytes
  }

  public static func title(app: String) -> String { String(localized: "Downloading what \(app) reads later") }

  public static func failure(in line: String) -> String? {
    let prefix = "@background-error "
    guard line.hasPrefix(prefix) else { return nil }
    return line.dropFirst(prefix.count).split(separator: " ").first.map(String.init)
  }

  public static func stoppedTitle(app: String) -> String {
    String(localized: "Downloading what \(app) reads later stopped")
  }

  public static func stopped(app: String, code: String) -> String {
    code == "transfer.network-lost"
      ? String(localized: "The drive did not answer for a long time, so this download stopped. What \(app) still needs downloads when it reads it.")
      : String(localized: "This download stopped. What \(app) still needs downloads when it reads it.")
  }

  public static func explanation(app: String) -> String {
    String(localized: "\(app) is open. What it usually reads later, such as a loading screen, downloads in the background so it waits less for it.")
  }
}
