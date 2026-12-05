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
}
