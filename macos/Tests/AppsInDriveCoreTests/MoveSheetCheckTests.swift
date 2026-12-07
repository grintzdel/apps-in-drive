import Testing
@testable import AppsInDriveCore

@Suite struct MoveSheetCheckTests {
  let gb: Int64 = 1_000_000_000

  @Test func enoughSpaceAndNoLeftoverLetsTheMoveStart() {
    let check = MoveSheetCheck.make(sizeBytes: 4 * gb, freeBytes: 50 * gb, leftoverBytes: nil)
    #expect(check == .ready)
    #expect(check.message(app: "GoLand") == nil)
  }

  @Test func tooLittleSpaceSaysHowMuchToFreeUp() {
    let check = MoveSheetCheck.make(sizeBytes: 12 * gb, freeBytes: 9 * gb, leftoverBytes: nil)
    #expect(check == .noSpace(neededBytes: 13 * gb, freeBytes: 9 * gb))
    #expect(
      check.message(app: "GoLand")
        == "GoLand needs \(Bytes.text(13 * gb)) free on this Mac while it is prepared, and \(Bytes.text(9 * gb)) is free. Free up \(Bytes.text(4 * gb)), then move it."
    )
  }

  @Test func aLeftoverAsksToBeRemovedWithItsSize() {
    let check = MoveSheetCheck.make(sizeBytes: 4 * gb, freeBytes: 50 * gb, leftoverBytes: 6 * gb)
    #expect(check == .leftover(bytes: 6 * gb))
    #expect(
      check.message(app: "GoLand")
        == "An earlier move of GoLand did not finish and left \(Bytes.text(6 * gb)) of temporary files on this Mac. Remove them to move it again."
    )
  }

  @Test func theSpaceALeftoverHoldsCountsOnceItIsRemoved() {
    #expect(MoveSheetCheck.make(sizeBytes: 12 * gb, freeBytes: 9 * gb, leftoverBytes: 6 * gb) == .leftover(bytes: 6 * gb))
    #expect(
      MoveSheetCheck.make(sizeBytes: 12 * gb, freeBytes: 9 * gb, leftoverBytes: 2 * gb)
        == .noSpace(neededBytes: 13 * gb, freeBytes: 9 * gb))
  }
}

@Suite struct MoveNameFieldTests {
  @Test func theNameOnTheDriveStaysFoldedWhileTheNameMadeFromTheAppWorks() {
    #expect(MoveNameField.isOpen(chosen: false, problem: nil) == false)
  }

  @Test func theNameOnTheDriveOpensWhenChosen() {
    #expect(MoveNameField.isOpen(chosen: true, problem: nil))
  }

  @Test func aNameProblemKeepsTheNameOnTheDriveOpenSoItsReasonShows() {
    #expect(MoveNameField.isOpen(chosen: false, problem: EngineMessage.nameTaken("goland")))
  }
}
