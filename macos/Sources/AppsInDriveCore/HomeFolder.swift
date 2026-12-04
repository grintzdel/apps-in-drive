import Foundation

public enum HomeFolder {
  public static func url(environment: [String: String], userHome: URL) -> URL {
    if let path = environment["APPS_IN_DRIVE_HOME"], !path.isEmpty { return URL(fileURLWithPath: path) }
    return userHome.appendingPathComponent("Library/Application Support/apps-in-drive")
  }
}
