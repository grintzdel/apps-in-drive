import AppDriveCore
import AppKit
import Foundation
import Observation

enum Activity: Equatable {
  case opening(isOpen: Bool)
  case moving(MoveProgress, detail: String?)
  case working(label: String, detail: String?)
}

@MainActor @Observable
final class DriveStore {
  private(set) var apps: [DriveApp] = []
  private(set) var summary: DriveSummary?
  private(set) var settings: DriveSettings = .empty
  private(set) var hasKeys = false
  private(set) var activities: [String: Activity] = [:]
  private(set) var hasLoaded = false
  var notice: String?
  var error: String?

  let home: URL
  private let engine: AppDriveEngine

  init(home: URL = AppDriveHome.url, script: URL = AppDriveHome.script) {
    self.home = home
    self.engine = AppDriveEngine(script: script) {
      EngineEnvironment.make(base: ProcessInfo.processInfo.environment, keys: Keychain.storageKeys())
    }
    loadSettings()
  }

  var driveKB: Int64 { apps.reduce(0) { $0 + $1.driveKB } }
  var isConfigured: Bool { settings.provider == .icloud || settings.provider == .rclone || hasKeys }

  func loadSettings() {
    if let text = try? String(contentsOf: home.appendingPathComponent("drive.conf"), encoding: .utf8) {
      settings = DriveSettings.parse(text)
    } else if let legacy = try? String(contentsOf: home.appendingPathComponent("remote"), encoding: .utf8) {
      settings = DriveSettings(
        provider: .rclone, endpoint: "", region: "", bucket: "",
        remote: legacy.trimmingCharacters(in: .whitespacesAndNewlines), cacheMax: "20G")
    } else {
      settings = .empty
    }
    hasKeys = Keychain.storageKeys() != nil
  }

  func refresh() async {
    do {
      summary = Porcelain.drive(try await engine.output(["drive", "--porcelain"]))
      apps = Porcelain.apps(try await engine.output(["list", "--porcelain"]))
    } catch {
      self.error = error.localizedDescription
    }
    hasLoaded = true
  }

  func launch(_ app: DriveApp) {
    guard activities[app.name] == nil else { return }
    activities[app.name] = .opening(isOpen: false)
    Task {
      do {
        for try await line in engine.lines(["run", app.name, "--wait"]) where line == "@open" {
          activities[app.name] = .opening(isOpen: true)
        }
      } catch {
        self.error = error.localizedDescription
      }
      activities[app.name] = nil
      await refresh()
    }
  }

  func verify(_ app: DriveApp) {
    let arguments = app.hasFingerprint ? ["verify", app.name] : ["verify", app.name, "--deep"]
    let label = app.hasFingerprint
      ? "Contrôle de \(app.displayName) sur le drive…"
      : "Vérification complète de \(app.displayName) (lecture de toute l'app)…"
    perform(app.name, label: label, arguments) { last in
      self.notice = "\(app.displayName) : \(last ?? "image contrôlée")."
    }
  }

  func update(_ app: DriveApp) {
    perform(app.name, label: "Mise à jour de \(app.displayName) : lance-la, laisse-la se mettre à jour, puis quitte-la",
      ["run", app.name, "--update"])
  }

  func eject(_ app: DriveApp) {
    perform(app.name, label: "Démontage de \(app.displayName)…", ["eject", app.name, "--force"])
  }

  func evict(_ app: DriveApp) {
    perform(app.name, label: "Libération de l'espace de \(app.displayName)…", ["evict", app.name])
  }

  func setLauncher(_ launcher: URL?, for app: DriveApp) {
    perform(app.name, label: "Réglage du lanceur…", ["set", app.name, "launch", launcher?.path ?? ""])
  }

  func icon(for app: DriveApp) -> NSImage? {
    let file = home.appendingPathComponent("icons/\(app.name).png")
    if let image = NSImage(contentsOf: file) { return image }
    guard let id = app.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
      return nil
    }
    let image = NSWorkspace.shared.icon(forFile: url.path)
    saveIcon(image, name: app.name)
    return image
  }

  func move(_ app: InstalledApp, sizeBytes: Int64, name: String, launcher: URL?) {
    let key = "move:\(name)"
    guard activities[key] == nil else { return }
    let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage) ?? 0
    guard free > sizeBytes + 1_000_000_000 else {
      error = "Pas assez d'espace libre : il faut \(Bytes.text(sizeBytes + 1_000_000_000)) le temps de préparer l'image."
      return
    }
    saveIcon(NSWorkspace.shared.icon(forFile: app.url.path), name: name)
    var progress = MoveProgress()
    activities[key] = .moving(progress, detail: nil)
    let image = home.appendingPathComponent("staging/\(name).sparsebundle")
    let watcher = Task.detached(priority: .utility) {
      while !Task.isCancelled {
        let bytes = InstalledApps.allocatedSize(of: image)
        await MainActor.run {
          guard case .moving(var current, let detail) = self.activities[key] else { return }
          current.copied(bytes: bytes, of: sizeBytes)
          self.activities[key] = .moving(current, detail: detail)
        }
        try? await Task.sleep(for: .seconds(1))
      }
    }
    Task {
      defer { watcher.cancel() }
      do {
        for try await line in engine.lines(["pack", app.url.path, "--name", name]) {
          if case .moving(let current, _) = activities[key] { progress = current }
          progress.read(line)
          activities[key] = .moving(progress, detail: line.hasPrefix("@") ? nil : Self.readable(line))
        }
        if let launcher { _ = try await engine.output(["set", name, "launch", launcher.path]) }
        notice = "\(app.name) est sur le drive et son image a été contrôlée. Tu peux le désinstaller du Mac depuis « Sur ce Mac »."
      } catch {
        self.error = "Déplacement de \(app.name) : \(error.localizedDescription)"
      }
      activities[key] = nil
      await refresh()
    }
  }

  func uninstall(_ app: InstalledApp, copy: DriveApp, sizeBytes: Int64?, keepLink: Bool) async -> Bool {
    do {
      try FileManager.default.trashItem(at: app.url, resultingItemURL: nil)
    } catch {
      self.error = "\(app.name) n'a pas pu aller à la corbeille : \(error.localizedDescription)"
      return false
    }
    if keepLink {
      do {
        _ = try await engine.output(["link", copy.name, app.url.path])
      } catch {
        self.error = "\(app.name) est à la corbeille, mais le lien n'a pas pu être créé : \(error.localizedDescription)"
      }
    }
    let freed = sizeBytes.map { " pour récupérer \(Bytes.text($0))" } ?? ""
    notice = "\(app.name) est désinstallé du Mac et reste lançable depuis AppDrive. Vide la corbeille\(freed)."
    return true
  }

  private static func readable(_ line: String) -> String {
    guard let range = line.range(of: "NOTICE:") else { return line }
    return line[range.upperBound...].trimmingCharacters(in: .whitespaces)
  }

  func save(_ newSettings: DriveSettings, keys: StorageKeys?) async -> Bool {
    do {
      _ = try await engine.output(["stop"])
      if let keys { try Keychain.save(keys) }
      try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
      try newSettings.serialized.write(to: home.appendingPathComponent("drive.conf"), atomically: true, encoding: .utf8)
      loadSettings()
      await refresh()
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  func checkConnection() async -> Result<String, Error> {
    do {
      let out = try await engine.output(["check"])
      return .success(out.trimmingCharacters(in: .whitespacesAndNewlines))
    } catch {
      return .failure(error)
    }
  }

  func importFromRclone(remote: String) async -> ImportedS3Remote? {
    do {
      let dump = try await Rclone.output(["config", "dump"])
      return RcloneImport.s3Remote(named: remote, inDump: Data(dump.utf8))
    } catch {
      self.error = error.localizedDescription
      return nil
    }
  }

  func deleteRcloneRemote(_ remote: String) async {
    _ = try? await Rclone.output(["config", "delete", remote])
  }

  private func perform(
    _ key: String, label: String, _ arguments: [String], onSuccess: ((String?) -> Void)? = nil
  ) {
    guard activities[key] == nil else { return }
    activities[key] = .working(label: label, detail: nil)
    Task {
      var last: String?
      do {
        for try await line in engine.lines(arguments) where !line.hasPrefix("@") {
          last = line
          activities[key] = .working(label: label, detail: Self.readable(line))
        }
        onSuccess?(last)
      } catch {
        self.error = error.localizedDescription
      }
      activities[key] = nil
      await refresh()
    }
  }

  private func saveIcon(_ image: NSImage, name: String) {
    let dir = home.appendingPathComponent("icons")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { return }
    try? png.write(to: dir.appendingPathComponent("\(name).png"))
  }
}

enum AppDriveHome {
  static let url = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/AppDrive")

  static var script: URL {
    if let override = ProcessInfo.processInfo.environment["APPDRIVE_BIN"] { return URL(fileURLWithPath: override) }
    return Bundle.main.url(forResource: "appdrive", withExtension: nil) ?? URL(fileURLWithPath: "/usr/local/bin/appdrive")
  }
}

enum Rclone {
  static var path: String? {
    ["/opt/homebrew/bin/rclone", "/usr/local/bin/rclone"].first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func output(_ arguments: [String]) async throws -> String {
    guard let path else { throw EngineError(message: "rclone introuvable : installe-le avec « brew install rclone »") }
    return try await Task.detached {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = arguments
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      try process.run()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { throw EngineError(message: "rclone \(arguments.first ?? "") a échoué") }
      return String(decoding: data, as: UTF8.self)
    }.value
  }
}

enum Bytes {
  static func text(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
  }

  static func text(kb: Int64) -> String { text(kb * 1024) }
}
