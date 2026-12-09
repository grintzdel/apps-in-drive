import Foundation

public enum EngineMessage {
  public static func text(for error: EngineError, app: String?, names: [String: String] = [:]) -> String? {
    guard let code = error.code else { return nil }
    if code == "drive.busy" { return busy(error.fields, names: names) }
    if code == "drives.app-not-removed" {
      let name = error.fields["name"].map { names[$0] ?? $0 } ?? String(localized: "An app")
      return String(localized: "\(name) could not be deleted from the drive, so the drive is not removed. Try again.")
    }
    if code == "drive.needs-stop" {
      return app.map { needsStop(app: $0, error.fields, names: names) } ?? driveNeedsStop(error.fields, names: names)
    }
    if let text = aboutTheDrive(code, error.fields) { return text }
    guard let app else { return nil }
    return aboutAnApp(code, app: app, error.fields)
  }

  private static func openApps(_ fields: [String: String], names: [String: String]) -> String? {
    let open = (fields["open"] ?? "").split(separator: ",").map { names[String($0)] ?? String($0) }
    return open.isEmpty ? nil : open.formatted(.list(type: .and))
  }

  private static func driveNeedsStop(_ fields: [String: String], names: [String: String]) -> String {
    switch fields["why"] {
    case "apps":
      let quit = openApps(fields, names: names) ?? String(localized: "the apps open from the drive")
      if fields["task"] == "drive-remove" {
        return String(localized: "To remove this drive, it must stop first: quit \(quit), then try again.")
      }
      return String(
        localized: "To save the drive settings, the drive must stop for a moment: quit \(quit), then save again. Nothing was changed.")
    case "command":
      return String(localized: "Another task is using the drive. Try again once that task ends.")
    default:
      return String(localized: "The drive did not stop. Try again in a moment.")
    }
  }

  private static func needsStop(app: String, _ fields: [String: String], names: [String: String]) -> String {
    switch fields["why"] {
    case "apps":
      let quit = openApps(fields, names: names) ?? String(localized: "the other apps open from the drive")
      return switch fields["task"] {
      case "evict":
        String(localized: "To free up the space \(app) takes, the drive must stop for a moment: quit \(quit), then try again.")
      case "remove":
        String(localized: "To remove \(app), the drive must stop for a moment: quit \(quit), then try again.")
      case "rollback":
        String(localized: "To roll \(app) back, the drive must stop for a moment: quit \(quit), then try again.")
      case "check":
        String(localized: "To check \(app), the drive must stop for a moment: quit \(quit), then try again.")
      default:
        String(
          localized:
            "\(app) was updated from another Mac. To open the new version, the drive must stop for a moment: quit \(quit), then try again."
        )
      }
    case "command":
      return String(
        localized: "Another task is using the drive, and \(app) needs it stopped for a moment. Try again once that task ends.")
    default:
      return String(localized: "The drive did not stop when \(app) needed it to. Try again in a moment.")
    }
  }

  private static func busy(_ fields: [String: String], names: [String: String]) -> String {
    let app = fields["name"].flatMap { $0.isEmpty ? nil : names[$0] ?? $0 }
    switch (fields["task"], app) {
    case ("pack", _):
      return String(localized: "The drive is busy moving an app to it. Try again once the move ends.")
    case ("mount", let app?), ("run", let app?), ("prefetch", let app?):
      return String(localized: "The drive is busy opening \(app). Try again once it is open.")
    case ("verify", let app?):
      return String(localized: "The drive is busy checking \(app). Try again once the check ends.")
    case ("rollback", let app?):
      return String(localized: "The drive is busy rolling \(app) back. Try again once it ends.")
    case ("keep-changes", let app?):
      return String(localized: "The drive is busy putting the changes of \(app) on the drive. Try again once it ends.")
    case ("move", let app?):
      return String(localized: "The drive is busy moving \(app) to another drive. Try again once the move ends.")
    case ("remove", let app?):
      return String(localized: "The drive is busy removing \(app). Try again once it ends.")
    case ("eject", let app?):
      return String(localized: "The drive is busy ejecting \(app). Try again in a moment.")
    default:
      return String(localized: "The drive is busy with another task. Try again once it ends.")
    }
  }

  private static func aboutTheDrive(_ code: String, _ fields: [String: String]) -> String? {
    switch code {
    case "setup.rclone-missing":
      String(localized: "Apps in Drive needs rclone, a free tool that talks to the drive, and it is not on this Mac. Install it with Homebrew, then try again.")
    case "setup.no-drive":
      String(localized: "No drive is set up yet. Set one up in Apps in Drive first.")
    case "drive.unreachable":
      String(localized: "The drive does not answer, so apps cannot open from it and this list may be out of date. Check that this Mac is online, then try again.")
    case "transfer.network-lost":
      String(localized: "The drive did not answer for a long time, so the transfer stopped. What was already sent is kept: try again once the drive answers.")
    case "drive.lock-lost":
      String(localized: "Another task took the drive at the same moment. Try again.")
    case "drive.stopping":
      String(localized: "The drive has not closed yet after the last app. Try again in a moment.")
    case "drive.settings-invalid":
      String(localized: "The settings of this drive cannot be used. Fix them in Settings, then try again.")
    case "legacy.migrate-blocked":
      String(localized: "Apps in Drive needs to finish moving its files from an older version. Quit the apps open from the drive, then choose Finish.")
    case "drives.main":
      String(localized: "The main drive cannot be removed. To keep the apps somewhere else, change its storage in Settings.")
    case "drives.unknown":
      String(localized: "This drive is no longer set up on this Mac.")
    case "drives.storage-taken":
      String(localized: "This storage is already one of the drives on this Mac. Choose another storage, or keep using that drive.")
    case "drives.unreachable":
      String(localized: "This storage does not answer, so the drive was not added. Check its address and that this Mac is online, then try again.")
    case "drives.icloud-not-main":
      String(localized: "iCloud Drive can only be the main drive. Choose another storage for this drive.")
    case "drives.has-apps":
      String(localized: "This drive still holds apps. Move them to another drive first, or choose to keep or delete them.")
    case "move.name-format":
      nameFormat
    case "move.name-taken":
      fields["name"].map(nameTaken)
    case "check.not-an-app":
      String(localized: "This is not an app. Choose an app in Applications.")
    case "update.writes-exist":
      String(localized: "Changes made on this Mac are not on the drive yet. Put them on the drive or roll them back first.")
    case EngineError.macFull:
      String(localized: "This Mac is almost out of space, so the task stopped. Free up space on this Mac, then try again.")
    case EngineError.unexpected where fields["cause"] == "offline":
      String(localized: "This Mac lost its network connection, so the task stopped. Connect to a network, then try again.")
    case EngineError.unexpected:
      String(localized: "The task stopped for an unexpected reason. Try again; if it happens again, copy the details into a bug report.")
    default:
      nil
    }
  }

  private static func aboutAnApp(_ code: String, app: String, _ fields: [String: String]) -> String? {
    let bad = fields["bad"].flatMap(Int.init)
    switch code {
    case "launch.gone":
      return String(localized: "\(app) is no longer on the drive. It may have been removed from another Mac.")
    case "launch.image-not-opened":
      return String(localized: "\(app) did not open: macOS could not open its image. Check the image to see whether it is damaged.")
    case "launch.app-missing":
      return String(localized: "The image of \(app) does not hold the app, so it cannot open. Run a full check of the image.")
    case "launch.open-failed":
      return String(localized: "macOS could not open \(app). Try again, or check its image.")
    case "launch.launcher-missing":
      guard let launcher = fields["launcher"], !launcher.isEmpty else {
        return String(localized: "The app that opens \(app) is no longer on this Mac. Choose the launcher, or open \(app) directly.")
      }
      return String(
        localized: "\(app) opens with \(launcher), and \(launcher) is no longer on this Mac. Choose the launcher, or open \(app) directly.")
    case "move.drive-unreachable":
      return String(localized: "Moving \(app) did not start: the drive does not answer. Nothing was copied.")
    case "move.source-gone":
      return String(localized: "\(app) is no longer in Applications. It may have been moved or deleted since the list was read.")
    case "move.leftover":
      guard let bytes = fields["bytes"].flatMap(Int64.init) else {
        return String(localized: "An earlier move did not finish and left temporary files on this Mac. Remove them to move \(app) again.")
      }
      return String(localized: "An earlier move of \(app) did not finish and left \(Bytes.text(bytes)) of temporary files on this Mac. Remove them to move it again.")
    case "move.copy-failed":
      guard let bytes = fields["bytes"].flatMap(Int64.init), bytes > 0 else {
        return String(localized: "Moving \(app) stopped at step 1 of 4: the app could not be copied into its image. \(app) is unchanged on this Mac.")
      }
      return String(localized: "Moving \(app) stopped at step 1 of 4: the app could not be copied into its image. \(app) is unchanged on this Mac. \(Bytes.text(bytes)) of temporary files are left.")
    case "move.copy-different":
      return String(localized: "Moving \(app) stopped at step 2 of 4: the copy does not match the app. Nothing was uploaded. If \(app) is open or updating, quit it, then try again.")
    case "move.copy-signature":
      return String(localized: "Moving \(app) stopped at step 2 of 4: the copy fails the macOS signature check, so it might not open. Nothing was uploaded. \(app) is unchanged on this Mac.")
    case "move.upload-interrupted":
      guard let uploaded = fields["uploaded"].flatMap(Int64.init), let total = fields["total"].flatMap(Int64.init), total > 0 else {
        return String(localized: "Moving \(app) stopped at step 3 of 4: the upload was interrupted. \(app) is unchanged on this Mac.")
      }
      return String(localized: "Moving \(app) stopped at step 3 of 4: the upload was interrupted with \(Bytes.text(uploaded)) of \(Bytes.text(total)) on the drive. \(app) is unchanged on this Mac.")
    case "move.not-listed-yet":
      return notListedYet(app: app, checksAgain: false)
    case "move.verify-failed":
      guard let bad else {
        return String(localized: "Moving \(app) stopped at step 4 of 4: its image on the drive differs from what was uploaded. \(app) is unchanged on this Mac. Remove the copy on the drive, then move it again.")
      }
      return String(localized: "Moving \(app) stopped at step 4 of 4: \(bad) parts of its image on the drive differ from what was uploaded. \(app) is unchanged on this Mac. Remove the copy on the drive, then move it again.")
    case "move.no-drive":
      return String(localized: "The drive chosen for \(app) is no longer set up on this Mac.")
    case "move.already-there":
      return String(localized: "\(app) is already on that drive.")
    case "move.exists-there":
      return String(localized: "The other drive already holds an app with the same name as \(app). Remove it there first.")
    case "move.same-storage":
      return String(localized: "Both drives use the same storage, so there is nothing to move for \(app).")
    case "move.drive-settings":
      return String(localized: "The drive chosen for \(app) has no usable settings. Fix them in Settings first.")
    case "move.unfinished":
      return String(localized: "An earlier move of \(app) to another drive did not finish. Try that move again, or remove its copy, first.")
    case "move.copy-stopped":
      return String(localized: "Copying \(app) to the other drive stopped. \(app) stays where it was: try again to resume the copy.")
    case "move.copy-mismatch":
      return String(localized: "The copy of \(app) on the other drive does not match. \(app) stays where it was: try again.")
    case "move.old-copy-left":
      return String(localized: "\(app) is on its new drive, but its old copy could not be removed. Try again to remove it.")
    case "move.under-way":
      return String(localized: "\(app) is being moved to another drive. Try again once the move is done.")
    case "move.not-under-way":
      return String(localized: "The move of \(app) to another drive is no longer under way, so there is no copy to remove.")
    case "move.already-switched":
      return String(localized: "\(app) already opens from its new drive, so the copy there stays. Try again to finish the move and remove its old copy.")
    case "move.copy-not-removed":
      return String(localized: "The copy of \(app) on the other drive could not be removed. \(app) stays where it was and opens from there as before. Try again.")
    case "link.not-a-link":
      return String(localized: "The link to \(app) was not repaired: something else is already where it goes. Move that item to the Trash, then try again. \(app) still opens from Apps in Drive.")
    case "link.failed":
      return String(localized: "The link to \(app) could not be repaired: macOS did not allow a change in that folder. \(app) still opens from Apps in Drive.")
    case "check.no-installed-copy" where fields["signature"] == "unsigned":
      return String(localized: "\(app) on the drive is not signed, and no installed copy was found to compare it with. Choose an installed copy to compare every file.")
    case "check.no-installed-copy":
      return String(localized: "The signature of \(app) on the drive is not valid, which happens with apps that update themselves, and no installed copy was found to compare it with. Choose an installed copy to compare every file.")
    case "check.copy-differs" where (fields["files"].flatMap(Int.init) ?? 0) > 0:
      let files = fields["files"].flatMap(Int.init) ?? 0
      return String(localized: "The image of \(app) differs from the copy on this Mac in \(files) files, probably because it updated itself after it was moved. Move the installed copy to the drive again to replace the image.")
    case "check.copy-differs":
      return String(localized: "The image of \(app) does not match the installed copy. If that copy was updated since the app was moved, choose a copy of the same version, or move \(app) to the drive again to replace the image.")
    case "check.copy-unreadable":
      return String(localized: "Some files of the installed copy of \(app) could not be read, so it could not be compared. Choose another copy, or try again.")
    case "check.copy-missing":
      return String(localized: "The installed copy chosen for \(app) is no longer there. Choose it again.")
    case "check.changed-while-checking":
      return String(localized: "The full check of \(app) passed, but its result could not be saved because the image changed during the check. Run the check again.")
    case "check.no-checksums":
      guard let bytes = fields["bytes"].flatMap(Int64.init), bytes > 0 else {
        return String(localized: "\(app) was moved with an older version of Apps in Drive, so the quick check is not available. Run a full check once: it downloads the whole app and makes later checks quick.")
      }
      return String(localized: "\(app) was moved with an older version of Apps in Drive, so the quick check is not available. Run a full check once: it downloads the whole app (\(Bytes.text(bytes))) and makes later checks quick.")
    case "check.failed":
      guard let bad else {
        return String(localized: "The check of \(app) failed: parts of its image are missing or different on the drive, so it may not open correctly. If \(app) is still installed on this Mac, move it to the drive again to replace the image.")
      }
      return String(localized: "The check of \(app) failed: \(bad) parts of its image are missing or different on the drive, so it may not open correctly. If \(app) is still installed on this Mac, move it to the drive again to replace the image.")
    case "app.in-use":
      return String(localized: "\(app) is open on this Mac. Quit it, then try again.")
    case "rollback.none":
      return String(localized: "\(app) has no previous version on the drive. The version before an update is deleted once the update checks out.")
    case "rollback.gone":
      return String(localized: "The previous version of \(app) was removed from the drive meanwhile, maybe from another Mac. Nothing was changed.")
    case "rollback.already":
      return String(localized: "\(app) already is its previous version, so there is nothing to roll back.")
    case "rollback.incomplete":
      return String(localized: "The previous version of \(app) cannot be restored: an update was cut short after it was kept, so it is incomplete. \(app) stays as it is.")
    case "update.restore-failed":
      return String(localized: "\(app) did not change during the update, but its image on the drive could not be put back as it was. Run a full check before you open it.")
    case "rollback.check-failed":
      return String(localized: "\(app) was rolled back, but its image does not match its checksums. Run a full check before you open it.")
    case "lock.held":
      let host = fields["host"] ?? String(localized: "Another Mac")
      return String(localized: "\(host) is writing \(app) right now. Try again once it is done there.")
    case "lock.abandoned":
      let host = fields["host"] ?? String(localized: "Another Mac")
      return String(localized: "\(app) is still locked by \(host), which stopped refreshing the lock a while ago. If that Mac is off or crashed, remove its lock.")
    case "lock.lost":
      return String(localized: "Another Mac started writing \(app) at the same moment. Nothing was written. Try again once it is done.")
    case "update.backup-failed":
      return String(localized: "The update of \(app) did not start: its current version could not be kept on the drive. Nothing was changed. Check that this Mac is online and that the drive has space.")
    case "update.check-failed":
      return String(localized: "The update of \(app) was saved to the drive, but the check after it failed, so the copy on the drive may be damaged. Run a full check before you open it.")
    case "eject.still-used":
      let users = (fields["by"] ?? "").split(separator: ",").map(String.init)
      if users == [app] { return String(localized: "\(app) is still open, so it cannot be ejected yet. Quit it, then try again.") }
      guard !users.isEmpty else {
        return String(localized: "\(app) cannot be ejected yet: something still uses its files. Quit what uses it, then try again.")
      }
      let by = users.formatted(.list(type: .and))
      return String(localized: "\(app) cannot be ejected yet: its files are still in use by \(by). Quit \(by), then try again.")
    case "changes.halfway":
      return String(localized: "An earlier try to put the changes of \(app) on the drive stopped halfway. The changes it set aside stay on this Mac; the details say where.")
    case "changes.outdated":
      return String(localized: "\(app) was updated or rolled back from another Mac since this Mac last used it, so the changes made here cannot go to the drive.")
    case "changes.failed":
      return String(localized: "The changes of \(app) could not be put on the drive. They stay on this Mac.")
    case "changes.partial":
      return String(localized: "The changes of \(app) were only partly put on the drive. Roll it back to return to the version before, then try again.")
    case "compact.previous-kept":
      return String(localized: "\(app) still has its previous version on the drive. Roll it back or update it again before giving its free space back to the drive.")
    case "changes.pending":
      return String(localized: "\(app) has changes made on this Mac that are not on the drive. Put them on the drive or roll them back first.")
    default:
      return nil
    }
  }
}

extension EngineMessage {
  public static var nameFormat: String {
    String(localized: "Use only lowercase letters, digits and dashes, like league-of-legends.")
  }

  public static func nameTaken(_ name: String) -> String {
    String(localized: "Another app on the drive is already called “\(name)”. Choose another name, like \(name)-2.")
  }

  public static func notListedYet(app: String, checksAgain: Bool) -> String {
    checksAgain
      ? String(localized: "\(app) is uploaded, but the drive does not list it yet. This can take a minute: Apps in Drive checks again in a few seconds.")
      : String(localized: "\(app) is uploaded, but the drive does not list it yet. This can take a minute: check again in a moment.")
  }
}

public enum ProblemAction: Hashable, Sendable {
  case tryAgain, driveSettings, checkImage, fullCheck, refreshList, copyInstallCommand, removeAndMove, chooseLauncher
  case showInFinder, chooseInstalledCopy, removeLock, copyDetails
  case openDirectly, removeAndMoveAgain, removeCopied, checkNow, checkAgain, moveToDriveAgain, finishMigration, resumeUpload
  case openStorageSettings
  case removeTemporaryFiles

  public static let installCommand = "brew install rclone"
  public static let storageSettings = URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!

  public var title: String {
    switch self {
    case .tryAgain: String(localized: "Try again")
    case .driveSettings: String(localized: "Drive settings")
    case .checkImage: String(localized: "Check the image")
    case .fullCheck: String(localized: "Full check…")
    case .refreshList: String(localized: "Refresh the list")
    case .copyInstallCommand: String(localized: "Copy the install command")
    case .removeAndMove: String(localized: "Remove and move")
    case .chooseLauncher: String(localized: "Choose the launcher…")
    case .showInFinder: String(localized: "Show in Finder")
    case .chooseInstalledCopy: String(localized: "Choose the installed copy…")
    case .removeLock: String(localized: "Remove the lock…")
    case .copyDetails: String(localized: "Copy details")
    case .openDirectly: String(localized: "Open the app directly")
    case .removeAndMoveAgain: String(localized: "Remove and move again")
    case .removeCopied: String(localized: "Remove what was copied")
    case .checkNow: String(localized: "Check now")
    case .checkAgain: String(localized: "Check again")
    case .moveToDriveAgain: String(localized: "Move to drive again")
    case .finishMigration: String(localized: "Finish")
    case .resumeUpload: String(localized: "Resume the upload")
    case .openStorageSettings: String(localized: "Open Storage settings")
    case .removeTemporaryFiles: String(localized: "Remove temporary files")
    }
  }
}

public enum ProblemTone: Sendable {
  case failure, attention
}

public enum AppProblem {
  public static let launcherNotSet = "move.launcher-not-set"
  public static let trashFailed = "uninstall.trash-failed"
  public static let linkFailed = "uninstall.link-failed"
  public static let icloudPartial = "space.icloud-partial"
}

extension EngineMessage {
  private static let leftoverCodes: Set = ["move.leftover", "move.copy-failed", "move.copy-different", "move.copy-signature"]

  public static func actions(for code: String?) -> [ProblemAction] {
    switch code {
    case "drive.unreachable": [.tryAgain, .driveSettings]
    case "drive.settings-invalid": [.driveSettings]
    case EngineError.unexpected: [.tryAgain, .copyDetails]
    case EngineError.macFull: [.openStorageSettings, .tryAgain]
    case "launch.image-not-opened": [.checkImage]
    case "launch.open-failed": [.tryAgain, .checkImage]
    case "launch.app-missing", "check.no-checksums", "update.check-failed", "rollback.check-failed", "update.restore-failed": [.fullCheck]
    case "launch.launcher-missing": [.chooseLauncher, .openDirectly]
    case "move.verify-failed": [.removeAndMoveAgain]
    case "move.upload-interrupted": [.resumeUpload, .removeCopied]
    case "move.copy-failed": [.removeTemporaryFiles]
    case "move.not-listed-yet": [.checkNow]
    case "check.failed": [.checkAgain, .moveToDriveAgain]
    case "check.changed-while-checking": [.checkAgain]
    case "check.copy-differs": [.chooseInstalledCopy, .moveToDriveAgain]
    case "lock.held", "lock.lost", "transfer.network-lost", "move.under-way", "drives.app-not-removed",
      "move.copy-stopped", "move.copy-mismatch", "move.old-copy-left", "move.already-switched", "move.copy-not-removed":
      [.tryAgain]
    case "link.not-a-link": [.showInFinder, .tryAgain]
    case "link.failed": [.tryAgain, .showInFinder]
    case "move.not-under-way": [.refreshList]
    case "drives.unknown", "rollback.gone": [.refreshList]
    case "lock.abandoned": [.removeLock]
    case "check.no-installed-copy", "check.copy-missing": [.chooseInstalledCopy]
    case "check.copy-unreadable": [.chooseInstalledCopy, .tryAgain]
    case "launch.gone", "move.source-gone": [.refreshList]
    case "setup.rclone-missing": [.copyInstallCommand, .tryAgain]
    case "legacy.migrate-blocked": [.finishMigration]
    case let code? where leftoverCodes.contains(code): [.removeAndMove]
    case AppProblem.launcherNotSet: [.chooseLauncher]
    case AppProblem.trashFailed, AppProblem.linkFailed: [.tryAgain, .showInFinder]
    case AppProblem.icloudPartial: [.tryAgain]
    case nil, "drive.busy", "drive.needs-stop", "drive.lock-lost", "drive.stopping", "move.drive-unreachable", "eject.still-used":
      [.tryAgain]
    default: []
    }
  }

  public static func removesWithClean(_ code: String?) -> Bool {
    code == "move.upload-interrupted" || code == "move.copy-failed"
  }

  public static func retryRemovesLeftover(_ code: String?) -> Bool {
    code.map(leftoverCodes.contains) ?? false
  }

  public static func revealPath(for error: EngineError) -> String? {
    switch error.code {
    case "link.not-a-link", "link.failed": error.fields["path"]
    default: nil
    }
  }
}

public enum MoveRetry: Sendable {
  case again, removingLeftover, replacingCopy, checkingUpload

  public static func after(_ code: String?) -> MoveRetry {
    if EngineMessage.retryRemovesLeftover(code) { return .removingLeftover }
    return switch code {
    case "move.verify-failed": .replacingCopy
    case "move.not-listed-yet": .checkingUpload
    default: .again
    }
  }
}

public enum PackArguments {
  public static func make(source: String, name: String, target: String, retry: MoveRetry) -> [String] {
    let options: [String] =
      switch retry {
      case .again, .checkingUpload: []
      case .removingLeftover: ["--remove-leftover"]
      case .replacingCopy: ["--replace"]
      }
    guard retry != .checkingUpload else { return drive(target) + ["pack", "--name", name, "--check-upload"] }
    return drive(target) + ["pack", source, "--name", name] + options
  }

  public static func clean(name: String, target: String) -> [String] {
    drive(target) + ["clean", name]
  }

  private static func drive(_ target: String) -> [String] {
    target == DriveInfo.mainID ? [] : ["--drive", target]
  }
}

public enum LaunchArguments {
  public static func make(name: String, launcherIsOpen: Bool, direct: Bool) -> [String] {
    ["run", name, launcherIsOpen ? "--attach" : "--wait"] + (direct ? ["--direct"] : [])
  }
}

public struct SilentRetry: Sendable {
  public static let drive = SilentRetry(codes: ["drive.lock-lost", "drive.stopping"])
  public static let notListed = SilentRetry(codes: ["move.not-listed-yet"])
  public static let delaySeconds = 5

  private let codes: Set<String>
  private var tried: Set<String> = []

  public init(codes: Set<String>) {
    self.codes = codes
  }

  public mutating func shouldRetry(_ key: String, code: String?) -> Bool {
    guard let code, codes.contains(code) else { return false }
    if tried.remove(key) != nil { return false }
    tried.insert(key)
    return true
  }

  public mutating func ended(_ key: String) {
    tried.remove(key)
  }
}

extension EngineMessage {

  public static func tone(for code: String?) -> ProblemTone {
    switch code {
    case "drive.busy", "drive.needs-stop", "drive.stopping", "move.under-way", "lock.abandoned", "check.no-installed-copy", "move.leftover", "move.not-listed-yet", "check.no-checksums", "eject.still-used",
      "launch.launcher-missing", "legacy.migrate-blocked", "rollback.already", "link.not-a-link", "move.not-under-way", AppProblem.launcherNotSet, AppProblem.icloudPartial, AppProblem.linkFailed:
      .attention
    default: .failure
    }
  }
}

public enum ReplaceConfirmation {
  public static func title(app: String) -> String {
    String(localized: "Replace \(app) on the drive with the copy on this Mac?")
  }

  public static func message(app: String, drive: String) -> String {
    String(
      localized:
        "The copy of \(app) on \(drive) is removed, with the previous version kept there, then the copy installed on this Mac is moved again. Every Mac gets the new copy. \(app) stays installed here until the new copy is checked."
    )
  }
}

public enum UnlockConfirmation {
  public static func title(holder: String?) -> String {
    String(localized: "Remove the write lock of \(holder ?? String(localized: "the other Mac"))?")
  }

  public static func message(app: String, holder: String?) -> String {
    guard let holder else {
      return String(
        localized:
          "Do this only if that Mac is off or crashed. If it is still updating \(app), the image on the drive can be damaged, on every Mac."
      )
    }
    return String(
      localized:
        "Do this only if \(holder) is off or crashed. If it is still updating \(app), the image on the drive can be damaged, on every Mac."
    )
  }
}
