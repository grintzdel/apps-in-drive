import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct CountsAndSizesTests {
  private func error(_ line: String) -> EngineError { EngineError(stderr: ["@error \(line)"], status: 1) }

  @Test func aPassedQuickCheckSaysHowManyPartsMatch() {
    #expect(
      AppMessage.checked(app: "GoLand", full: false, parts: 312)
        == "GoLand is checked: all 312 parts of its image match.")
    #expect(AppMessage.checked(app: "GoLand", full: false, parts: nil) == "GoLand is checked: every part of its image on the drive matches.")
    #expect(AppMessage.checked(app: "GoLand", full: true, parts: 1243) == "The full check of GoLand passed. Later checks will be quick.")
  }

  @Test func theEngineGivesTheNumberOfPartsAPassedCheckRead() {
    #expect(CheckedImage.parts(in: "@checked files=1243") == 1243)
    #expect(CheckedImage.parts(in: "Image intact on the drive: 1243 files checked") == nil)
    #expect(CheckedImage.parts(in: "@checked files=") == nil)
  }

  @Test func anImageWithoutChecksumsSaysHowMuchAFullCheckDownloads() {
    #expect(
      error("check.no-checksums name=goland bytes=12800000000").text(app: "GoLand")
        == "GoLand was moved with an older version of Apps in Drive, so the quick check is not available. Run a full check once: it downloads the whole app (\(Bytes.text(12_800_000_000))) and makes later checks quick.")
    #expect(
      error("check.no-checksums name=goland").text(app: "GoLand")
        == "GoLand was moved with an older version of Apps in Drive, so the quick check is not available. Run a full check once: it downloads the whole app and makes later checks quick.")
  }

  @Test func aCopyThatDiffersSaysInHowManyFiles() {
    #expect(
      error("check.copy-differs name=lol diff=20 files=14").text(app: "League of Legends")
        == "The image of League of Legends differs from the copy on this Mac in 14 files, probably because it updated itself after it was moved. Move the installed copy to the drive again to replace the image.")
  }

  @Test func savingAnUpdateSaysHowManyPartsAreLeft() {
    let update = ["run", "lol", "--update"]
    #expect(UpdateSaving.text(line: "@saving left=312", arguments: update) == "Saving the new version to the drive · 312 parts left")
    #expect(UpdateSaving.text(line: "@saving left=312", arguments: ["rollback", "lol"]) == nil)
    #expect(UpdateSaving.text(line: "@checked files=3", arguments: update) == nil)
  }

  @Test func sendingTheChangesMadeOnThisMacSaysHowManyPartsAreLeft() {
    #expect(UpdateSaving.text(line: "@saving left=40", arguments: ["keep-changes", "lol"]) == "Sending the changes to the drive · 40 parts left")
  }

  @Test func puttingTheChangesOnTheDriveSaysWhatItDoesBeforeAndAfterWritingThem() {
    let keep = ["keep-changes", "lol"]
    #expect(UpdateSaving.text(line: "@backup", arguments: keep) == "Keeping a copy of the parts the changes go into")
    #expect(UpdateSaving.text(line: "@compacting", arguments: keep) == "Giving the space the app no longer uses back to the drive")
    #expect(UpdateSaving.text(line: "@backup", arguments: ["run", "lol", "--update"]) == nil)
  }

  @Test func aFailedCopySaysHowMuchTemporaryDataIsLeft() {
    #expect(
      error("move.copy-failed name=goland bytes=6200000000").text(app: "GoLand")
        == "Moving GoLand stopped at step 1 of 4: the app could not be copied into its image. GoLand is unchanged on this Mac. \(Bytes.text(6_200_000_000)) of temporary files are left.")
    #expect(
      error("move.copy-failed").text(app: "GoLand")
        == "Moving GoLand stopped at step 1 of 4: the app could not be copied into its image. GoLand is unchanged on this Mac.")
  }

  @Test func aFailedCopyOffersToRemoveTheTemporaryFiles() {
    #expect(EngineMessage.actions(for: "move.copy-failed") == [.removeTemporaryFiles])
    #expect(ProblemAction.removeTemporaryFiles.title == "Remove temporary files")
    #expect(EngineMessage.removesWithClean("move.copy-failed"))
    #expect(EngineMessage.removesWithClean("move.upload-interrupted"))
    #expect(!EngineMessage.removesWithClean("move.copy-different"))
    #expect(!EngineMessage.removesWithClean(nil))
  }
}
