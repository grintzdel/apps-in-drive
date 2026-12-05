import Foundation

public enum LauncherOpened {
  public static func apps(opened: URL, in apps: [DriveApp]) -> [DriveApp] {
    let target = resolved(opened.path)
    return apps.filter { app in
      guard !app.isMounted, let launcher = app.launcher, !launcher.isEmpty else { return false }
      return resolved(launcher) == target
    }
  }

  private static func resolved(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
  }
}
