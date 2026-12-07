import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct MoveSheet: View {
  let app: InstalledApp
  let sizeBytes: Int64?
  let driveApps: [DriveApp]
  var targets: [DriveMoveTarget] = []
  let onCancel: () -> Void
  let onConfirm: (String, URL?, String) -> Void
  @State private var name = ""
  @State private var launcher: URL?
  @State private var target: String?

  var body: some View {
    ConfirmationSheet(
      icon: NSWorkspace.shared.icon(forFile: app.url.path), title: String(localized: "Move \(app.name) to the drive"),
      subtitle: sizeBytes.map { String(localized: "\(Bytes.text($0)) to upload") } ?? String(localized: "Calculating size")
    ) {
      Form {
        if targets.count > 1 {
          Picker("Drive", selection: $target) {
            ForEach(targets, id: \.drive.id) { item in
              Text(item.reason.map { "\(item.drive.displayName) · \($0)" } ?? item.drive.displayName)
                .tag(Optional(item.drive.id))
                .selectionDisabled(item.reason != nil)
            }
          }
        }
        TextField("Name on the drive", text: $name)
        if let problem = InstalledApps.nameProblem(name, driveApps: driveApps) {
          Label {
            Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true)
          } icon: {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
          }
        }
        LabeledContent("Open with") {
          HStack {
            Text(launcher?.deletingPathExtension().lastPathComponent ?? String(localized: "the app itself"))
            Button("Choose…") { launcher = chooseApp(message: String(localized: "App to open instead of \(app.name)")) }
            if launcher != nil { Button("Remove") { launcher = nil } }
          }
        }
      }
      .formStyle(.grouped)
      Text("Apps in Drive copies the app into an image, checks the copy, uploads it to the drive, then checks the uploaded image. The app stays installed on the Mac: you can uninstall it afterwards. It temporarily needs as much free space as the size of the app.")
        .font(.callout).foregroundStyle(Palette.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
    } footer: {
      Spacer()
      Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
      Button("Move") { onConfirm(name, launcher, target ?? DriveInfo.mainID) }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(
          sizeBytes == nil || InstalledApps.nameProblem(name, driveApps: driveApps) != nil
            || (targets.count > 1 && target == nil))
    }
    .onAppear {
      name = Slug.make(app.url.lastPathComponent)
      target = DriveMove.firstChoice(targets)
    }
  }
}

struct UninstallSheet: View {
  let app: InstalledApp
  let copy: DriveApp
  let sizeBytes: Int64?
  let onCancel: () -> Void
  let onVerify: () -> Void
  let onConfirm: (Bool) -> Void
  @State private var keepLink = true

  var body: some View {
    ConfirmationSheet(
      icon: NSWorkspace.shared.icon(forFile: app.url.path), title: String(localized: "Uninstall \(app.name) from this Mac"),
      subtitle: sizeBytes.map { String(localized: "\(Bytes.text($0)) freed once the Trash is emptied") } ?? String(localized: "Calculating size")
    ) {
      if copy.lastCheck == nil {
        Banner(.attention, message: String(localized: "The image on the drive has not been checked yet. Check it before you uninstall \(app.name).")) {
          Button("Check the image", action: onVerify)
        }
      } else {
        Banner(.checked, message: String(localized: "The image on the drive is checked."))
      }
      Form {
        Toggle(isOn: $keepLink) {
          VStack(alignment: .leading) {
            Text("Leave a link at \(app.url.deletingLastPathComponent().path)")
            Text("Useful when other software opens this app (the Riot client for its games, for example).")
              .font(.callout).foregroundStyle(Palette.inkMuted)
          }
        }
      }
      .formStyle(.grouped)
      Text("The app goes to the Trash and still opens from Apps in Drive.")
        .font(.callout).foregroundStyle(Palette.inkMuted)
    } footer: {
      Spacer()
      Button("Cancel", role: .cancel, action: onCancel)
        .keyboardShortcut(.defaultAction)
        .background {
          Button(action: onCancel) { EmptyView() }
            .keyboardShortcut(.cancelAction)
            .hidden()
            .accessibilityHidden(true)
        }
      Button("Uninstall", role: .destructive) { onConfirm(keepLink) }
        .buttonStyle(.bordered)
    }
  }
}
