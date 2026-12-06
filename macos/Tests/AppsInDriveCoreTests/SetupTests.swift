import AppsInDriveCore
import Foundation
import Testing

private let us = Locale(identifier: "en_US")

@Suite struct SetupPlaceTests {
  @Test func listsR2FirstAndRecommendsOnlyIt() {
    #expect(SetupPlace.allCases.first == .r2)
    #expect(SetupPlace.allCases.filter(\.isRecommended) == [.r2])
  }

  @Test func pricesTheLibraryOnEachService() {
    #expect(SetupPlace.r2.costText(libraryGB: 60, locale: us) == "≈ $0.75/month")
    #expect(SetupPlace.r2.costText(libraryGB: 10, locale: us) == "Free (first 10 GB)")
    #expect(SetupPlace.wasabi.costText(libraryGB: 60, locale: us) == "≈ $7.99/month")
    #expect(SetupPlace.aws.costText(libraryGB: 60, locale: us) == "≈ $1.38/month plus downloads")
    #expect(SetupPlace.b2.costText(libraryGB: 1, locale: us) == "under $0.01/month")
    #expect(SetupPlace.icloud.costText(libraryGB: 60, locale: us) == "In your iCloud+ plan")
    #expect(SetupPlace.other.costText(libraryGB: 60, locale: us) == "Depends on the service")
  }

  @Test func fillsTheEndpointFromTheRegion() {
    #expect(SetupPlace.b2.endpoint(region: "eu-central-003") == "https://s3.eu-central-003.backblazeb2.com")
    #expect(SetupPlace.wasabi.endpoint(region: "eu-central-2") == "https://s3.eu-central-2.wasabisys.com")
    #expect(SetupPlace.aws.endpoint(region: "eu-west-3") == "https://s3.eu-west-3.amazonaws.com")
    #expect(SetupPlace.r2.endpoint(region: "auto") == nil)
    #expect(SetupPlace.b2.regions.first == "eu-central-003")
  }
}

@Suite struct SetupDraftTests {
  @Test func r2TakesTheBucketFromThePastedAddress() {
    var draft = SetupDraft()
    draft.r2Address = "https://3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a.r2.cloudflarestorage.com/games"
    draft.accessKeyID = " key "
    draft.secretAccessKey = "secret"
    let settings = draft.driveSettings
    #expect(settings?.provider == .r2)
    #expect(settings?.endpoint == "https://3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a.r2.cloudflarestorage.com")
    #expect(settings?.bucket == "games")
    #expect(settings?.region == "auto")
    #expect(draft.keys == StorageKeys(accessKeyID: "key", secretAccessKey: "secret"))
  }

  @Test func r2KeepsTheTypedBucketWithAnAccountID() {
    var draft = SetupDraft()
    draft.r2Address = "3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a"
    #expect(draft.driveSettings?.bucket == "apps-in-drive")
  }

  @Test func isIncompleteWithoutAnAddressOrKeys() {
    var draft = SetupDraft()
    #expect(draft.driveSettings == nil)
    draft.r2Address = "3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a"
    #expect(draft.driveSettings != nil)
    #expect(!draft.isComplete)
    draft.accessKeyID = "k"
    draft.secretAccessKey = "s"
    #expect(draft.isComplete)
  }

  @Test func listedS3ServicesSaveAsOtherS3Storage() {
    var draft = SetupDraft()
    draft.place = .wasabi
    draft.regions[.wasabi] = "us-east-1"
    let settings = draft.driveSettings
    #expect(settings?.provider == .s3)
    #expect(settings?.endpoint == "https://s3.us-east-1.wasabisys.com")
    #expect(settings?.region == "us-east-1")
    #expect(settings?.bucket == "apps-in-drive")
  }

  @Test func somethingElseIsAnS3StorageOrAnRcloneRemote() {
    var draft = SetupDraft()
    draft.place = .other
    #expect(draft.driveSettings == nil)
    draft.endpoint = "https://s3.fr-par.scw.cloud"
    draft.region = "fr-par"
    #expect(draft.driveSettings?.provider == .s3)
    draft.usesRcloneRemote = true
    #expect(draft.driveSettings == nil)
    draft.remote = "nas:apps-in-drive"
    #expect(draft.driveSettings?.provider == .rclone)
    #expect(draft.driveSettings?.remote == "nas:apps-in-drive")
    #expect(draft.isComplete)
    #expect(draft.keys == nil)
  }

  @Test func iCloudNeedsNothing() {
    var draft = SetupDraft()
    draft.place = .icloud
    draft.cacheMax = "50G"
    #expect(draft.driveSettings == DriveSettings(
      provider: .icloud, endpoint: "", region: "", bucket: "", remote: "", cacheMax: "50G"))
    #expect(draft.isComplete)
  }
}

@Suite struct SetupStepTests {
  @Test func iCloudSkipsTheSpaceStep() {
    #expect(SetupStep.test.next(place: .icloud) == .firstApp)
    #expect(SetupStep.firstApp.previous(place: .icloud) == .test)
    #expect(SetupStep.test.next(place: .r2) == .space)
    #expect(SetupStep.welcome.previous(place: .r2) == nil)
    #expect(SetupStep.firstApp.next(place: .r2) == nil)
  }

  @Test func numbersTheFiveStepsAfterTheWelcome() {
    #expect(SetupStep.welcome.number == nil)
    #expect(SetupStep.place.number == 1)
    #expect(SetupStep.firstApp.number == 5)
  }
}

@Suite struct CheckReportTests {
  @Test func readsAPassWithSpeeds() {
    let report = CheckReport.parse("ok\t182\t3\t\t\t21000000\t38000000\n")
    #expect(report?.kind == "ok")
    #expect(report?.milliseconds == 182)
    #expect(report?.appCount == 3)
    #expect(report?.uploadBytesPerSecond == 21_000_000)
    #expect(report?.downloadBytesPerSecond == 38_000_000)
  }

  @Test func readsAFailureWithItsRcloneLine() {
    let report = CheckReport.parse("keys\t90\t\tInvalidAccessKeyId: status code: 403\t\t\t\n")
    #expect(report?.kind == "keys")
    #expect(report?.appCount == nil)
    #expect(report?.detail == "InvalidAccessKeyId: status code: 403")
    #expect(report?.uploadBytesPerSecond == nil)
  }

  @Test func refusesAnythingElse() {
    #expect(CheckReport.parse("") == nil)
    #expect(CheckReport.parse("Connection OK\n") == nil)
  }
}

@Suite struct SetupTestTests {
  @Test func listsTheChecksOfEachPlace() {
    #expect(SetupTest.checks(place: .r2, usesRcloneRemote: false) == [.rclone, .online, .keys, .bucket, .write, .speed])
    #expect(SetupTest.checks(place: .other, usesRcloneRemote: true) == [.rclone, .online, .bucket, .write, .speed])
    #expect(SetupTest.checks(place: .icloud, usesRcloneRemote: false) == [.icloudOn, .folder])
  }

  @Test func mapsEachEngineKindToTheCheckThatFailed() {
    #expect(SetupTest.failedCheck(kind: "ok", place: .r2) == nil)
    #expect(SetupTest.failedCheck(kind: "norclone", place: .r2) == .rclone)
    #expect(SetupTest.failedCheck(kind: "offline", place: .r2) == .online)
    #expect(SetupTest.failedCheck(kind: "unreachable", place: .b2) == .online)
    #expect(SetupTest.failedCheck(kind: "error", place: .b2) == .online)
    #expect(SetupTest.failedCheck(kind: "keys", place: .r2) == .keys)
    #expect(SetupTest.failedCheck(kind: "nokeys", place: .r2) == .keys)
    #expect(SetupTest.failedCheck(kind: "nobucket", place: .r2) == .bucket)
    #expect(SetupTest.failedCheck(kind: "nobucket", place: .icloud) == .folder)
    #expect(SetupTest.failedCheck(kind: "readonly", place: .r2) == .write)
    #expect(SetupTest.failedCheck(kind: "noicloud", place: .icloud) == .icloudOn)
  }

  @Test func passesTheChecksBeforeAFailureAndSkipsTheOnesAfter() {
    let checks = SetupTest.checks(place: .r2, usesRcloneRemote: false)
    let report = CheckReport(kind: "nobucket", detail: "NoSuchBucket")
    let results = SetupTest.results(checks: checks, report: report, place: .r2)
    #expect(results.map(\.state) == [.passed, .passed, .passed, .failed, .notRun, .notRun])
  }

  @Test func saysWhatEachPassFound() {
    let checks = SetupTest.checks(place: .r2, usesRcloneRemote: false)
    let report = CheckReport(
      kind: "ok", milliseconds: 180, appCount: 3, uploadBytesPerSecond: 21_000_000, downloadBytesPerSecond: 38_000_000)
    let results = SetupTest.results(checks: checks, report: report, place: .r2)
    #expect(results.allSatisfy { $0.state == .passed })
    #expect(results[1].text == "Answered in 180 ms")
    #expect(results[3].text == "Holds 3 apps, moved from another Mac")
    #expect(
      results[5].text
        == "Download \(TransferSpeed.text(bytesPerSecond: 38_000_000)) · upload \(TransferSpeed.text(bytesPerSecond: 21_000_000))")
  }

  @Test func warnsWhenTheNetworkIsSlow() {
    let report = CheckReport(kind: "ok", appCount: 0, uploadBytesPerSecond: 2_000_000, downloadBytesPerSecond: 4_000_000)
    let speed = SetupTest.results(checks: [.speed], report: report, place: .r2)[0].text
    #expect(speed.hasSuffix("Moving apps and first launches will be slow on this network."))
  }

  @Test func namesTheFixOfEachFailure() {
    var r2 = SetupDraft()
    r2.r2Address = "https://3f9c0e7b5d2a4c1e8f6b9a0d7c3e5f1a.r2.cloudflarestorage.com/games"
    var b2 = SetupDraft()
    b2.place = .b2
    #expect(SetupTest.failureText(.keys, kind: "keys", draft: r2).hasPrefix("Cloudflare refused the Access Key ID."))
    #expect(SetupTest.failureText(.online, kind: "offline", draft: r2).hasPrefix("This Mac is not connected to the internet"))
    #expect(SetupTest.failureText(.online, kind: "unreachable", draft: b2).hasPrefix("Backblaze B2 does not answer"))
    #expect(SetupTest.failureText(.bucket, kind: "nobucket", draft: r2)
      .hasPrefix("There is no bucket named games in this Cloudflare account."))
    #expect(SetupTest.failureText(.write, kind: "readonly", draft: r2).contains("Object Read & Write"))
  }

  @Test func namesAnRcloneRemoteByItsName() {
    var draft = SetupDraft()
    draft.place = .other
    draft.usesRcloneRemote = true
    draft.remote = "nas:apps-in-drive"
    #expect(SetupTest.title(.online, draft: draft) == "This Mac reaches the remote nas")
    #expect(SetupTest.title(.bucket, draft: draft) == "The folder nas:apps-in-drive exists")
    #expect(SetupTest.failureText(.online, kind: "error", draft: draft).hasPrefix("The remote nas could not be reached."))
    draft.usesRcloneRemote = false
    #expect(SetupTest.title(.online, draft: draft) == "This Mac reaches the S3 storage")
  }
}

@Suite struct SetupSpaceTests {
  @Test func recommendsMoreSpaceOnRoomyMacs() {
    #expect(SetupSpace.recommendedGB(freeGB: 182) == 20)
    #expect(SetupSpace.recommendedGB(freeGB: 300) == 50)
  }

  @Test func refusesChoicesThatLeaveLessThan20GBFree() {
    #expect(SetupSpace.isAllowed(50, freeGB: 70))
    #expect(!SetupSpace.isAllowed(100, freeGB: 110))
    #expect(SetupSpace.recommendedGB(freeGB: 35) == 10)
  }
}

@Suite struct FirstAppTests {
  private func app(_ name: String, _ bundleID: String? = nil) -> InstalledApp {
    InstalledApp(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: bundleID, version: "1")
  }

  @Test func listsAppsOf1GBOrMoreLargestFirst() {
    let apps = [app("Small"), app("GoLand", "com.jetbrains.goland"), app("League of Legends", "com.riotgames.leagueoflegends")]
    let sizes: [URL: Int64] = [
      apps[0].url: 300_000_000, apps[1].url: 3_900_000_000, apps[2].url: 39_500_000_000,
    ]
    let list = FirstApp.suggestions(apps, sizes: sizes)
    #expect(list.map(\.app.name) == ["League of Legends", "GoLand"])
    #expect(FirstApp.hiddenCount(apps, sizes: sizes) == 1)
  }

  @Test func knowsTheTestedAppsAndTheRiotGames() {
    let lol = FirstApp.compatibility(of: app("League of Legends", "com.riotgames.leagueoflegends"))
    #expect(lol.level == .works)
    #expect(lol.opensWithRiotClient)
    let tft = FirstApp.compatibility(of: app("Teamfight Tactics"))
    #expect(tft.level == .partly)
    #expect(tft.opensWithRiotClient)
    #expect(FirstApp.compatibility(of: app("GoLand", "com.jetbrains.goland")).level == .works)
    #expect(FirstApp.compatibility(of: app("Blender", "org.blenderfoundation.blender")).level == .untested)
  }

  @Test func preselectsTheLargestAppKnownToWork() {
    let apps = [app("Blender", "org.blenderfoundation.blender"), app("GoLand", "com.jetbrains.goland")]
    let sizes: [URL: Int64] = [apps[0].url: 5_600_000_000, apps[1].url: 3_900_000_000]
    let list = FirstApp.suggestions(apps, sizes: sizes)
    #expect(FirstApp.preselected(list)?.app.name == "GoLand")
    #expect(FirstApp.preselected([]) == nil)
  }

  @Test func estimatesTheUploadAtTheTestedSpeed() {
    #expect(FirstApp.uploadText(bytes: 39_500_000_000, bytesPerSecond: 21_000_000, locale: Locale(identifier: "en_US")) == "about 30 min")
    #expect(FirstApp.uploadText(bytes: 39_500_000_000, bytesPerSecond: nil) == nil)
  }
}
