import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct DrivesListSection: View {
  let drive: DriveStore
  @Binding var selection: String
  let onAdd: () -> Void

  var body: some View {
    Section {
      ForEach(drive.drives) { item in
        Button { selection = item.id } label: { row(item) }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selection == item.id ? .isSelected : [])
      }
    } header: {
      Text("Drives")
    } footer: {
      HStack {
        Text("Each app lives on one drive. Move to Drive uses the main drive.")
          .font(.caption).foregroundStyle(Palette.inkMuted)
        Spacer()
        Button("Add drive…", action: onAdd)
      }
    }
  }

  private func row(_ item: DriveInfo) -> some View {
    let count = drive.apps(on: item.id).count
    return HStack(spacing: Spacing.m) {
      Image(systemName: item.symbol).frame(width: 20).foregroundStyle(Palette.inkMuted)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: Spacing.s) {
          Text(item.displayName).fontWeight(.semibold)
          if item.id == DriveInfo.mainID { StatusBadge(word: "Main", symbol: "star.fill", tone: .drive) }
        }
        Text(Provider(rawValue: item.provider)?.label ?? item.provider)
          .font(.callout).foregroundStyle(Palette.inkMuted)
      }
      Spacer()
      if drive.unreachable[item.id] != nil {
        Label("Does not answer", systemImage: "externaldrive.trianglebadge.exclamationmark")
          .font(.callout).foregroundStyle(Palette.error)
      }
      Text(count == 1 ? "1 app" : "\(count) apps").font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
      Image(systemName: selection == item.id ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(selection == item.id ? Color.accentColor : Palette.inkMuted)
        .accessibilityHidden(true)
    }
    .contentShape(Rectangle())
  }
}

struct OtherDriveSettings: View {
  let drive: DriveStore
  let info: DriveInfo
  @Binding var selection: String
  let onAdd: () -> Void

  @State private var name = ""
  @State private var report: CheckReport?
  @State private var testing = false
  @State private var confirmsRemoval = false

  private var blocker: String? { DriveRemoval.blocker(id: info.id, appCount: drive.apps(on: info.id).count) }

  var body: some View {
    Form {
      DrivesListSection(drive: drive, selection: $selection, onAdd: onAdd)
      DriveHealthSection(drive: drive)
      Section(info.displayName) {
        TextField("Name", text: $name)
          .onSubmit { Task { await drive.rename(info.id, to: name) } }
        LabeledContent("Storage", value: Provider(rawValue: info.provider)?.label ?? info.provider)
        LabeledContent("Location") {
          Text(info.location).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
        }
        LabeledContent("Max size on this Mac", value: info.provider == "icloud" ? "Decided by macOS" : CacheSize.label(info.cacheMax))
      }
      Section {
        HStack {
          Button(testing ? "Testing…" : "Test connection") { Task { await test() } }
            .disabled(testing)
          if let report {
            Label(report.summary, systemImage: report.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
              .foregroundStyle(report.passed ? Palette.verified : Palette.error)
          }
        }
        HStack {
          Button("Remove drive…", role: .destructive) { confirmsRemoval = true }
            .disabled(blocker != nil)
          if let blocker { Text(blocker).font(.callout).foregroundStyle(Palette.inkMuted) }
        }
      }
    }
    .formStyle(.grouped)
    .onAppear { name = info.name ?? "" }
    .onChange(of: info.id) { _, _ in
      name = info.name ?? ""
      report = nil
    }
    .confirmationDialog("Remove \(info.displayName) from Apps in Drive?", isPresented: $confirmsRemoval) {
      Button("Remove drive", role: .destructive) {
        Task {
          await drive.removeDrive(info.id)
          selection = DriveInfo.mainID
        }
      }
    } message: {
      Text("Its keys are deleted from the keychain of this Mac. Nothing stored on the drive changes, and adding it again brings it back.")
    }
  }

  private func test() async {
    testing = true
    report = nil
    report = await drive.check(info.id)
    testing = false
  }
}
