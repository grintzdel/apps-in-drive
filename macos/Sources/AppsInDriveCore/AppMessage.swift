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

  public static func checked(app: String, full: Bool, parts: Int? = nil) -> String {
    if full { return String(localized: "The full check of \(app) passed. Later checks will be quick.") }
    guard let parts, parts > 0 else { return String(localized: "\(app) is checked: every part of its image on the drive matches.") }
    return String(localized: "\(app) is checked: all \(parts) parts of its image match.")
  }

  public static func changesKept(app: String) -> String {
    String(
      localized:
        "The changes \(app) made on this Mac are on the drive, for every Mac.")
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

public enum CheckedImage {
  public static func parts(in line: String) -> Int? {
    StepLine.value("files", of: "@checked", in: line)
  }
}

public enum UpdateSaving {
  public static func text(line: String, arguments: [String]) -> String? {
    if line == "@compacting" { return String(localized: "Giving the space the app no longer uses back to the drive") }
    if line == "@backup", arguments.first == "keep-changes" {
      return String(localized: "Keeping a copy of the parts the changes go into")
    }
    guard let left = StepLine.value("left", of: "@saving", in: line) else { return nil }
    if arguments.first == "keep-changes" { return String(localized: "Sending the changes to the drive · \(left) parts left") }
    guard arguments.contains("--update") else { return nil }
    return String(localized: "Saving the new version to the drive · \(left) parts left")
  }
}

enum StepLine {
  static func value(_ field: String, of tag: String, in line: String) -> Int? {
    guard line.hasPrefix("\(tag) ") else { return nil }
    for pair in line.dropFirst(tag.count + 1).split(separator: " ") {
      let parts = pair.split(separator: "=", maxSplits: 1)
      if parts.count == 2, parts[0] == field { return Int(parts[1]) }
    }
    return nil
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
        "What it writes goes into its image on \(drive). Quit it once the update is done. The version on the drive now is deleted once the update checks out."
    )
    let dropped = changesKB > 0
      ? String(
        localized:
          "The \(Bytes.text(kb: changesKB)) of changes made on this Mac are dropped first: if they are an update, put them on the drive instead.")
      : nil
    return [opens, writes, dropped].compactMap { $0 }.joined(separator: " ")
  }
}
