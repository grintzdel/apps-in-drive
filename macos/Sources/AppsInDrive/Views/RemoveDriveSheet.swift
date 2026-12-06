import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct RemoveDriveSheet: View {
  let drive: DriveStore
  let info: DriveInfo
  let onRemoved: () -> Void
  let onClose: () -> Void
  @State private var choice: DriveRemovalChoice?
  @State private var target: String?

  private var apps: [DriveApp] { drive.apps(on: info.id) }
  private var targets: [DriveMoveTarget] {
    DriveMove.targets(from: info.id, drives: drive.drives, unreachable: Set(drive.unreachable.keys))
  }
  private var blocker: String? {
    DriveRemoval.confirmBlocker(choice: choice, apps: apps, targets: targets, target: target)
  }

  var body: some View {
    ConfirmationSheet(
      icon: NSImage(systemSymbolName: info.symbol, accessibilityDescription: nil),
      title: String(localized: "Remove \(info.displayName) from Apps in Drive"),
      subtitle: subtitle
    ) {
      VStack(alignment: .leading, spacing: Spacing.m) {
        note(String(localized: "Its keys are deleted from the keychain of this Mac. What happens to the apps on it?"))
        Form {
          Section {
            ForEach(apps) { app in
              LabeledContent(app.displayName, value: Bytes.text(kb: app.driveKB + (app.previousVersionKB ?? 0)))
            }
          }
          Section {
            Picker("Its apps", selection: $choice) {
              ForEach(DriveRemovalChoice.allCases) { item in
                Text(item.title).tag(Optional(item))
              }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            if choice == .move {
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
            }
          } footer: {
            if let choice { note(choice.note) }
          }
        }
        .formStyle(.grouped)
        if let blocker, choice != nil || apps.contains(where: \.isMounted) {
          Label(blocker, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(Palette.inkMuted)
        }
      }
    } footer: {
      Spacer()
      Button("Cancel", role: .cancel, action: onClose).keyboardShortcut(.cancelAction)
      Button(choice?.confirmTitle(appCount: apps.count) ?? String(localized: "Remove Drive"), role: choice == .delete ? .destructive : nil) {
        confirm()
      }
      .buttonStyle(.borderedProminent)
      .tint(choice == .delete ? Palette.error : nil)
      .disabled(blocker != nil)
    }
    .onChange(of: choice) { _, value in
      if value == .move, target == nil { target = DriveMove.firstChoice(targets) }
    }
  }

  private var subtitle: String {
    let kb = apps.reduce(Int64(0)) { $0 + $1.driveKB + ($1.previousVersionKB ?? 0) }
    let count = apps.count == 1 ? String(localized: "1 app") : String(localized: "\(apps.count) apps")
    return String(localized: "\(count), \(Bytes.text(kb: kb)) on the drive")
  }

  private func confirm() {
    guard let choice else { return }
    let id = info.id
    let target = target
    Task {
      if choice == .move, let target {
        await drive.moveAppsAndRemove(id, to: target)
      } else {
        await drive.removeDrive(id, choice: choice)
      }
      if !drive.drives.contains(where: { $0.id == id }) { onRemoved() }
    }
    onClose()
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
  }
}
