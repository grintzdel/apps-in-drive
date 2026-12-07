import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

private enum StatusTone {
  case ok, failed, note
}

struct SettingsView: View {
  let settings: DriveSettings
  let hasKeys: Bool
  let openApps: [String]
  let onSave: (DriveSettings, StorageKeys?) async -> (text: String, detail: String?)?
  let onCheck: () async -> CheckReport
  let onImport: (String) async -> RcloneImportOutcome
  let onDeleteRemote: (String) async -> Bool
  var drivesList: DrivesListSection?

  @State private var draft = DriveSettings.empty
  @State private var r2Address = ""
  @State private var accessKey = ""
  @State private var secret = ""
  @State private var status: (tone: StatusTone, text: String)?
  @State private var statusDetail: String?
  @State private var statusLink: DashboardLink?
  @State private var saveFailed = false
  @State private var copiesInstallCommand = false
  @State private var working = false
  @State private var importedRemote: String?
  @State private var remoteLeft = false
  @State private var showGuide = false

  var body: some View {
    Form {
      if let drivesList {
        drivesList
        DriveHealthSection(drive: drivesList.drive)
      }
      Section {
        Picker("App storage", selection: $draft.provider) {
          ForEach(Provider.allCases) { Text($0.label).tag($0) }
        }
        Picker("Max size on the Mac", selection: $draft.cacheMax) {
          ForEach(CacheSize.choices, id: \.self) { Text(CacheSize.label($0)).tag($0) }
        }
        .disabled(draft.provider == .icloud)
      } footer: {
        Text(footer).font(.caption).foregroundStyle(Palette.inkMuted)
      }

      switch draft.provider {
      case .r2: r2Section
      case .s3: s3Section
      case .rclone: rcloneSection
      case .icloud: EmptyView()
      }

      if draft.needsKeys { keysSection }

      Section {
        HStack {
          Button(working ? "Checking…" : saveFailed ? "Save again" : "Save and test") { Task { await saveAndCheck() } }
            .buttonStyle(.borderedProminent)
            .disabled(working || !isComplete || saveBlocker != nil)
            .help(saveBlocker ?? "")
          if let status {
            statusLabel(status.tone, status.text)
          }
          if let statusLink, status?.tone == .failed {
            Link(statusLink.title, destination: statusLink.url).font(.callout)
          }
          if copiesInstallCommand, status?.tone == .failed {
            Button(ProblemAction.copyInstallCommand.title, systemImage: "doc.on.doc") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(ProblemAction.installCommand, forType: .string)
            }
            .font(.callout)
          }
        }
        if let saveBlocker {
          Label(saveBlocker, systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(Palette.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let statusDetail {
          DisclosureGroup("Details") {
            Text(statusDetail).font(.detailMono).foregroundStyle(Palette.inkMuted).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .font(.callout)
        }
        if let importedRemote, status?.tone == .ok {
          HStack {
            if remoteLeft {
              Label(AppMessage.remoteNotRemoved(remote: importedRemote), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
            } else {
              Text("The keys are now in the keychain. Remove the \"\(importedRemote)\" remote from rclone.conf?")
            }
            Button("Remove") {
              Task {
                if await onDeleteRemote(importedRemote) {
                  self.importedRemote = nil
                  remoteLeft = false
                } else {
                  remoteLeft = true
                }
              }
            }
          }
          .font(.callout)
        }
      }
    }
    .formStyle(.grouped)
    .onAppear(perform: load)
  }

  private var r2Section: some View {
    Section("Cloudflare R2") {
      DisclosureGroup("How to create the R2 storage (10 min)", isExpanded: $showGuide) { R2GuideView() }
      TextField("S3 address", text: $r2Address, prompt: Text("https://<id>.r2.cloudflarestorage.com/apps-in-drive"))
        .onChange(of: r2Address) { _, value in
          if let parsed = R2Address.parse(value), let bucket = parsed.bucket { draft.bucket = bucket }
        }
      TextField("Bucket", text: $draft.bucket, prompt: Text("apps-in-drive"))
      if !r2Address.isEmpty && R2Address.parse(r2Address) == nil {
        Label {
          Text(R2Address.notRecognized).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
        }
      }
      Button("Import from rclone (\"r2\" remote)") { Task { await importRemote("r2") } }
    }
  }

  private var s3Section: some View {
    Section("S3 storage (Backblaze B2, Wasabi, Scaleway, AWS…)") {
      TextField("Address (endpoint)", text: $draft.endpoint, prompt: Text("https://s3.eu-central-003.backblazeb2.com"))
      TextField("Region", text: $draft.region, prompt: Text("eu-central-003"))
      TextField("Bucket", text: $draft.bucket)
    }
  }

  private var rcloneSection: some View {
    Section("rclone remote") {
      TextField("Remote and folder", text: $draft.remote, prompt: Text("myremote:apps-in-drive"))
      Text("Any storage set up with \"rclone config\": Google Drive, Dropbox, OneDrive, SFTP…")
        .font(.caption).foregroundStyle(Palette.inkMuted)
      if let name = RcloneImport.remoteName(of: draft.remote) {
        HStack {
          Button("Move the keys of \"\(name)\" to the keychain") { Task { await convertRcloneDrive(name) } }
          Text("For an S3 or R2 remote: its keys leave rclone.conf.").font(.caption).foregroundStyle(Palette.inkMuted)
        }
      }
    }
  }

  private var keysSection: some View {
    Section {
      TextField("Access Key ID", text: $accessKey, prompt: Text(hasKeys ? "already saved" : ""))
      SecureField("Secret Access Key", text: $secret, prompt: Text(hasKeys ? "already saved" : ""))
    } header: {
      Text("Access keys")
    } footer: {
      Text("Stored in the macOS keychain, never in a file.").font(.caption).foregroundStyle(Palette.inkMuted)
    }
  }

  private var saveBlocker: String? { SettingsSave.blocker(openApps: openApps) }

  private func statusLabel(_ tone: StatusTone, _ text: String) -> some View {
    let symbol =
      switch tone {
      case .ok: "checkmark.circle.fill"
      case .failed: "xmark.octagon.fill"
      case .note: "info.circle"
      }
    let color =
      switch tone {
      case .ok: Palette.verified
      case .failed: Palette.error
      case .note: Palette.inkMuted
      }
    return Label {
      Text(text).foregroundStyle(Palette.ink)
    } icon: {
      Image(systemName: symbol).foregroundStyle(color)
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func show(
    _ tone: StatusTone, _ text: String, detail: String? = nil, link: DashboardLink? = nil, saveFailed: Bool = false,
    copiesInstallCommand: Bool = false
  ) {
    status = (tone, text)
    statusDetail = detail
    statusLink = link
    self.saveFailed = saveFailed
    self.copiesInstallCommand = copiesInstallCommand
  }

  private var footer: String {
    switch draft.provider {
    case .icloud: String(localized: "Apps are in the apps-in-drive folder of iCloud Drive. macOS manages the cache: throughput and freed space are unpredictable.")
    default: String(localized: "What the apps read stays on this Mac up to this size. Beyond it, the oldest goes first.")
    }
  }

  private var isComplete: Bool {
    let keysOK = hasKeys || (!accessKey.isEmpty && !secret.isEmpty)
    switch draft.provider {
    case .r2: return R2Address.parse(r2Address) != nil && !draft.bucket.isEmpty && keysOK
    case .s3: return !draft.endpoint.isEmpty && !draft.bucket.isEmpty && keysOK
    case .rclone: return draft.remote.contains(":") || draft.remote.hasPrefix("/")
    case .icloud: return true
    }
  }

  private func load() {
    draft = settings
    if settings.provider == .r2 { r2Address = settings.endpoint }
    showGuide = settings.provider != .r2 || !hasKeys
  }

  private func importRemote(_ name: String) async {
    let outcome = await onImport(name)
    guard case .found(let imported) = outcome else {
      show(outcome.isNote ? .note : .failed, outcome.text(remote: name))
      return
    }
    r2Address = imported.endpoint
    accessKey = imported.accessKeyID
    secret = imported.secretAccessKey
    if draft.bucket.isEmpty { draft.bucket = "apps-in-drive" }
    importedRemote = name
    remoteLeft = false
    show(.ok, outcome.text(remote: name))
  }

  private func convertRcloneDrive(_ name: String) async {
    let outcome = await onImport(name)
    guard case .found(let imported) = outcome else {
      show(outcome.isNote ? .note : .failed, outcome.text(remote: name))
      return
    }
    guard let converted = RcloneImport.driveSettings(remote: draft.remote, imported: imported, cacheMax: draft.cacheMax)
    else {
      show(.note, RcloneImport.folderNote(remote: draft.remote))
      return
    }
    draft = converted
    r2Address = converted.provider == .r2 ? converted.endpoint : ""
    accessKey = imported.accessKeyID
    secret = imported.secretAccessKey
    importedRemote = name
    remoteLeft = false
    show(.ok, String(localized: "Keys found, click \"Save and test\" to keep them in the keychain"))
  }

  private func saveAndCheck() async {
    working = true
    defer { working = false }
    var toSave = draft
    if toSave.provider == .r2, let parsed = R2Address.parse(r2Address) {
      toSave.endpoint = parsed.endpoint
      toSave.region = "auto"
    }
    let keys = accessKey.isEmpty || secret.isEmpty ? nil : StorageKeys(accessKeyID: accessKey, secretAccessKey: secret)
    if let failure = await onSave(toSave, keys) {
      show(.failed, failure.text, detail: failure.detail, saveFailed: true)
      return
    }
    accessKey = ""
    secret = ""
    let report = await onCheck()
    let checked = SettingsCheck.status(report)
    show(
      checked.ok ? .ok : .failed, checked.text, detail: checked.detail,
      link: SettingsCheck.dashboardLink(kind: report.kind, provider: toSave.provider),
      copiesInstallCommand: report.kind == "norclone")
  }
}

struct R2GuideView: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      step(1, String(localized: "Create a Cloudflare account"), String(localized: "Sign up with an email and a password. Skip adding a site or a domain."),
        link: (String(localized: "Open dash.cloudflare.com"), "https://dash.cloudflare.com/sign-up"))
      step(2, String(localized: "Enable R2"), String(localized: "Left menu, Storage & databases → R2 Object Storage. Cloudflare asks for a payment method; up to 10 GB stored it is free, then about $0.015 per GB per month. Downloads are free."),
        link: (String(localized: "Open R2"), "https://dash.cloudflare.com/?to=/:account/r2/overview"))
      step(3, String(localized: "Create the bucket"), String(localized: "Create bucket → name \"apps-in-drive\", location Automatic, class Standard."), link: nil)
      step(4, String(localized: "Create an access key"), String(localized: "On the R2 page: Manage API tokens → Create API token. Permission \"Object Read & Write\", limited to the \"apps-in-drive\" bucket, TTL Forever."), link: nil)
      step(5, String(localized: "Paste the values here"), String(localized: "The S3 address (https://….r2.cloudflarestorage.com), then the Access Key ID and the Secret Access Key. The secret is shown only once: do not close the Cloudflare page before saving."), link: nil)
    }
    .padding(.vertical, Spacing.s)
  }

  private func step(_ n: Int, _ title: String, _ text: String, link: (String, String)?) -> some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      Text("\(n)").font(.headline).frame(width: 22, height: 22).background(.tint.opacity(0.15), in: Circle())
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        if let link, let url = URL(string: link.1) { Link(link.0, destination: url).font(.callout) }
      }
    }
  }
}
