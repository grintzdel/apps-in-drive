import Testing
@testable import AppsInDriveCore

@Suite struct MoveActivityTests {
  @Test func aMoveCanPauseOnlyWhileItUploadsToAnRcloneDrive() {
    #expect(MoveActivity.canPause(at: .upload, isICloud: false))
    #expect(!MoveActivity.canPause(at: .upload, isICloud: true))
    #expect(!MoveActivity.canPause(at: .copy, isICloud: false))
    #expect(!MoveActivity.canPause(at: .verify, isICloud: false))
  }

  @Test func aMoveCanStopUntilTheDriveChecksTheImage() {
    #expect(MoveActivity.canStop(at: .copy))
    #expect(MoveActivity.canStop(at: .check))
    #expect(MoveActivity.canStop(at: .upload))
    #expect(!MoveActivity.canStop(at: .verify))
  }

  @Test func saysWhyTheLastStepCannotStop() {
    #expect(MoveActivity.whyItCannotStop == "The drive checks the image: this step takes seconds and cannot stop.")
  }

  @Test func asksBeforeStoppingAndSaysWhatIsRemoved() {
    #expect(MoveActivity.stopQuestion(app: "Xcode", at: .copy)
      == "Stop moving Xcode? Xcode stays as it is on this Mac, and the temporary image is removed.")
    #expect(MoveActivity.stopQuestion(app: "Xcode", at: .upload)
      == "Stop moving Xcode? Xcode stays as it is on this Mac, and what was already uploaded is removed from the drive.")
  }

  @Test func aStoppedMoveSaysNothingChangedOnThisMac() {
    let end = MoveActivity.stopped(app: "Xcode")
    #expect(end.title == "Moving Xcode stopped")
    #expect(end.text == "Xcode is unchanged on this Mac, and what the move left is removed.")
  }

  @Test func aPausedMoveSaysItGoesOnFromWhatIsUploaded() {
    #expect(MoveActivity.pausedText == "Paused. Resume goes on from what is already on the drive.")
  }
}
