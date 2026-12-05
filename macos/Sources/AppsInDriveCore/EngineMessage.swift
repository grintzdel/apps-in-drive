import Foundation

public enum EngineMessage {
  public static func text(for error: EngineError, app: String?) -> String? {
    guard let code = error.code else { return nil }
    if let text = aboutTheDrive(code, error.fields) { return text }
    guard let app else { return nil }
    return aboutAnApp(code, app: app, error.fields)
  }

  private static func aboutTheDrive(_ code: String, _ fields: [String: String]) -> String? {
    switch code {
    case "setup.rclone-missing":
      String(localized: "Apps in Drive needs rclone, a free tool that talks to the drive, and it is not on this Mac. Install it with Homebrew (brew install rclone), then try again.")
    case "setup.no-drive":
      String(localized: "No drive is set up yet. Set one up in Apps in Drive first.")
    case "drive.unreachable":
      String(localized: "The drive does not answer, so apps cannot open from it and this list may be out of date. Check that this Mac is online, then try again.")
    case "drive.busy":
      String(localized: "The drive is busy with another task. Try again once it ends.")
    case "drive.lock-lost":
      String(localized: "Another task took the drive at the same moment. Try again.")
    case "drive.stopping":
      String(localized: "The drive has not closed yet after the last app. Try again in a moment.")
    case "legacy.migrate-blocked":
      String(localized: "Apps in Drive needs to finish moving its files from an older version. Quit the apps open from the drive, then try again.")
    case "move.name-format":
      String(localized: "Use only lowercase letters, digits and dashes, like league-of-legends.")
    case "move.name-taken":
      fields["name"].map {
        String(localized: "Another app on the drive is already called “\($0)”. Choose another name, like \($0)-2.")
      }
    case "check.not-an-app":
      String(localized: "This is not an app. Choose an app in Applications.")
    case "update.writes-exist":
      String(localized: "Changes made on this Mac are not on the drive yet. Put them on the drive or roll them back first.")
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
    case "move.drive-unreachable":
      return String(localized: "Moving \(app) did not start: the drive does not answer. Nothing was copied.")
    case "move.source-gone":
      return String(localized: "\(app) is no longer in Applications. It may have been moved or deleted since the list was read.")
    case "move.leftover":
      return String(localized: "An earlier move did not finish and left temporary files on this Mac. Remove them to move \(app) again.")
    case "move.copy-failed":
      return String(localized: "Moving \(app) stopped at step 1 of 4: the app could not be copied into its image. \(app) is unchanged on this Mac.")
    case "move.copy-different":
      return String(localized: "Moving \(app) stopped at step 2 of 4: the copy does not match the app. Nothing was uploaded. If \(app) is open or updating, quit it, then try again.")
    case "move.copy-signature":
      return String(localized: "Moving \(app) stopped at step 2 of 4: the copy fails the macOS signature check, so it might not open. Nothing was uploaded. \(app) is unchanged on this Mac.")
    case "move.upload-interrupted":
      return String(localized: "Moving \(app) stopped at step 3 of 4: the upload was interrupted. \(app) is unchanged on this Mac.")
    case "move.not-listed-yet":
      return String(localized: "\(app) is uploaded, but the drive does not list it yet. This can take a minute: refresh the list in a moment.")
    case "move.verify-failed":
      guard let bad else {
        return String(localized: "Moving \(app) stopped at step 4 of 4: its image on the drive differs from what was uploaded. \(app) is unchanged on this Mac. Remove the copy on the drive, then move it again.")
      }
      return String(localized: "Moving \(app) stopped at step 4 of 4: \(bad) part(s) of its image on the drive differ from what was uploaded. \(app) is unchanged on this Mac. Remove the copy on the drive, then move it again.")
    case "check.no-checksums":
      return String(localized: "\(app) was moved with an older version of Apps in Drive, so the quick check is not available. Run a full check once: it downloads the whole app and makes later checks quick.")
    case "check.failed":
      guard let bad else {
        return String(localized: "The check of \(app) failed: parts of its image are missing or different on the drive, so it may not open correctly. If \(app) is still installed on this Mac, move it to the drive again to replace the image.")
      }
      return String(localized: "The check of \(app) failed: \(bad) part(s) of its image are missing or different on the drive, so it may not open correctly. If \(app) is still installed on this Mac, move it to the drive again to replace the image.")
    default:
      return nil
    }
  }
}

public enum ProblemAction: Hashable, Sendable {
  case tryAgain, driveSettings, checkImage, fullCheck, refreshList, copyInstallCommand

  public static let installCommand = "brew install rclone"

  public var title: String {
    switch self {
    case .tryAgain: String(localized: "Try again")
    case .driveSettings: String(localized: "Drive settings")
    case .checkImage: String(localized: "Check the image")
    case .fullCheck: String(localized: "Full check…")
    case .refreshList: String(localized: "Refresh the list")
    case .copyInstallCommand: String(localized: "Copy the install command")
    }
  }
}

extension EngineMessage {
  public static func actions(for code: String?) -> [ProblemAction] {
    switch code {
    case "drive.unreachable": [.tryAgain, .driveSettings]
    case "launch.image-not-opened": [.checkImage]
    case "launch.open-failed": [.tryAgain, .checkImage]
    case "launch.app-missing", "check.no-checksums": [.fullCheck]
    case "launch.gone", "move.source-gone", "move.not-listed-yet": [.refreshList]
    case "setup.rclone-missing": [.copyInstallCommand, .tryAgain]
    case nil, "drive.busy", "drive.lock-lost", "drive.stopping", "move.drive-unreachable", EngineError.unexpected:
      [.tryAgain]
    default: []
    }
  }
}
