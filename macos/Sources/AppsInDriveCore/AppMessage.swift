import Foundation

public enum AppMessage {
  public static func moved(app: String, place: String, sizeBytes: Int64?) -> String {
    guard let sizeBytes, sizeBytes > 0 else {
      return String(localized: "\(app) is on \(place) and its image is checked. Uninstall it from this Mac to free its space.")
    }
    return String(
      localized: "\(app) is on \(place) and its image is checked. Uninstall it from this Mac to free \(Bytes.text(sizeBytes)).")
  }

  public static func launcherNotSet(app: String, launcher: String, found: Bool) -> String {
    found
      ? String(
        localized:
          "\(app) is on the drive and checked, but \(launcher) could not be set to open it. Choose the app that opens it again.")
      : String(
        localized:
          "\(app) is on the drive and checked, but \(launcher), chosen to open it, was not found. Choose the app that opens it again.")
  }

  public static func checked(app: String, full: Bool) -> String {
    full
      ? String(localized: "The full check of \(app) passed. Later checks will be quick.")
      : String(localized: "\(app) is checked: every part of its image on the drive matches.")
  }

  public static func changesKept(app: String) -> String {
    String(
      localized:
        "The changes \(app) made on this Mac are on the drive, for every Mac. Roll back returns to the version before.")
  }

  public static func trashFailed(app: String) -> String {
    String(
      localized:
        "\(app) could not be moved to the Trash, so it is still installed. Quit it if it is open and try again, or move it to the Trash in Finder.")
  }

  public static func remoteNotRemoved(remote: String) -> String {
    String(
      localized: "The keys are in the keychain, but rclone still keeps a copy of them in its settings. Remove the “\(remote)” remote again.")
  }

  public static func linkFailed(app: String, folder: String) -> String {
    String(
      localized: "\(app) is in the Trash, but no link to it could be left in \(folder). \(app) still opens from Apps in Drive.")
  }
}

public enum UpdateConfirmation {
  public static func title(app: String) -> String {
    String(localized: "Update \(app) on the drive?")
  }

  public static func message(app: String, launcher: String?, drive: String, changesKB: Int64) -> String {
    let opens = launcher.map { String(localized: "\(app) opens with \($0) so it can update itself.") }
      ?? String(localized: "\(app) opens so it can update itself.")
    let writes = String(
      localized:
        "What it writes goes into its image on \(drive). Quit it once the update is done. The version on the drive now is kept, so Roll back returns to it."
    )
    let dropped = changesKB > 0
      ? String(
        localized:
          "The \(Bytes.text(kb: changesKB)) of changes made on this Mac are dropped first: if they are an update, put them on the drive instead.")
      : nil
    return [opens, writes, dropped].compactMap { $0 }.joined(separator: " ")
  }
}
