import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct FullCheckMessageTests {
  private func error(_ line: String) -> EngineError {
    EngineError(stderr: ["@error \(line)", "apps-in-drive: detail"], status: 1)
  }

  @Test func anInvalidSignatureWithoutACopyAsksToChooseOne() {
    #expect(
      error("check.no-installed-copy name=lol signature=invalid").text(app: "League of Legends")
        == "The signature of League of Legends on the drive is not valid, which happens with apps that update themselves, and no installed copy was found to compare it with. Choose an installed copy to compare every file."
    )
  }

  @Test func anUnsignedAppWithoutACopyAsksToChooseOne() {
    #expect(
      error("check.no-installed-copy name=tool signature=unsigned").text(app: "Tool")
        == "Tool on the drive is not signed, and no installed copy was found to compare it with. Choose an installed copy to compare every file."
    )
  }

  @Test func aCopyThatDiffersSaysWhatToDo() {
    #expect(
      error("check.copy-differs name=lol diff=4").text(app: "League of Legends")
        == "The image of League of Legends does not match the installed copy. If that copy was updated since the app was moved, choose a copy of the same version, or move League of Legends to the drive again to replace the image."
    )
  }

  @Test func anUnreadableCopyAsksForAnother() {
    #expect(
      error("check.copy-unreadable name=lol").text(app: "League of Legends")
        == "Some files of the installed copy of League of Legends could not be read, so it could not be compared. Choose another copy, or try again."
    )
  }

  @Test func aCopyThatIsGoneAsksToChooseItAgain() {
    #expect(
      error("check.copy-missing name=lol").text(app: "League of Legends")
        == "The installed copy chosen for League of Legends is no longer there. Choose it again.")
  }

  @Test func theCopyProblemsOfferToChooseTheInstalledCopy() {
    for code in ["check.no-installed-copy", "check.copy-differs", "check.copy-missing"] {
      #expect(EngineMessage.actions(for: code) == [.chooseInstalledCopy], "\(code)")
    }
    #expect(EngineMessage.actions(for: "check.copy-unreadable") == [.chooseInstalledCopy, .tryAgain])
    #expect(ProblemAction.chooseInstalledCopy.title == "Choose the installed copy…")
  }

  @Test func aMissingCopyIsAStepNotAFailure() {
    #expect(EngineMessage.tone(for: "check.no-installed-copy") == .attention)
    #expect(EngineMessage.tone(for: "check.copy-differs") == .failure)
  }
}

@Suite struct DriveBusyMessageTests {
  private func busy(_ fields: String) -> EngineError {
    EngineError(stderr: ["@error drive.busy\(fields)", "apps-in-drive: busy"], status: 1)
  }

  @Test(arguments: [
    ("mount", "The drive is busy opening League of Legends. Try again once it is open."),
    ("run", "The drive is busy opening League of Legends. Try again once it is open."),
    ("verify", "The drive is busy checking League of Legends. Try again once the check ends."),
    ("rollback", "The drive is busy rolling League of Legends back. Try again once it ends."),
    ("keep-changes", "The drive is busy putting the changes of League of Legends on the drive. Try again once it ends."),
    ("move", "The drive is busy moving League of Legends to another drive. Try again once the move ends."),
    ("remove", "The drive is busy removing League of Legends. Try again once it ends."),
    ("eject", "The drive is busy ejecting League of Legends. Try again in a moment."),
  ])
  func itNamesTheTaskAndTheApp(task: String, text: String) {
    #expect(busy(" task=\(task) name=lol").text(app: nil, names: ["lol": "League of Legends"]) == text)
  }

  @Test func aMoveToTheDriveHasNoAppNameYet() {
    #expect(busy(" task=pack name=").text(app: nil) == "The drive is busy moving an app to it. Try again once the move ends.")
  }

  @Test func anUnknownTaskKeepsTheGeneralText() {
    #expect(busy(" task=list name=").text(app: nil) == "The drive is busy with another task. Try again once it ends.")
    #expect(busy("").text(app: nil) == "The drive is busy with another task. Try again once it ends.")
  }

  @Test func withoutAKnownNameItUsesTheEngineName() {
    #expect(
      busy(" task=verify name=goland").text(app: nil)
        == "The drive is busy checking goland. Try again once the check ends.")
  }
}

@Suite struct MoveUnderWayMessageTests {
  @Test func anAppBeingMovedAsksToWait() {
    let error = EngineError(stderr: ["@error move.under-way name=lol to=work"], status: 1)
    #expect(error.text(app: "League of Legends") == "League of Legends is being moved to another drive. Try again once the move is done.")
    #expect(EngineMessage.actions(for: "move.under-way") == [.tryAgain])
    #expect(EngineMessage.tone(for: "move.under-way") == .attention)
  }
}

@Suite struct AbandonedLockTests {
  @Test func anAbandonedLockOffersToRemoveIt() {
    let error = EngineError(stderr: ["@error lock.abandoned name=lol host=Studio%20Mac"], status: 1)
    #expect(
      error.text(app: "League of Legends")
        == "League of Legends is still locked by Studio Mac, which stopped refreshing the lock a while ago. If that Mac is off or crashed, remove its lock."
    )
    #expect(EngineMessage.actions(for: "lock.abandoned") == [.removeLock])
    #expect(ProblemAction.removeLock.title == "Remove the lock…")
    #expect(EngineMessage.tone(for: "lock.abandoned") == .attention)
  }

  @Test func theConfirmationNamesTheMacThatHoldsTheLock() {
    #expect(UnlockConfirmation.title(holder: "Studio Mac") == "Remove the write lock of Studio Mac?")
    #expect(
      UnlockConfirmation.message(app: "League of Legends", holder: "Studio Mac")
        == "Do this only if Studio Mac is off or crashed. If it is still updating League of Legends, the image on the drive can be damaged, on every Mac."
    )
  }

  @Test func withoutAKnownHolderItSaysTheOtherMac() {
    #expect(UnlockConfirmation.title(holder: nil) == "Remove the write lock of the other Mac?")
    #expect(
      UnlockConfirmation.message(app: "League of Legends", holder: nil)
        == "Do this only if that Mac is off or crashed. If it is still updating League of Legends, the image on the drive can be damaged, on every Mac."
    )
  }
}
