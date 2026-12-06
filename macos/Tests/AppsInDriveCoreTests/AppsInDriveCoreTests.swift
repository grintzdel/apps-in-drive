import Foundation
import Testing
@testable import AppsInDriveCore

@Suite struct PorcelainTests {
  @Test func parsesOneAppPerLine() {
    let out = "lol\tLeague of Legends.app\t1.0\t41000000\t20000\t512\t1\t/Applications/League of Legends.app\t/Applications/Client Riot.app\tcom.riotgames.LeagueofLegends.LeagueClient\n"
      + "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\n"
    let apps = Porcelain.apps(out)
    #expect(apps.count == 2)
    #expect(apps[0] == DriveApp(
      name: "lol", appFile: "League of Legends.app", version: "1.0",
      driveKB: 41_000_000, localKB: 20_000, shadowKB: 512, isMounted: true,
      link: "/Applications/League of Legends.app", launcher: "/Applications/Client Riot.app",
      bundleID: "com.riotgames.LeagueofLegends.LeagueClient"))
    #expect(apps[1].link == nil)
    #expect(apps[1].launcher == nil)
    #expect(apps[1].isMounted == false)
    #expect(apps[1].displayName == "GoLand")
  }

  @Test func ignoresMalformedLines() {
    #expect(Porcelain.apps("garbage\n\n").isEmpty)
  }

  @Test func parsesTheDriveSummary() {
    let summary = Porcelain.drive("r2\tr2:apps-in-drive\t2420796\t20G\t54000000\n")
    #expect(summary == DriveSummary(kind: "r2", remote: "r2:apps-in-drive", cacheKB: 2_420_796, cacheMax: "20G", freeKB: 54_000_000))
  }
}

@Suite struct DriveSettingsTests {
  @Test func roundTripsThroughTheConfFile() {
    let settings = DriveSettings(
      provider: .r2, endpoint: "https://abc.r2.cloudflarestorage.com", region: "auto",
      bucket: "apps-in-drive", remote: "", cacheMax: "20G")
    #expect(DriveSettings.parse(settings.serialized) == settings)
  }

  @Test func defaultsToICloudWhenEmpty() {
    #expect(DriveSettings.parse("").provider == .icloud)
  }

  @Test func neverWritesSecrets() {
    let text = DriveSettings(provider: .s3, endpoint: "e", region: "r", bucket: "b", remote: "", cacheMax: "5G").serialized
    #expect(!text.lowercased().contains("secret"))
    #expect(!text.lowercased().contains("key"))
  }

  @Test func exposesTheRemoteUsedByTheEngine() {
    #expect(DriveSettings(provider: .r2, endpoint: "", region: "", bucket: "apps", remote: "", cacheMax: "").engineRemote == "r2:apps")
    #expect(DriveSettings(provider: .s3, endpoint: "", region: "", bucket: "apps", remote: "", cacheMax: "").engineRemote == "s3:apps")
    #expect(DriveSettings(provider: .rclone, endpoint: "", region: "", bucket: "", remote: "b2:x", cacheMax: "").engineRemote == "b2:x")
    #expect(DriveSettings(provider: .icloud, endpoint: "", region: "", bucket: "", remote: "", cacheMax: "").engineRemote == nil)
  }
}

@Suite struct R2AddressTests {
  @Test func acceptsTheS3AddressWithTheBucket() {
    let parsed = R2Address.parse("https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com/apps-in-drive")
    #expect(parsed?.endpoint == "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com")
    #expect(parsed?.bucket == "apps-in-drive")
  }

  @Test func acceptsTheS3AddressAlone() {
    let parsed = R2Address.parse("  https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com/ ")
    #expect(parsed?.endpoint == "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com")
    #expect(parsed?.bucket == nil)
  }

  @Test func acceptsABareAccountID() {
    #expect(R2Address.parse("0123456789abcdef0123456789abcdef")?.endpoint
      == "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com")
  }

  @Test func acceptsAJurisdictionEndpoint() {
    #expect(R2Address.parse("https://0123456789abcdef0123456789abcdef.eu.r2.cloudflarestorage.com")?.endpoint
      == "https://0123456789abcdef0123456789abcdef.eu.r2.cloudflarestorage.com")
  }

  @Test func rejectsAnythingElse() {
    #expect(R2Address.parse("https://example.com/apps-in-drive") == nil)
    #expect(R2Address.parse("hello") == nil)
  }
}

@Suite struct SlugTests {
  @Test func matchesTheEngineNaming() {
    #expect(Slug.make("League of Legends.app") == "league-of-legends")
    #expect(Slug.make("GoLand.app") == "goland")
    #expect(Slug.make("  Café Crème 2.app") == "caf-cr-me-2")
  }
}

@Suite struct RcloneProgressTests {
  @Test func readsThePercentageOfAStatsLine() {
    let line = "2026/11/30 15:28:47 NOTICE:     2.622 GiB / 3.856 GiB, 68%, 30.380 MiB/s, ETA 41s (xfr#333/501)"
    #expect(RcloneProgress.fraction(in: line) == 0.68)
  }

  @Test func ignoresOtherLines() {
    #expect(RcloneProgress.fraction(in: "Copying the app into the image…") == nil)
  }
}

@Suite struct RcloneImportTests {
  @Test func readsAnR2RemoteFromAConfigDump() throws {
    let dump = """
      {"r2":{"type":"s3","provider":"Cloudflare","endpoint":"https://abc.r2.cloudflarestorage.com","access_key_id":"AK","secret_access_key":"SK","region":"auto"}}
      """
    let imported = try #require(RcloneImport.s3Remote(named: "r2", inDump: Data(dump.utf8)))
    #expect(imported.endpoint == "https://abc.r2.cloudflarestorage.com")
    #expect(imported.accessKeyID == "AK")
    #expect(imported.secretAccessKey == "SK")
    #expect(imported.isCloudflare)
  }

  @Test func ignoresRemotesThatAreNotS3() {
    let dump = #"{"gd":{"type":"drive"}}"#
    #expect(RcloneImport.s3Remote(named: "gd", inDump: Data(dump.utf8)) == nil)
  }
}

@Suite struct InstalledAppsTests {
  @Test func listsRealAppsAndSkipsLinksAndAppleApps() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("apps-in-drive-scan-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try makeApp(in: dir, name: "Big Game", bundleID: "io.example.game", version: "4.2", payloadBytes: 3_000_000)
    try makeApp(in: dir, name: "Notes Clone", bundleID: "com.apple.fake", version: "1", payloadBytes: 10)
    try FileManager.default.createSymbolicLink(
      at: dir.appendingPathComponent("Linked.app"), withDestinationURL: dir.appendingPathComponent("Big Game.app"))
    try Data().write(to: dir.appendingPathComponent("readme.txt"))

    let apps = InstalledApps.scan([dir, dir.appendingPathComponent("missing")])

    #expect(apps.map(\.name) == ["Big Game"])
    #expect(apps[0].bundleID == "io.example.game")
    #expect(apps[0].version == "4.2")
    #expect(InstalledApps.allocatedSize(of: apps[0].url) >= 3_000_000)
  }

  @Test func readsAnyChosenAppEvenOneFromApple() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("apps-in-drive-read-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try makeApp(in: dir, name: "Xcode", bundleID: "com.apple.dt.Xcode", version: "26.1", payloadBytes: 10)
    let app = InstalledApps.read(dir.appendingPathComponent("Xcode.app"))
    #expect(app?.name == "Xcode")
    #expect(app?.version == "26.1")
    #expect(InstalledApps.read(dir.appendingPathComponent("notes.txt")) == nil)
  }

  private func makeApp(in dir: URL, name: String, bundleID: String, version: String, payloadBytes: Int) throws {
    let contents = dir.appendingPathComponent("\(name).app/Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version, "CFBundleName": name]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: contents.appendingPathComponent("Info.plist"))
    try Data(repeating: 1, count: payloadBytes).write(to: contents.appendingPathComponent("payload"))
  }
}

@Suite struct EngineEnvironmentTests {
  @Test func addsHomebrewToThePathOfGUIProcesses() {
    let env = EngineEnvironment.make(base: ["PATH": "/usr/bin:/bin"], keys: nil)
    #expect(env["PATH"]?.hasPrefix("/opt/homebrew/bin:/usr/local/bin:") == true)
    #expect(env["PATH"]?.hasSuffix("/usr/bin:/bin") == true)
  }

  @Test func passesStorageKeysOnlyWhenGiven() {
    let withKeys = EngineEnvironment.make(base: [:], keys: StorageKeys(accessKeyID: "AK", secretAccessKey: "SK"))
    #expect(withKeys["APPS_IN_DRIVE_ACCESS_KEY_ID"] == "AK")
    #expect(withKeys["APPS_IN_DRIVE_SECRET_ACCESS_KEY"] == "SK")
    #expect(EngineEnvironment.make(base: [:], keys: nil)["APPS_IN_DRIVE_ACCESS_KEY_ID"] == nil)
  }

  @Test func asksTheEngineToAnnounceItsSteps() {
    #expect(EngineEnvironment.make(base: [:], keys: nil)["APPS_IN_DRIVE_STEPS"] == "1")
  }

  @Test func dropsOverridesThatWouldBypassDriveConf() {
    let env = EngineEnvironment.make(base: ["APPS_IN_DRIVE_REMOTE": "x:y", "APPS_IN_DRIVE_ROOT": "/tmp"], keys: nil)
    #expect(env["APPS_IN_DRIVE_REMOTE"] == nil)
    #expect(env["APPS_IN_DRIVE_ROOT"] == nil)
  }
}

@Suite struct PorcelainCheckTests {
  @Test func readsTheLastCheckAndTheFingerprint() {
    let app = Porcelain.apps(
      "tft\tTeamfight Tactics.app\t5.7.4\t12035780\t0\t0\t0\t\t\tcom.riotgames.league.teamfighttactics\t2026-11-30T23:40:12\t1\n"
    ).first
    #expect(app?.lastCheck == "2026-11-30T23:40:12")
    #expect(app?.hasFingerprint == true)
  }

  @Test func treatsOlderOutputAsNeverChecked() {
    let app = Porcelain.apps("goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\n").first
    #expect(app?.lastCheck == nil)
    #expect(app?.hasFingerprint == false)
  }
}

@Suite struct CacheLimitTests {
  private let row = "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\t\t1\tread\t\t\t"

  @Test func readsTheCacheLimitInKB() {
    let app = Porcelain.apps(row + "\t2097152\n").first
    #expect(app?.cacheLimitKB == 2_097_152)
  }

  @Test func readsAnEmptyCacheLimitAsNoLimit() {
    let apps = Porcelain.apps(row + "\t\n")
    #expect(apps.count == 1)
    #expect(apps.first?.cacheLimitKB == nil)
  }

  @Test func readsTheOutputOfEnginesWithoutCacheLimit() {
    let apps = Porcelain.apps(row + "\n")
    #expect(apps.count == 1)
    #expect(apps.first?.cacheLimitKB == nil)
    #expect(apps.first?.hasFingerprint == true)
  }

  @Test func offersTheUsualLimits() {
    #expect(CacheLimit.choicesKB(current: nil) == [1_048_576, 2_097_152, 5_242_880, 10_485_760, 20_971_520])
    #expect(CacheLimit.choicesKB(current: 5_242_880) == CacheLimit.choicesKB(current: nil))
  }

  @Test func addsTheCurrentLimitWhenItIsNotAUsualOne() {
    #expect(CacheLimit.choicesKB(current: 1_572_864) == [1_048_576, 1_572_864, 2_097_152, 5_242_880, 10_485_760, 20_971_520])
  }

  @Test func passesTheLimitToTheEngineInKB() {
    #expect(CacheLimit.argument(2_097_152) == "2097152K")
    #expect(CacheLimit.argument(nil) == "none")
  }
}

@Suite struct PreviousVersionTests {
  private let row = "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\t\t1\tread\t\t\t\t\t3.4\t12800"

  @Test func readsTheSizeOfThePreviousVersionInKB() {
    let app = Porcelain.apps(row + "\t48128\n").first
    #expect(app?.previousVersionKB == 48_128)
    #expect(app?.hasPreviousVersion == true)
  }

  @Test func readsAPreviousVersionSmallerThanOneKB() {
    #expect(Porcelain.apps(row + "\t0\n").first?.hasPreviousVersion == true)
  }

  @Test func readsAnEmptyFieldAsNoPreviousVersion() {
    let apps = Porcelain.apps(row + "\t\n")
    #expect(apps.count == 1)
    #expect(apps.first?.previousVersionKB == nil)
    #expect(apps.first?.hasPreviousVersion == false)
  }

  @Test func readsTheOutputOfEnginesWithoutVersions() {
    let app = Porcelain.apps(row + "\n").first
    #expect(app?.hasPreviousVersion == false)
    #expect(app?.lastDownloadedKB == 12_800)
  }
}

@Suite struct LastLaunchTests {
  private let row = "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\t\t1\tread\t\t\t\t"

  @Test func readsTheLaunchTimeAndTheDownloadOfTheLastSession() {
    let app = Porcelain.apps(row + "\t3.4\t12800\n").first
    #expect(app?.lastLaunchSeconds == 3.4)
    #expect(app?.lastDownloadedKB == 12_800)
  }

  @Test func readsEmptyFieldsAsNoSessionYet() {
    let apps = Porcelain.apps(row + "\t\t\n")
    #expect(apps.count == 1)
    #expect(apps.first?.lastLaunchSeconds == nil)
    #expect(apps.first?.lastDownloadedKB == nil)
  }

  @Test func readsTheOutputOfEnginesWithoutSessionStatistics() {
    let apps = Porcelain.apps(row + "\n")
    #expect(apps.count == 1)
    #expect(apps.first?.lastLaunchSeconds == nil)
    #expect(apps.first?.lastDownloadedKB == nil)
    #expect(apps.first?.hasFingerprint == true)
  }

  @Test func readsTheOutputOfEnginesWithTheCacheLimitOnly() {
    let app = Porcelain.apps(row.dropLast() + "\t2097152\n").first
    #expect(app?.cacheLimitKB == 2_097_152)
    #expect(app?.lastLaunchSeconds == nil)
  }

  private let posix = Locale(identifier: "en_US_POSIX")

  @Test func showsShortLaunchesToATenthOfASecond() {
    #expect(LastLaunch.text(seconds: 2.44, locale: posix) == "2.4 sec")
    #expect(LastLaunch.text(seconds: 0.04, locale: posix) == "0.0 sec")
  }

  @Test func showsLongerLaunchesInWholeSeconds() {
    #expect(LastLaunch.text(seconds: 12.6, locale: posix) == "13 sec")
    #expect(LastLaunch.text(seconds: 150.2, locale: posix) == "2 min, 30 sec")
  }

  @Test func usesTheDecimalSeparatorOfTheLocale() {
    #expect(LastLaunch.text(seconds: 2.4, locale: Locale(identifier: "fr_FR")) == "2,4\u{202F}s")
    #expect(LastLaunch.text(seconds: 150.2, locale: Locale(identifier: "fr_FR")) == "2\u{00A0}min et 30\u{202F}s")
  }
}

@Suite struct MoveProgressTests {
  @Test func startsWithTheCopy() {
    #expect(MoveProgress().step == .copy)
  }

  @Test func followsTheEngineSteps() {
    var progress = MoveProgress()
    progress.read("@check")
    #expect(progress.step == .check)
    #expect(progress.fraction == nil)
    progress.read("@upload")
    progress.read("2026/11/30 23:12:00 NOTICE:    5.234 GiB / 11.477 GiB, 45%, 22.131 MiB/s, ETA 4m48s")
    #expect(progress.step == .upload)
    #expect(progress.fraction == 0.45)
    progress.read("@verify")
    #expect(progress.step == .verify)
    #expect(progress.fraction == nil)
  }

  @Test func ignoresOrdinaryLines() {
    var progress = MoveProgress()
    progress.read("@upload")
    progress.read("Envoi vers r2:apps-in-drive/teamfight-tactics…")
    #expect(progress.step == .upload)
    #expect(progress.fraction == nil)
  }

  @Test func measuresTheCopyByTheImageSize() {
    var progress = MoveProgress()
    progress.copied(bytes: 500, of: 1000)
    #expect(progress.fraction == 0.5)
    progress.copied(bytes: 1500, of: 1000)
    #expect(progress.fraction == 0.99)
  }

  @Test func ignoresCopySizesOnceTheCopyIsOver() {
    var progress = MoveProgress()
    progress.read("@check")
    progress.copied(bytes: 500, of: 1000)
    #expect(progress.fraction == nil)
  }

  @Test func numbersTheSteps() {
    #expect(MoveProgress.Step.allCases.map(\.number) == [1, 2, 3, 4])
  }
}

@Suite struct DriveCopyTests {
  let tft = InstalledApp(
    url: URL(fileURLWithPath: "/Applications/Teamfight Tactics.app"), name: "Teamfight Tactics",
    bundleID: "com.riotgames.league.teamfighttactics", version: "5.7.4")

  func driveApp(name: String, bundleID: String?) -> DriveApp {
    DriveApp(
      name: name, appFile: "Teamfight Tactics.app", version: "5.7.4", driveKB: 1, localKB: 0, shadowKB: 0,
      isMounted: false, link: nil, launcher: nil, bundleID: bundleID)
  }

  @Test func findsTheDriveCopyOfAnInstalledApp() {
    let drive = [driveApp(name: "goland", bundleID: "com.jetbrains.goland"),
      driveApp(name: "teamfight-tactics", bundleID: "com.riotgames.league.teamfighttactics")]
    #expect(InstalledApps.driveCopy(of: tft, in: drive)?.name == "teamfight-tactics")
  }

  @Test func neverMatchesAppsWithoutBundleID() {
    let unnamed = InstalledApp(url: URL(fileURLWithPath: "/Applications/X.app"), name: "X", bundleID: nil, version: nil)
    #expect(InstalledApps.driveCopy(of: unnamed, in: [driveApp(name: "x", bundleID: nil)]) == nil)
  }
}

@Suite struct EngineStreamTests {
  @Test func deliversLinesWhileTheProcessIsStillRunning() async throws {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("engine-stream-\(UUID().uuidString).sh")
    try "printf 'starting\\n' >&2\nprintf '@open\\n' >&2\nsleep 5\n".write(to: script, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: script) }
    let engine = AppsInDriveEngine(script: script, environment: { [:] })
    let start = Date()
    var elapsed: TimeInterval?
    for try await line in engine.lines([]) where line == "@open" {
      elapsed = Date().timeIntervalSince(start)
      break
    }
    #expect(try #require(elapsed) < 2)
  }

  @Test func stoppingTheTaskEndsEveryProcessTheEngineStarted() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("engine-stop-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let script = folder.appendingPathComponent("engine.sh")
    let pidFile = folder.appendingPathComponent("child.pid")
    try "sh -c 'sleep 30' &\nprintf '%s\\n' $! >'\(pidFile.path)'\nprintf '@progress done=1 total=2\\n' >&2\nwait\n"
      .write(to: script, atomically: true, encoding: .utf8)
    let engine = AppsInDriveEngine(script: script, environment: { [:] })
    let task = Task {
      for try await line in engine.lines([]) where line.hasPrefix("@progress") {
        try await Task.sleep(for: .seconds(30))
      }
    }
    var child: pid_t?
    for _ in 0..<50 where child == nil {
      try await Task.sleep(for: .milliseconds(100))
      child = (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    let pid = try #require(child)
    task.cancel()
    var alive = true
    for _ in 0..<30 where alive {
      try await Task.sleep(for: .milliseconds(100))
      alive = kill(pid, 0) == 0
    }
    if alive { kill(pid, SIGKILL) }
    #expect(!alive)
  }
}

@Suite(.serialized) struct KeychainMigrationTests {
  let legacy = "apps-in-drive-test-legacy-\(UUID().uuidString)"
  let current = "apps-in-drive-test-\(UUID().uuidString)"
  let keys = StorageKeys(accessKeyID: "AK", secretAccessKey: "SK")

  @Test func movesKeysFromTheLegacyService() throws {
    defer { Keychain.deleteStorageKeys(service: legacy); Keychain.deleteStorageKeys(service: current) }
    try Keychain.save(keys, service: legacy)
    Keychain.migrate(from: legacy, to: current)
    #expect(Keychain.storageKeys(service: current) == keys)
    #expect(Keychain.storageKeys(service: legacy) == nil)
  }

  @Test func keepsKeysAlreadySavedUnderTheCurrentService() throws {
    defer { Keychain.deleteStorageKeys(service: legacy); Keychain.deleteStorageKeys(service: current) }
    let newer = StorageKeys(accessKeyID: "AK2", secretAccessKey: "SK2")
    try Keychain.save(keys, service: legacy)
    try Keychain.save(newer, service: current)
    Keychain.migrate(from: legacy, to: current)
    #expect(Keychain.storageKeys(service: current) == newer)
  }
}

@Suite struct MoveAvailabilityTests {
  let game = InstalledApp(
    url: URL(fileURLWithPath: "/Applications/Big Game.app"), name: "Big Game", bundleID: "io.example.game", version: "1")
  let copy = DriveApp(
    name: "big-game", appFile: "Big Game.app", version: "1", driveKB: 1, localKB: 0, shadowKB: 0,
    isMounted: false, link: nil, launcher: nil, bundleID: "io.example.game")

  @Test func waitsForTheDriveListBeforeOfferingAMove() {
    let state = InstalledApps.moveAvailability(
      of: game, driveApps: [], driveListLoaded: false, isConfigured: true, movingNames: [])
    #expect(state == .driveListLoading)
  }

  @Test func offersTheMoveOnceTheListIsKnownAndTheAppIsNotThere() {
    let state = InstalledApps.moveAvailability(
      of: game, driveApps: [], driveListLoaded: true, isConfigured: true, movingNames: [])
    #expect(state == .available)
  }

  @Test func showsTheDriveCopyInsteadOfAMove() {
    let state = InstalledApps.moveAvailability(
      of: game, driveApps: [copy], driveListLoaded: true, isConfigured: true, movingNames: [])
    #expect(state == .onDrive(copy))
  }

  @Test func neverOffersASecondMoveWhileOneIsRunning() {
    let state = InstalledApps.moveAvailability(
      of: game, driveApps: [], driveListLoaded: true, isConfigured: true, movingNames: ["big-game"])
    #expect(state == .moving)
  }

  @Test func asksForTheDriveSettingsFirst() {
    let state = InstalledApps.moveAvailability(
      of: game, driveApps: [], driveListLoaded: false, isConfigured: false, movingNames: [])
    #expect(state == .driveNotConfigured)
  }

  @Test func refusesANameAlreadyUsedOnTheDrive() {
    #expect(InstalledApps.nameProblem("big-game", driveApps: [copy]) == "\"big-game\" is already used on the drive")
    #expect(InstalledApps.nameProblem("Big Game", driveApps: []) == "Use lowercase letters, digits and dashes")
    #expect(InstalledApps.nameProblem("", driveApps: []) == "Give it a name for the drive")
    #expect(InstalledApps.nameProblem("big-game-2", driveApps: [copy]) == nil)
  }
}

@Suite struct DriveListTrackerTests {
  @Test func startsUnknown() {
    #expect(DriveListTracker().isKnown == false)
  }

  @Test func becomesKnownWhenAReadSucceeds() {
    var tracker = DriveListTracker()
    let accepted = tracker.loaded(ticket: tracker.ticket)
    #expect(accepted)
    #expect(tracker.isKnown)
  }

  @Test func ignoresAReadStartedBeforeTheDriveChanged() {
    var tracker = DriveListTracker()
    let stale = tracker.ticket
    tracker.driveChanged()
    let accepted = tracker.loaded(ticket: stale)
    #expect(accepted == false)
    #expect(tracker.isKnown == false)
  }

  @Test func forgetsTheListWhenTheDriveChanges() {
    var tracker = DriveListTracker()
    _ = tracker.loaded(ticket: tracker.ticket)
    tracker.driveChanged()
    #expect(tracker.isKnown == false)
  }

  @Test func forgetsTheListWhenAReadFails() {
    var tracker = DriveListTracker()
    _ = tracker.loaded(ticket: tracker.ticket)
    tracker.failed(ticket: tracker.ticket)
    #expect(tracker.isKnown == false)
  }

  @Test func aStaleFailureDoesNotForgetTheNewList() {
    var tracker = DriveListTracker()
    let stale = tracker.ticket
    tracker.driveChanged()
    _ = tracker.loaded(ticket: tracker.ticket)
    tracker.failed(ticket: stale)
    #expect(tracker.isKnown)
  }
}

@Suite struct VerifyArgumentsTests {
  func app(fingerprint: Bool) -> DriveApp {
    DriveApp(
      name: "lol", appFile: "League of Legends.app", version: "1", driveKB: 1, localKB: 0, shadowKB: 0,
      isMounted: false, link: nil, launcher: nil, bundleID: "com.riotgames.lol", hasFingerprint: fingerprint)
  }
  let installed = URL(fileURLWithPath: "/Applications/League of Legends.app")

  @Test func checksTheFingerprintWhenTheImageHasOne() {
    #expect(VerifyArguments.make(for: app(fingerprint: true), installedCopy: installed) == ["verify", "lol"])
  }

  @Test func runsAFullCheckAgainstTheInstalledCopyWhenThereIsNoFingerprint() {
    #expect(VerifyArguments.make(for: app(fingerprint: false), installedCopy: installed)
      == ["verify", "lol", "--deep", "--against", "/Applications/League of Legends.app"])
  }

  @Test func runsAFullCheckAloneWithoutAnInstalledCopy() {
    #expect(VerifyArguments.make(for: app(fingerprint: false), installedCopy: nil) == ["verify", "lol", "--deep"])
  }
}

@Suite struct RcloneDriveConversionTests {
  let r2 = ImportedS3Remote(
    endpoint: "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com", region: "auto",
    accessKeyID: "AK", secretAccessKey: "SK", isCloudflare: true)

  @Test func namesTheRemoteOfAnRcloneDrive() {
    #expect(RcloneImport.remoteName(of: "r2:appdrive") == "r2")
    #expect(RcloneImport.remoteName(of: "/Volumes/NAS/apps") == nil)
  }

  @Test func turnsAnR2RemoteIntoAnR2Drive() throws {
    let settings = try #require(RcloneImport.driveSettings(remote: "r2:appdrive", imported: r2, cacheMax: "50G"))
    #expect(settings == DriveSettings(
      provider: .r2, endpoint: r2.endpoint, region: "auto", bucket: "appdrive", remote: "", cacheMax: "50G"))
    #expect(settings.engineRemote == "r2:appdrive")
  }

  @Test func turnsAnotherS3RemoteIntoAnS3Drive() throws {
    let b2 = ImportedS3Remote(
      endpoint: "https://s3.eu-central-003.backblazeb2.com", region: "eu-central-003",
      accessKeyID: "AK", secretAccessKey: "SK", isCloudflare: false)
    let settings = try #require(RcloneImport.driveSettings(remote: "b2:apps/", imported: b2, cacheMax: "20G"))
    #expect(settings.provider == .s3)
    #expect(settings.bucket == "apps")
    #expect(settings.region == "eu-central-003")
  }

  @Test func refusesAFolderInsideTheBucket() {
    #expect(RcloneImport.driveSettings(remote: "r2:appdrive/games", imported: r2, cacheMax: "20G") == nil)
    #expect(RcloneImport.driveSettings(remote: "r2:", imported: r2, cacheMax: "20G") == nil)
  }
}

@Suite struct PorcelainCacheRuleTests {
  @Test func readsAnAppKeptWholeOnTheMac() {
    let app = Porcelain.apps("lol\tLeague of Legends.app\t1\t1\t0\t0\t0\t\t\tcom.riot\t\t1\tall\n").first
    #expect(app?.keepsWholeApp == true)
  }

  @Test func keepsOnlyWhatTheAppReadsByDefault() {
    #expect(Porcelain.apps("lol\tLeague of Legends.app\t1\t1\t0\t0\t0\t\t\tcom.riot\t\t1\tread\n").first?.keepsWholeApp == false)
    #expect(Porcelain.apps("goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\n").first?.keepsWholeApp == false)
  }
}

@Suite struct PorcelainWriteLockTests {
  private func app(_ lock: String) -> DriveApp? {
    Porcelain.apps("lol\tLeague of Legends.app\t1\t1\t0\t0\t0\t\t\tcom.riot\t\t1\tread\t\(lock)\n").first
  }

  @Test func readsTheMacThatWritesTheApp() {
    let lock = app("Studio Mac\t2026-12-02T03:00:00Z\tother")?.writeLock
    #expect(lock == WriteLock(holder: "Studio Mac", since: "2026-12-02T03:00:00Z", state: .otherMac))
  }

  @Test func readsALockHeldByThisMacOrAbandoned() {
    #expect(app("MacBook\t2026-12-02T03:00:00Z\tmine")?.writeLock?.state == .thisMac)
    #expect(app("Studio Mac\t2026-12-01T03:00:00Z\tstale")?.writeLock?.state == .abandoned)
  }

  @Test func treatsAnEmptyOrOlderOutputAsUnlocked() {
    #expect(app("\t\t")?.writeLock == nil)
    #expect(Porcelain.apps("goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\n").first?.writeLock == nil)
  }

  @Test func ignoresAnUnknownLockState() {
    #expect(app("Studio Mac\t2026-12-02T03:00:00Z\tsomething")?.writeLock == nil)
  }
}

@Suite struct LocalChangesTests {
  @Test func offersToKeepChangesTheSizeOfAnUpdate() {
    #expect(LocalChanges.looksLikeAnUpdate(shadowKB: 300_000, isMounted: false))
  }

  @Test func staysQuietAboutTheLogsAndSettingsOfNormalSessions() {
    #expect(!LocalChanges.looksLikeAnUpdate(shadowKB: 75_000, isMounted: false))
  }

  @Test func waitsForTheAppToBeEjected() {
    #expect(!LocalChanges.looksLikeAnUpdate(shadowKB: 3_000_000, isMounted: true))
  }

  @Test func canKeepAnyChangeOnceTheAppIsEjected() {
    #expect(LocalChanges.canKeep(shadowKB: 1, isMounted: false))
    #expect(!LocalChanges.canKeep(shadowKB: 0, isMounted: false))
    #expect(!LocalChanges.canKeep(shadowKB: 1, isMounted: true))
  }
}

@Suite struct StorageCostTests {
  private let gb: Int64 = 1_000_000_000 / 1024

  @Test func readsTheStorageServiceOfTheDrive() {
    let summary = Porcelain.drive("rclone\tr2:appdrive\t0\t20G\t54000000\tcloudflare\n")
    #expect(summary?.storage == "cloudflare")
    #expect(Porcelain.drive("icloud\t/x\t0\t20G\t1\t\n")?.storage == nil)
    #expect(Porcelain.drive("r2\tr2:a\t0\t20G\t1\n")?.storage == nil)
  }

  @Test func readsWhetherFilesOfTheOlderVersionStillWaitToMove() {
    #expect(Porcelain.drive("icloud\t/x\t0\t20G\t1\t\tlegacy\n")?.migrationPending == true)
    #expect(Porcelain.drive("icloud\t/x\t0\t20G\t1\t\t\n")?.migrationPending == false)
    #expect(Porcelain.drive("r2\tr2:a\t0\t20G\t1\n")?.migrationPending == false)
  }

  @Test func chargesR2OnlyBeyondItsFreeTenGigabytes() {
    #expect(StorageCost.monthlyUSD(storage: "cloudflare", kb: 8 * gb) == 0)
    let cost = StorageCost.monthlyUSD(storage: "cloudflare", kb: 50 * gb) ?? -1
    #expect(abs(cost - 0.60) < 0.001)
  }

  @Test func billsWasabiForAtLeastOneTerabyte() {
    let cost = StorageCost.monthlyUSD(storage: "wasabi", kb: 50 * gb) ?? -1
    #expect(abs(cost - 7.99) < 0.001)
  }

  @Test func knowsNoPriceForAnUnknownService() {
    #expect(StorageCost.monthlyUSD(storage: "other", kb: 50 * gb) == nil)
    #expect(StorageCost.monthlyUSD(storage: nil, kb: 50 * gb) == nil)
  }

  @Test func writesTheEstimateForTheSummary() {
    #expect(StorageCost.text(storage: "cloudflare", kb: 8 * gb) == "free on Cloudflare R2 (first 10 GB)")
    #expect(StorageCost.text(storage: "backblaze", kb: 195_312_500, locale: Locale(identifier: "en_US")) == "≈ $1.39/month on Backblaze B2")
    #expect(StorageCost.text(storage: "aws", kb: gb / 10, locale: Locale(identifier: "en_US")) == "under $0.01/month on Amazon S3")
    #expect(StorageCost.text(storage: "other", kb: gb) == nil)
  }

  @Test func pricesOneAppAtListPriceWithoutTheFreeTier() {
    let us = Locale(identifier: "en_US")
    #expect(StorageCost.appText(storage: "cloudflare", kb: 8 * gb, locale: us) == "≈ $0.12/month")
    #expect(StorageCost.appText(storage: "wasabi", kb: 50 * gb, locale: us) == "≈ $0.40/month")
    #expect(StorageCost.appText(storage: "aws", kb: gb / 10, locale: us) == "under $0.01/month")
    #expect(StorageCost.appText(storage: "other", kb: gb) == nil)
  }

  @Test func writesThePriceTheWayTheLocaleDoes() {
    let text = StorageCost.text(storage: "backblaze", kb: 195_312_500, locale: Locale(identifier: "fr_FR")) ?? ""
    #expect(text.contains("1,39"))
  }
}

@Suite struct DownloadProgressTests {
  let start = Date(timeIntervalSinceReferenceDate: 0)

  @Test func readsTheEngineProgressLine() {
    var progress = DownloadProgress()
    let read = progress.read("@progress done=250 total=1000", at: start)
    #expect(read)
    #expect(progress.doneBytes == 250)
    #expect(progress.totalBytes == 1000)
    #expect(progress.fraction == 0.25)
  }

  @Test func ignoresOtherLines() {
    var progress = DownloadProgress()
    let lines = ["First launch on this Mac: 12 bands, 16 in parallel…", "@progress done=x total=10", "@open"]
    let read = lines.map { progress.read($0, at: start) }
    #expect(read == [false, false, false])
    #expect(progress.fraction == nil)
  }

  @Test func estimatesNothingBeforeTenSecondsOfData() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000000", at: start)
    progress.read("@progress done=10000 total=1000000", at: start.addingTimeInterval(8))
    #expect(progress.secondsLeft == nil)
  }

  @Test func estimatesAgainFromScratchAfterAResume() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000000", at: start)
    progress.read("@progress done=100000 total=1000000", at: start.addingTimeInterval(10))
    progress.restartEstimate()
    #expect(progress.secondsLeft == nil)
    #expect(progress.fraction == 0.1)
    progress.read("@progress done=110000 total=1000000", at: start.addingTimeInterval(300))
    progress.read("@progress done=150000 total=1000000", at: start.addingTimeInterval(308))
    #expect(progress.secondsLeft == nil)
    progress.read("@progress done=210000 total=1000000", at: start.addingTimeInterval(310))
    #expect(progress.secondsLeft == 79)
  }

  @Test func estimatesFromTheRecentSpeed() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000000", at: start)
    progress.read("@progress done=100000 total=1000000", at: start.addingTimeInterval(10))
    #expect(progress.secondsLeft == 90)
  }

  @Test func usesOnlyTheLastTwentySecondsForTheSpeed() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=10000", at: start)
    progress.read("@progress done=1000 total=10000", at: start.addingTimeInterval(100))
    progress.read("@progress done=2000 total=10000", at: start.addingTimeInterval(110))
    progress.read("@progress done=4000 total=10000", at: start.addingTimeInterval(120))
    #expect(progress.secondsLeft == 40)
  }

  @Test func changesTheShownEstimateAtMostEveryTenSeconds() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000000", at: start)
    progress.read("@progress done=100000 total=1000000", at: start.addingTimeInterval(10))
    progress.read("@progress done=300000 total=1000000", at: start.addingTimeInterval(15))
    #expect(progress.secondsLeft == 90)
    progress.read("@progress done=400000 total=1000000", at: start.addingTimeInterval(20))
    #expect(progress.secondsLeft == 30)
  }

  @Test func raisesTheEstimateOnlyWhenItIsTenPercentHigher() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000000", at: start)
    progress.read("@progress done=500000 total=1000000", at: start.addingTimeInterval(10))
    #expect(progress.secondsLeft == 10)
    progress.read("@progress done=647249 total=1000000", at: start.addingTimeInterval(20))
    #expect(progress.secondsLeft == 10)
    progress.read("@progress done=660000 total=1000000", at: start.addingTimeInterval(40))
    #expect(progress.secondsLeft == 533)
  }

  @Test func needsNoEstimateOnceComplete() {
    var progress = DownloadProgress()
    progress.read("@progress done=0 total=1000", at: start)
    progress.read("@progress done=1000 total=1000", at: start.addingTimeInterval(10))
    #expect(progress.secondsLeft == 0)
  }
}

@Suite struct TimeLeftTests {
  private let en = Locale(identifier: "en_US")

  @Test func saysWhileItEstimates() { #expect(TimeLeft.text(seconds: nil, locale: en) == "estimating time left") }
  @Test func saysLessThanAMinute() { #expect(TimeLeft.text(seconds: 42, locale: en) == "less than 1 min left") }
  @Test func saysAboutOneMinuteFromFortyFiveSeconds() {
    #expect(TimeLeft.text(seconds: 50, locale: en) == "about 1 min left")
    #expect(TimeLeft.text(seconds: 85, locale: en) == "about 1 min left")
    #expect(TimeLeft.span(seconds: 30, locale: en) == "less than 1 min")
  }
  @Test func aPausedTransferSaysWhatItWaitsForInsteadOfATime() {
    #expect(TimeLeft.long(seconds: 600, pause: .unreachable, locale: en) == "Paused until the drive answers")
    #expect(TimeLeft.long(seconds: 600, pause: .offline, locale: en) == "Paused until the network is back")
    #expect(TimeLeft.text(seconds: 600, pause: .unreachable, locale: en) == "paused until the drive answers")
    #expect(TimeLeft.text(seconds: 600, pause: nil, locale: en) == "about 10 min left")
  }
  @Test func roundsToTheMinuteUnderTwentyMinutes() { #expect(TimeLeft.text(seconds: 7 * 60 + 40, locale: en) == "about 8 min left") }
  @Test func roundsToFiveMinutesUnderAnHour() { #expect(TimeLeft.text(seconds: 33 * 60, locale: en) == "about 35 min left") }
  @Test func roundsToTenMinutesFromAnHour() { #expect(TimeLeft.text(seconds: 84 * 60, locale: en) == "about 1 hr, 20 min left") }
  @Test func saysWholeHours() { #expect(TimeLeft.text(seconds: 2 * 3600 + 120, locale: en) == "about 2 hr left") }
}

@Suite struct DownloadLabelTests {
  @Test func takesTheLabelOfTheEngineDownloadLine() {
    #expect(DownloadProgress.label(in: "First launch on this Mac (macOS checks the whole app): 5055 bands, 16 in parallel…")
      == "First launch on this Mac (macOS checks the whole app)")
  }

  @Test func findsNoLabelInOtherLines() {
    #expect(DownloadProgress.label(in: "  done in 12 s") == nil)
    #expect(DownloadProgress.label(in: "@progress done=1 total=2") == nil)
  }
}

@Suite struct RcloneBytesTests {
  @Test func readsTheBytesOfAnRcloneStatsLine() {
    let line = "2026/11/30 23:12:00 NOTICE:    5.234 GiB / 11.477 GiB, 45%, 22.131 MiB/s, ETA 4m48s"
    let bytes = RcloneProgress.bytes(in: line)
    #expect(bytes?.done == 5_619_964_707)
    #expect(bytes?.total == 12_323_334_914)
  }

  @Test func readsPlainBytesAndKibibytes() {
    let bytes = RcloneProgress.bytes(in: "2026/11/30 23:12:00 NOTICE:   512 B / 2.500 KiB, 20%, 0 B/s, ETA -")
    #expect(bytes?.done == 512)
    #expect(bytes?.total == 2560)
  }

  @Test func findsNoBytesInOtherLines() {
    #expect(RcloneProgress.bytes(in: "Uploading to r2:apps-in-drive/teamfight-tactics…") == nil)
  }
}

@Suite struct MoveTimeLeftTests {
  let start = Date(timeIntervalSinceReferenceDate: 0)

  @Test func estimatesTheUploadTimeLeft() {
    var progress = MoveProgress()
    progress.read("@upload", at: start)
    progress.read("2026/11/30 23:12:00 NOTICE:   0 B / 10 MiB, 0%, 0 B/s, ETA -", at: start)
    progress.read("2026/11/30 23:12:10 NOTICE:   1 MiB / 10 MiB, 10%, 102.400 KiB/s, ETA 1m30s", at: start.addingTimeInterval(10))
    #expect(progress.transfer?.secondsLeft == 90)
    #expect(progress.transfer?.totalBytes == 10_485_760)
  }

  @Test func hasNoTransferOutsideTheUpload() {
    var progress = MoveProgress()
    progress.read("@upload", at: start)
    progress.read("2026/11/30 23:12:00 NOTICE:   1 MiB / 10 MiB, 10%, 0 B/s, ETA -", at: start)
    progress.read("@verify", at: start)
    #expect(progress.transfer == nil)
  }
}

@Suite struct LastUseTests {
  private let row = "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\t\t1\tread\t\t\t\t\t3.4\t12800\t\t\t"

  @Test func readsWhenTheAppWasLastUsedAndAWaitingShrink() {
    let app = Porcelain.apps(row + "\t2026-12-04T17:02:00Z\t1\n").first
    #expect(app?.lastUsed == Date(timeIntervalSince1970: 1_796_403_720))
    #expect(app?.shrinkPending == true)
  }

  @Test func readsAnAppNeverUsedHere() {
    let app = Porcelain.apps(row + "\t\t0\n").first
    #expect(app?.lastUsed == nil)
    #expect(app?.shrinkPending == false)
  }

  @Test func readsTheOutputOfEnginesWithoutTheFields() {
    let app = Porcelain.apps(row + "\n").first
    #expect(app?.lastUsed == nil)
    #expect(app?.shrinkPending == false)
    #expect(app?.linkLeadsElsewhere == false)
  }

  @Test func readsALinkThatLeadsToAnOldPlace() {
    #expect(Porcelain.apps(row + "\t\t0\tstale\n").first?.linkLeadsElsewhere == true)
    #expect(Porcelain.apps(row + "\t\t0\t\n").first?.linkLeadsElsewhere == false)
  }
}

@Suite struct FailedCheckTests {
  private let row = "goland\tGoLand.app\t2026.3\t4000000\t0\t0\t0\t\t\tcom.jetbrains.goland\t2026-12-01T10:00:00\t1\tread\t\t\t\t\t3.4\t12800\t"

  @Test func readsAFailedCheckAndHowManyFilesItFound() {
    let app = Porcelain.apps(row + "\t2026-12-03T15:20:07\t3\n").first
    #expect(app?.failedCheck == "2026-12-03T15:20:07")
    #expect(app?.failedCheckFiles == 3)
  }

  @Test func readsEmptyFieldsAsNoFailedCheck() {
    let app = Porcelain.apps(row + "\t\t\n").first
    #expect(app?.failedCheck == nil)
    #expect(app?.failedCheckFiles == nil)
    #expect(app?.lastCheck == "2026-12-01T10:00:00")
  }

  @Test func readsTheOutputOfEnginesWithoutTheField() {
    #expect(Porcelain.apps(row + "\n").first?.failedCheck == nil)
  }
}

@Suite struct CheckDateTests {
  let paris = TimeZone(identifier: "Europe/Paris")!

  @Test func readsTheLocalTimeTheEngineWrites() {
    let date = CheckDate.parse("2026-12-01T02:19:33", timeZone: paris)
    #expect(date?.timeIntervalSince1970 == 1_796_087_973)
  }

  @Test func saysWhenInThePersonsLocale() {
    let text = CheckDate.text("2026-11-30T21:14:00", locale: Locale(identifier: "en_GB"), timeZone: paris)
    #expect(text == "30 November at 21:14")
  }

  @Test func keepsTheEngineTextWhenItCannotReadIt() {
    #expect(CheckDate.text("yesterday") == "yesterday")
  }
}

@Suite struct NoDriveTests {
  @Test func aFreshInstallHasNoDrive() {
    #expect(Porcelain.drive("none\t\t0\t20G\t54000000\t\n")?.hasDrive == false)
  }

  @Test func iCloudAndRemotesAreDrives() {
    #expect(Porcelain.drive("icloud\t/x\t0\t20G\t1\t\n")?.hasDrive == true)
    #expect(Porcelain.drive("r2\tr2:a\t0\t20G\t1\n")?.hasDrive == true)
  }
}
