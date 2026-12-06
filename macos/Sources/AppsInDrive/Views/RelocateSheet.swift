import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct RelocateSheet: View {
  let drive: DriveStore
  let app: DriveApp
  let onClose: () -> Void
  @State private var target: String?

  private var targets: [DriveMoveTarget] { drive.moveTargets(for: app) }
  private var from: String { drive.drive(of: app)?.displayName ?? app.drive }
  private var progress: DriveMoveProgress? {
    if case .relocating(let progress)? = drive.activities[app.name] { return progress }
    return nil
  }
  private var stalled: StalledMove? { drive.stalledMoves[app.name] }
  private var finishedOn: String? {
    drive.finishedMoves[app.name].map { id in drive.drives.first { $0.id == id }?.displayName ?? id }
  }

  var body: some View {
    ConfirmationSheet(
      icon: drive.icon(for: app), title: String(localized: "Move \(app.displayName) to another drive"),
      subtitle: String(localized: "\(Bytes.text(kb: app.driveKB)) on \(from)")
    ) {
      if let progress {
        StepProgress(StepProgressModel(move: progress), style: .expanded)
        note(String(localized: "You can close this window: the move goes on, and the Activity window follows it."))
      } else if let stalled {
        StepProgress(StepProgressModel(move: stalled.progress, stopped: true), style: .expanded)
        Banner(.failed, message: "\(stalled.failure.title). \(stalled.failure.text)")
      } else if let finishedOn {
        Banner(.checked, message: String(localized: "\(app.displayName) is on \(finishedOn), and its copy on \(from) is removed."))
        note(String(localized: "What it needs on this Mac is downloaded again from \(finishedOn) at the next launch."))
      } else {
        choices
      }
    } footer: {
      footer
    }
    .onAppear {
      if progress == nil { drive.forgetFinishedMove(of: app) }
      target = DriveMove.firstChoice(targets)
    }
  }

  private var choices: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Form {
        Picker("Move to", selection: $target) {
          ForEach(targets, id: \.drive.id) { item in
            HStack {
              Label(item.drive.displayName, systemImage: item.drive.symbol)
              if let reason = item.reason { Text(reason).foregroundStyle(Palette.inkMuted) }
            }
            .tag(Optional(item.drive.id))
            .selectionDisabled(item.reason != nil)
          }
        }
        .pickerStyle(.radioGroup)
      }
      .formStyle(.grouped)
      note(
        String(localized: "Apps in Drive copies \(app.displayName) to the new drive, checks the copy, switches the app to it, then removes it from \(from). Until the check passes, the copy on \(from) is untouched and the app opens from there as before.")
      )
      note(
        String(localized: "The data passes through this Mac, both ways. What \(app.displayName) keeps on this Mac is downloaded again from the new drive at the next launch.")
      )
    }
  }

  @ViewBuilder private var footer: some View {
    Spacer()
    if let stalled, progress == nil {
      Button("Close", action: onClose)
      if stalled.failure.canDropCopy {
        Button(stalled.failure.dropTitle, role: .destructive) { Task { await drive.dropMoveCopy(app) } }
      }
      Button(stalled.failure.retryTitle) { drive.relocate(app, to: stalled.target) }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
    } else if progress != nil {
      Button("Close", action: onClose).keyboardShortcut(.defaultAction)
    } else if finishedOn != nil {
      Button("Done", action: onClose).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    } else {
      Button("Cancel", role: .cancel, action: onClose).keyboardShortcut(.cancelAction)
      Button("Move") { if let target { drive.relocate(app, to: target) } }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(target == nil || DriveMove.blocker(app, targets: targets) != nil)
    }
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
  }
}
