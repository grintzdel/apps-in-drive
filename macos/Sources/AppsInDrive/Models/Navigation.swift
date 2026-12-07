import AppKit
import AppsInDriveCore
import Observation

enum Pane: Hashable {
  case library, storage, settings
  case drive(String)
}

enum AppConfirmation: Identifiable {
  case rollback(DriveApp)
  case keepChanges(DriveApp)
  case update(DriveApp)
  case unlock(DriveApp)
  case replaceOnDrive(installed: InstalledApp, copy: DriveApp, sizeBytes: Int64)

  var id: String {
    switch self {
    case .replaceOnDrive(_, let copy, _): "replace:\(copy.name)"
    case .rollback(let app): "rollback:\(app.name)"
    case .keepChanges(let app): "keep:\(app.name)"
    case .update(let app): "update:\(app.name)"
    case .unlock(let app): "unlock:\(app.name)"
    }
  }
}

struct Uninstall: Identifiable {
  var id: URL { app.url }
  let app: InstalledApp
  let copy: DriveApp
}

@MainActor @Observable
final class Navigation {
  var pane: Pane? = .library
  var selection: String?
  var detail: String?
  var showsSetup = false
  var addsDrive = false
  var settingsDrive = DriveInfo.mainID
  var moving: InstalledApp?
  var relocating: DriveApp?
  var uninstalling: Uninstall?
  var confirming: AppConfirmation?
  var findsInLibrary = false

  var driveFilter: String? {
    if case .drive(let id) = pane { return id }
    return nil
  }

  var sheetSubject: LibraryRow? {
    if let moving { return .installed(moving.url) }
    if let relocating { return .drive(relocating.name) }
    if let uninstalling { return .drive(uninstalling.copy.name) }
    switch confirming {
    case .rollback(let app), .keepChanges(let app), .update(let app), .unlock(let app): return .drive(app.name)
    case .replaceOnDrive(_, let copy, _): return .drive(copy.name)
    case nil: return nil
    }
  }

  var sidebarSelection: Pane? {
    get { detail == nil ? pane : nil }
    set { if let newValue { show(newValue) } }
  }

  func show(_ pane: Pane) {
    detail = nil
    showsSetup = false
    self.pane = pane
  }

  func findInLibrary() {
    show(driveFilter.map(Pane.drive) ?? .library)
    findsInLibrary = true
  }
}

@MainActor
struct AppActions {
  let drive: DriveStore
  let macApps: MacAppsStore
  let nav: Navigation

  var items: [LibraryApp] {
    Library.items(
      installed: macApps.apps, driveApps: drive.apps, moving: drive.movingAppNames,
      ownBundleID: Bundle.main.bundleIdentifier)
  }

  var selected: LibraryApp? {
    let items = items
    if let name = nav.detail { return items.first { $0.drive?.name == name } }
    return nav.selection.flatMap { id in items.first { $0.id == id } }
  }

  func sections(for item: LibraryApp?) -> [[AppMenuItem]] {
    AppMenu.sections(
      for: item, isBusy: (item?.isBusy(drive.busyNames) ?? false) || item?.drive.map(drive.isUnreachable) == true,
      moveBlocker: item?.installed.flatMap(moveBlocker), otherDrive: item?.drive.map(drive.otherDrive) ?? .none,
      runsFromImage: item?.drive.map(runsFromImage) ?? false)
  }

  func cacheLimit(for item: LibraryApp?) -> CacheLimitChoice? {
    guard let item, let app = item.drive,
      (drive.drive(of: app)?.provider ?? drive.summary?.kind).map({ $0 != "icloud" }) ?? false
    else { return nil }
    return CacheLimitChoice(
      current: app.cacheLimitKB, isDisabled: app.keepsWholeApp || item.isBusy(drive.busyNames),
      set: { drive.setCacheLimit($0, for: app) })
  }

  private func runsFromImage(_ app: DriveApp) -> Bool {
    guard app.isMounted else { return false }
    let mountPoint = drive.home.appendingPathComponent("mnt/\(app.name)").resolvingSymlinksInPath().path
    return AppMenu.runsFromImage(
      bundlePaths: NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path },
      mountPoint: mountPoint)
  }

  func moveBlocker(_ app: InstalledApp) -> String? {
    if !drive.isConfigured {
      return drive.hasNoDrive ? String(localized: "Set up the drive first.") : String(localized: "Add the keys of the drive in Settings first.")
    }
    if !drive.listLoaded { return String(localized: "Available once the list of apps on the drive is read.") }
    guard let size = macApps.sizes[app.url], let free = drive.summary.map({ $0.freeKB * 1024 }) else { return nil }
    let needed = size + 1_000_000_000
    guard needed > free else { return nil }
    return String(localized: "Needs \(Bytes.text(needed)) free while it moves. \(Bytes.text(free)) free on this Mac.")
  }

  func perform(_ action: AppAction, on item: LibraryApp) {
    let installed = item.installed
    switch (action, item.drive) {
    case (.launch, let app?): drive.launch(app)
    case (.launch, nil):
      if let installed { NSWorkspace.shared.openApplication(at: installed.url, configuration: .init()) }
    case (.showInfo, let app?):
      nav.show(.library)
      nav.selection = item.id
      nav.detail = app.name
    case (.check, let app?): drive.verify(app, installedCopy: installed?.url)
    case (.fullCheck, let app?): drive.verify(app, installedCopy: installed?.url, deep: true)
    case (.update, let app?): nav.confirming = .update(app)
    case (.keepChanges, let app?): nav.confirming = .keepChanges(app)
    case (.rollback, let app?): nav.confirming = .rollback(app)
    case (.eject, let app?): drive.eject(app)
    case (.freeUpSpace, let app?): drive.evict(app)
    case (.keepWhole, let app?): drive.setKeepsWholeApp(!app.keepsWholeApp, for: app)
    case (.chooseLauncher, let app?):
      if let url = chooseApp(message: String(localized: "Choose the app to open instead of \(app.displayName) (e.g. Riot Client)")) {
        drive.setLauncher(url, for: app)
      }
    case (.openDirectly, let app?): drive.setLauncher(nil, for: app)
    case (.repairLink, let app?): drive.repairLink(app)
    case (.moveToDrive, nil): nav.moving = installed
    case (.moveToOtherDrive, let app?): nav.relocating = app
    case (.uninstall, let app?):
      if let installed { nav.uninstalling = Uninstall(app: installed, copy: app) }
    case (.showInFinder, _):
      if let installed { NSWorkspace.shared.activateFileViewerSelecting([installed.url]) }
    default: break
    }
  }

  func moveAnyApp() async {
    if let item = selected, item.drive == nil, let installed = item.installed, moveBlocker(installed) == nil {
      nav.moving = installed
      return
    }
    guard let url = chooseApp(message: String(localized: "Choose the app to move to the drive")), let app = InstalledApps.read(url) else {
      return
    }
    await macApps.add(app)
    nav.show(.library)
    nav.moving = app
  }
}
