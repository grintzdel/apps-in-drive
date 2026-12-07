import AppsInDriveCore
import Testing

@Suite struct TransferPauseTests {
  @Test func readsAPauseWhenThisMacIsOffline() {
    #expect(TransferPause.change(in: "@paused reason=offline") == .paused(.offline))
  }

  @Test func readsAPauseWhenTheDriveDoesNotAnswer() {
    #expect(TransferPause.change(in: "@paused reason=unreachable") == .paused(.unreachable))
  }

  @Test func treatsAnUnknownReasonAsTheDriveNotAnswering() {
    #expect(TransferPause.change(in: "@paused reason=later") == .paused(.unreachable))
    #expect(TransferPause.change(in: "@paused") == .paused(.unreachable))
  }

  @Test func readsTheResume() {
    #expect(TransferPause.change(in: "@resumed") == .resumed)
  }

  @Test func ignoresOtherLines() {
    #expect(TransferPause.change(in: "@upload") == nil)
    #expect(TransferPause.change(in: "@pausedness") == nil)
    #expect(TransferPause.change(in: "Transferred: 1 MiB / 2 MiB, 50%") == nil)
  }

  @Test func aTransferTheDriveLeftSilentForADayWaitsInPaused() {
    #expect(TransferPause.leavesTaskPaused(code: "transfer.network-lost"))
  }

  @Test func otherFailuresStayFailures() {
    #expect(!TransferPause.leavesTaskPaused(code: "drive.unreachable"))
    #expect(!TransferPause.leavesTaskPaused(code: "move.upload-interrupted"))
    #expect(!TransferPause.leavesTaskPaused(code: nil))
  }

  @Test func saysWhatItWaitsFor() {
    #expect(TransferPause.offline.text.contains("network"))
    #expect(TransferPause.unreachable.text.contains("drive"))
    #expect(TransferPause.offline.text.contains("by itself"))
  }

  @Test func explainsTheLostNetworkCode() {
    let text = EngineMessage.text(for: EngineError(stderr: ["@error transfer.network-lost", "apps-in-drive: x"], status: 1), app: "Figma")
    #expect(text?.contains("answer") == true)
    #expect(EngineMessage.actions(for: "transfer.network-lost") == [.tryAgain])
  }
}
