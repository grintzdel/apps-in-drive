import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct BackgroundDownloadTests {
  @Test func readsTheBackgroundLinesOfTheEngine() {
    var download = DownloadProgress()
    let read = download.read("@background done=100 total=400", tag: BackgroundDownload.tag)
    #expect(read)
    #expect(download.doneBytes == 100)
    #expect(download.totalBytes == 400)
    #expect(BackgroundDownload.isRunning(download))
  }

  @Test func leavesTheLaunchProgressToTheLaunch() {
    var download = DownloadProgress()
    let launch = download.read("@progress done=100 total=400", tag: BackgroundDownload.tag)
    let background = download.read("@background done=100 total=400")
    #expect(!launch)
    #expect(!background)
  }

  @Test func isOverOnceEverythingIsDownloaded() {
    var download = DownloadProgress()
    download.read("@background done=400 total=400", tag: BackgroundDownload.tag)
    #expect(!BackgroundDownload.isRunning(download))
    #expect(!BackgroundDownload.isRunning(nil))
  }

  @Test func namesTheApp() {
    #expect(BackgroundDownload.title(app: "League of Legends") == "Downloading what League of Legends reads later")
  }

  @Test func readsTheErrorThatStoppedTheBackgroundDownload() {
    #expect(BackgroundDownload.failure(in: "@background-error transfer.network-lost") == "transfer.network-lost")
    #expect(BackgroundDownload.failure(in: "@background-error transfer.network-lost name=lol") == "transfer.network-lost")
  }

  @Test func leavesOtherLinesAlone() {
    #expect(BackgroundDownload.failure(in: "@error transfer.network-lost") == nil)
    #expect(BackgroundDownload.failure(in: "@background done=100 total=400") == nil)
    #expect(BackgroundDownload.failure(in: "@background-error") == nil)
  }

  @Test func saysTheDriveStoppedAnsweringAndWhatHappensToTheRest() {
    let text = BackgroundDownload.stopped(app: "Figma", code: "transfer.network-lost")
    #expect(text.contains("did not answer"))
    #expect(text.contains("Figma"))
    #expect(BackgroundDownload.stoppedTitle(app: "Figma") == "Downloading what Figma reads later stopped")
  }

  @Test func saysLessWhenTheReasonIsUnknown() {
    let text = BackgroundDownload.stopped(app: "Figma", code: "engine.unexpected")
    #expect(!text.contains("did not answer"))
    #expect(text.contains("Figma"))
  }
}
