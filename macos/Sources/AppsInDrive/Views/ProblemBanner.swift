import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

@MainActor struct ProblemActions {
  let drive: DriveStore
  let macApps: MacAppsStore
  let nav: Navigation

  func actions(for problem: Problem) -> [ProblemAction] {
    EngineMessage.actions(for: problem.code).filter { action in
      switch action {
      case .tryAgain, .removeAndMove, .removeAndMoveAgain, .checkNow, .checkAgain, .finishMigration, .resumeUpload:
        problem.retry != nil
      case .removeCopied, .removeTemporaryFiles: problem.discard != nil
      case .checkImage, .fullCheck, .chooseLauncher, .chooseInstalledCopy, .removeLock, .openDirectly:
        problem.app.flatMap { name in drive.apps.first { $0.name == name } } != nil
      case .moveToDriveAgain: installedCopy(of: problem) != nil
      case .showInFinder: problem.reveal != nil
      case .copyDetails: problem.details != nil
      default: true
      }
    }
  }

  private func installedCopy(of problem: Problem) -> (InstalledApp, DriveApp)? {
    let items = AppActions(drive: drive, macApps: macApps, nav: nav).items
    guard let item = items.first(where: { $0.drive?.name == problem.app }), let copy = item.drive,
      let installed = item.installed
    else { return nil }
    return (installed, copy)
  }

  func perform(_ action: ProblemAction, for problem: Problem) {
    switch action {
    case .tryAgain, .removeAndMove, .removeAndMoveAgain, .checkNow, .checkAgain, .finishMigration, .resumeUpload:
      if let retry = problem.retry { Task { await retry() } }
    case .removeCopied, .removeTemporaryFiles:
      if let discard = problem.discard { Task { await discard() } }
    case .moveToDriveAgain:
      if let (installed, copy) = installedCopy(of: problem) {
        nav.confirming = .replaceOnDrive(installed: installed, copy: copy, sizeBytes: macApps.sizes[installed.url] ?? 0)
      }
    case .openDirectly:
      if let app = drive.apps.first(where: { $0.name == problem.app }) { drive.launch(app, direct: true) }
    case .driveSettings:
      nav.show(.settings)
    case .checkImage, .fullCheck, .chooseLauncher:
      let appActions = AppActions(drive: drive, macApps: macApps, nav: nav)
      if let item = appActions.items.first(where: { $0.drive?.name == problem.app }) {
        let appAction: AppAction =
          switch action {
          case .checkImage: .check
          case .fullCheck: .fullCheck
          default: .chooseLauncher
          }
        appActions.perform(appAction, on: item)
      }
    case .chooseInstalledCopy:
      if let app = drive.apps.first(where: { $0.name == problem.app }),
        let url = chooseApp(message: String(localized: "Choose the installed copy of \(app.displayName) to compare with its image"))
      {
        drive.verify(app, installedCopy: url, deep: true)
      }
    case .removeLock:
      if let app = drive.apps.first(where: { $0.name == problem.app }) { nav.confirming = .unlock(app) }
    case .showInFinder:
      if let url = problem.reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    case .refreshList:
      Task {
        async let driveRead: Void = drive.refresh()
        async let macScan: Void = macApps.reload()
        _ = await (driveRead, macScan)
      }
    case .openStorageSettings:
      NSWorkspace.shared.open(ProblemAction.storageSettings)
    case .copyInstallCommand:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(ProblemAction.installCommand, forType: .string)
    case .copyDetails:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString([problem.text, problem.details].compactMap { $0 }.joined(separator: "\n\n"), forType: .string)
    }
  }
}

struct ProblemBanner: View {
  let problem: Problem
  let actions: ProblemActions
  let onClose: () -> Void

  var body: some View {
    let kind: BannerKind = EngineMessage.tone(for: problem.code) == .attention ? .attention : .failed
    Banner(kind, message: problem.text, details: problem.details, onClose: onClose) {
      ForEach(actions.actions(for: problem), id: \.self) { action in
        Button(action.title) {
          if action != .copyDetails && action != .copyInstallCommand { onClose() }
          actions.perform(action, for: problem)
        }
      }
    }
  }
}
