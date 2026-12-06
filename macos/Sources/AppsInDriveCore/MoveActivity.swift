import Foundation

public enum MoveActivity {
  public static func canPause(at step: MoveProgress.Step, isICloud: Bool) -> Bool { step == .upload && !isICloud }

  public static func canStop(at step: MoveProgress.Step) -> Bool { step != .verify }

  public static var whyItCannotStop: String {
    String(localized: "The drive checks the image: this step takes seconds and cannot stop.")
  }

  public static var whyItCannotPause: String {
    String(localized: "Only the upload to the drive can pause.")
  }

  public static func stopQuestion(app: String, at step: MoveProgress.Step) -> String {
    step == .upload
      ? String(localized: "Stop moving \(app)? \(app) stays as it is on this Mac, and what was already uploaded is removed from the drive.")
      : String(localized: "Stop moving \(app)? \(app) stays as it is on this Mac, and the temporary image is removed.")
  }

  public static func stopped(app: String) -> (title: String, text: String) {
    (
      String(localized: "Moving \(app) stopped"),
      String(localized: "\(app) is unchanged on this Mac, and what the move left is removed.")
    )
  }

  public static var pausedText: String {
    String(localized: "Paused. Resume goes on from what is already on the drive.")
  }
}
