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
      case .tryAgain, .removeAndMove: problem.retry != nil
      case .checkImage, .fullCheck: problem.app.flatMap { name in drive.apps.first { $0.name == name } } != nil
      default: true
      }
    }
  }

  func perform(_ action: ProblemAction, for problem: Problem) {
    switch action {
    case .tryAgain, .removeAndMove:
      if let retry = problem.retry { Task { await retry() } }
    case .driveSettings:
      nav.show(.settings)
    case .checkImage, .fullCheck:
      let appActions = AppActions(drive: drive, macApps: macApps, nav: nav)
      if let item = appActions.items.first(where: { $0.drive?.name == problem.app }) {
        appActions.perform(action == .checkImage ? .check : .fullCheck, on: item)
      }
    case .refreshList:
      Task {
        async let driveRead: Void = drive.refresh()
        async let macScan: Void = macApps.reload()
        _ = await (driveRead, macScan)
      }
    case .copyInstallCommand:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(ProblemAction.installCommand, forType: .string)
    }
  }
}

struct ProblemBanner: View {
  let problem: Problem
  let actions: ProblemActions
  let onClose: () -> Void

  var body: some View {
    Banner(.failed, message: problem.text, details: problem.details, onClose: onClose) {
      ForEach(actions.actions(for: problem), id: \.self) { action in
        Button(action.title) {
          onClose()
          actions.perform(action, for: problem)
        }
      }
    }
  }
}
