import AppsInDriveCore
import AppKit
import AppsInDriveUI
import SwiftUI

struct SetupView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  let onLater: () -> Void
  let onDone: (String) -> Void
  var addsDrive = false

  @State private var step: SetupStep = .welcome
  @State private var driveName = ""
  @State private var addedID: String?
  @State private var draft = SetupDraft()
  @State private var libraryGB = 60
  @State private var report: CheckReport?
  @State private var testing = false
  @State private var saved = false
  @State private var installing = false
  @State private var installError: String?
  @State private var flagged: SetupCheck?
  @State private var chosenApp: URL?
  @State private var movesAnother = false

  var body: some View {
    HStack(spacing: 0) {
      stepColumn
      Divider()
      VStack(spacing: 0) {
        ScrollView {
          screen
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.xl)
        }
        Divider()
        footer
      }
    }
    .onChange(of: draft) { _, _ in
      if !saved { report = nil }
    }
    .onAppear { if addsDrive && step == .welcome { step = .place } }
  }

  private var testPassed: Bool { report?.kind == "ok" }

  private var checks: [SetupCheck] { SetupTest.checks(place: draft.place, usesRcloneRemote: draft.usesRcloneRemote) }

  private var failedCheck: SetupCheck? { report.flatMap { SetupTest.failedCheck(kind: $0.kind, place: draft.place) } }

  private var stepColumn: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(addsDrive ? "Add a drive" : "Set up Apps in Drive").font(.caption.weight(.semibold))
        .foregroundStyle(Palette.inkMuted)
        .padding(.horizontal, Spacing.s).padding(.bottom, Spacing.s)
      ForEach(SetupStep.allCases.filter { $0 != .welcome && !(addsDrive && $0 == .firstApp) }, id: \.self) { item in
        stepRow(item)
      }
      Spacer()
      Text("Nothing is saved until the connection test passes.")
        .font(.callout).foregroundStyle(Palette.inkMuted).padding(Spacing.s)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.vertical, Spacing.l)
    .padding(.horizontal, Spacing.s + 2)
    .frame(minWidth: 200, maxWidth: 240, alignment: .leading)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(.background.secondary)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Setup steps")
  }

  private enum RowState { case done, now, failed, todo, skipped }

  private func rowState(_ item: SetupStep) -> RowState {
    if item == .space && draft.place == .icloud { return .skipped }
    if item == step { return item == .test && failedCheck != nil ? .failed : .now }
    return item.rawValue < step.rawValue ? .done : .todo
  }

  private func stepRow(_ item: SetupStep) -> some View {
    let state = rowState(item)
    let label = item == .keys && draft.place == .icloud ? "iCloud Drive" : item.title
    return HStack(spacing: Spacing.s) {
      switch state {
      case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.verified)
      case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
      case .now: Image(systemName: "\(item.rawValue).circle.fill").foregroundStyle(Color.accentColor)
      case .todo, .skipped: Image(systemName: "circle.dotted").foregroundStyle(Palette.inkMuted)
      }
      Text(label).fontWeight(state == .now ? .semibold : .regular)
        .foregroundStyle(state == .todo || state == .skipped ? Palette.inkMuted : Palette.ink)
      if state == .skipped {
        Spacer()
        Text("Not needed").font(.callout).foregroundStyle(Palette.inkMuted)
      }
    }
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(state == .now ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: Radius.m))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(stateWord(state))")
  }

  private func stateWord(_ state: RowState) -> String {
    switch state {
    case .done: String(localized: "done")
    case .now: String(localized: "current step")
    case .failed: String(localized: "failed")
    case .todo: String(localized: "not started")
    case .skipped: String(localized: "not needed")
    }
  }

  @ViewBuilder private var screen: some View {
    switch step {
    case .welcome: welcome
    case .place: place
    case .keys: if draft.place == .icloud { icloudTradeOffs } else { keys }
    case .test: test
    case .space: space
    case .firstApp: firstApp
    }
  }

  private func heading(_ title: String, _ lead: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
      Text(lead).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
    .padding(.bottom, Spacing.xs)
  }

  private var welcome: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      Image(systemName: "externaldrive")
        .font(.system(size: 32)).foregroundStyle(Palette.drive)
        .frame(width: 64, height: 64)
        .background(Palette.driveSoft, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
      heading(
        String(localized: "Run big apps from a drive"),
        String(localized: "Apps in Drive keeps apps such as games on a storage service you choose. Only what an app reads comes to this Mac, so a 40 GB game can take 6 GB here."))
      fact("cloud", String(localized: "A place for your apps"),
        String(localized: "An account with a storage service, Cloudflare R2 for example, or iCloud Drive. Setting up R2 takes about 10 minutes."))
      fact("key", String(localized: "Its keys, kept in the keychain"), String(localized: "Apps in Drive tests them before it saves anything."))
      fact("laptopcomputer", String(localized: "Nothing removed from this Mac"),
        String(localized: "Apps stay installed here until you uninstall them yourself, once their copy on the drive is checked."))
      Text("Using Apps in Drive on another Mac already? Choose the same place and keys: its apps show up after the test.")
        .font(.callout).foregroundStyle(Palette.inkMuted)
    }
    .padding(.top, Spacing.l)
  }

  private func fact(_ symbol: String, _ title: String, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
      Image(systemName: symbol).foregroundStyle(Palette.inkMuted).frame(width: 20).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var place: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      heading(
        String(localized: "Where should your apps live?"),
        String(localized: "Pick the service that stores the apps. Each one shows what your library would cost per month to store there."))
      HStack(spacing: Spacing.s) {
        Picker("Library size", selection: $libraryGB) {
          ForEach([20, 60, 150, 500], id: \.self) { Text("\($0) GB").tag($0) }
        }
        .fixedSize()
        Text("League of Legends alone is about 40 GB.").font(.callout).foregroundStyle(Palette.inkMuted)
      }
      LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.s), GridItem(.flexible())], spacing: Spacing.s) {
        ForEach(addsDrive ? SetupPlace.newDriveChoices : SetupPlace.allCases) { tile($0) }
      }
      Text("Storage only, at December 2026 list prices. Requests, taxes and downloads are not counted. Check the service's own pricing page.")
        .font(.caption).foregroundStyle(Palette.inkMuted)
    }
  }

  private func tile(_ item: SetupPlace) -> some View {
    let selected = draft.place == item
    return Button {
      draft.place = item
    } label: {
      HStack(alignment: .top, spacing: Spacing.s + 2) {
        Image(systemName: item.symbol).foregroundStyle(Palette.inkMuted)
          .frame(width: 30, height: 30)
          .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: 7))
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: Spacing.xs + 2) {
            Text(item.name).font(.headline)
            if item.isRecommended {
              Text("Recommended").font(.caption2.weight(.semibold)).foregroundStyle(Palette.inkMuted)
                .padding(.horizontal, 7).padding(.vertical, 1)
                .background(Palette.surfaceAlt, in: Capsule())
            }
          }
          Text(item.costText(libraryGB: libraryGB)).fontWeight(.semibold).monospacedDigit()
          Text(item.note).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s + 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(.background, in: RoundedRectangle(cornerRadius: 8))
      .overlay(
        RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : Palette.line, lineWidth: selected ? 2 : 1))
      .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var keys: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      heading(keysTitle, draft.needsKeys
        ? String(localized: "Apps in Drive needs a bucket of its own and a key that can read and write it.")
        : String(localized: "Apps in Drive needs a folder of its own on the remote, which it can read and write."))
      if let flagged {
        Banner(.failed, message: flagged == .bucket
          ? String(localized: "Correct the bucket name, or create the bucket, then continue: the test runs again.")
          : String(localized: "Enter keys that work for the bucket \(draft.bucketShown), then continue: the test runs again."))
      }
      SetupHelp(place: draft.place)
      Form {
        if addsDrive {
          Section("Name") {
            TextField("Name", text: $driveName, prompt: Text("Work R2"))
          }
        }
        Section("Where") { whereFields }
        if draft.needsKeys {
          Section {
            TextField(draft.place == .b2 ? "keyID" : "Access Key ID", text: $draft.accessKeyID)
              .fieldError(flagged == .keys ? keyError : nil)
            SecureField(draft.place == .b2 ? "applicationKey" : "Secret Access Key", text: $draft.secretAccessKey)
              .fieldError(flagged == .keys ? String(localized: "Copy it again with the Access Key ID.") : nil)
          } header: {
            Text("Access keys")
          } footer: {
            Label("Saved in the macOS keychain once the test passes, never in a file.", systemImage: "lock")
              .font(.caption).foregroundStyle(Palette.inkMuted)
          }
        }
      }
      .formStyle(.grouped)
      .scrollDisabled(true)
      .autocorrectionDisabled()
      .padding(.horizontal, -Spacing.l)
    }
  }

  private var serviceTitle: String { draft.serviceName.prefix(1).uppercased() + draft.serviceName.dropFirst() }

  private var keysTitle: String {
    switch draft.place {
    case .other: draft.usesRcloneRemote ? String(localized: "Your rclone remote") : String(localized: "Your S3 storage")
    default: String(localized: "Keys for \(draft.place.name)")
    }
  }

  private var keyError: String {
    report?.kind == "readonly"
      ? String(localized: "This key cannot write. Enter the keys of a token with Object Read & Write.")
      : String(localized: "Refused by \(draft.company). Copy it again.")
  }

  @ViewBuilder private var whereFields: some View {
    let bucketError = flagged == .bucket ? String(localized: "No bucket with this name. Create it, or correct the name.") : nil
    switch draft.place {
    case .r2:
      TextField("S3 address", text: $draft.r2Address, prompt: Text("https://….r2.cloudflarestorage.com/apps-in-drive"))
        .fieldError(
          !draft.r2Address.isEmpty && R2Address.parse(draft.r2Address) == nil
            ? String(localized: "Paste the S3 address of the bucket, or the Account ID alone.") : nil,
          caption: String(localized: "Or the Account ID alone. The bucket is read from the address."))
      if R2Address.parse(draft.r2Address)?.bucket == nil {
        TextField("Bucket", text: $draft.bucket).fieldError(bucketError)
      }
    case .b2, .wasabi, .aws:
      Picker("Region", selection: Binding(
        get: { draft.regions[draft.place] ?? draft.place.regions[0] },
        set: { draft.regions[draft.place] = $0 })
      ) {
        ForEach(draft.place.regions, id: \.self) { Text($0).tag($0) }
      }
      LabeledContent("Address") {
        Text(draft.place.endpoint(region: draft.regions[draft.place] ?? draft.place.regions[0]) ?? "")
          .font(.detailMono).foregroundStyle(Palette.inkMuted).textSelection(.enabled)
      }
      TextField("Bucket", text: $draft.bucket).fieldError(bucketError)
    case .other:
      Picker("Kind", selection: $draft.usesRcloneRemote) {
        Text("S3 storage").tag(false)
        Text("Existing rclone remote").tag(true)
      }
      .pickerStyle(.segmented)
      if draft.usesRcloneRemote {
        TextField("Remote and folder", text: $draft.remote, prompt: Text("nas:apps-in-drive"))
          .fieldError(bucketError, caption: String(localized: "Set up with rclone config. Google Drive, Dropbox and OneDrive limit requests and are not tested."))
      } else {
        TextField("Address (endpoint)", text: $draft.endpoint, prompt: Text("https://s3.fr-par.scw.cloud"))
        TextField("Region", text: $draft.region, prompt: Text("fr-par"))
        TextField("Bucket", text: $draft.bucket).fieldError(bucketError)
      }
    case .icloud:
      EmptyView()
    }
  }

  private var icloudTradeOffs: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      heading(
        String(localized: "Before you choose iCloud Drive"),
        String(localized: "iCloud Drive works with no account to create. It suits apps you open now and then. For games opened every day, Cloudflare R2 is faster and more predictable."))
      VStack(spacing: 0) {
        tradeOff("clock", Palette.warning, String(localized: "Speed varies a lot"),
          String(localized: "iCloud sends the parts of an app one at a time. In testing, a 2.4 GB launch took 33 s one morning and 18 min the afternoon of the same day."))
        Divider()
        tradeOff("laptopcomputer", Palette.inkMuted, String(localized: "macOS decides what stays on this Mac"),
          String(localized: "There is no limit to set: macOS keeps or removes downloaded parts on its own, and freed space shows up when it chooses."))
        Divider()
        tradeOff("icloud", Palette.inkMuted, String(localized: "Space in your iCloud plan"),
          String(localized: "A \(libraryGB) GB library needs \(libraryGB) GB free in your iCloud plan. Apps in Drive cannot read how much is left: see System Settings, then your name, then iCloud."))
        Divider()
        tradeOff("checkmark.circle", Palette.verified, String(localized: "Nothing to install, no keys"),
          String(localized: "The apps go in the apps-in-drive folder of iCloud Drive."))
      }
      .background(.background, in: RoundedRectangle(cornerRadius: Radius.l))
      .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
      HStack {
        Button("Choose another place") {
          draft.place = .r2
          step = .place
        }
        Text("Continue uses iCloud Drive.").font(.callout).foregroundStyle(Palette.inkMuted)
      }
    }
  }

  private func tradeOff(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s + 2) {
      Image(systemName: symbol).foregroundStyle(color).frame(width: 20).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.s + 2)
  }

  private var test: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      heading(
        String(localized: "Connection test"),
        String(localized: "Apps in Drive checks \(draft.place == .icloud ? "iCloud Drive" : draft.place == .other && draft.usesRcloneRemote ? draft.bucketShown : "\(draft.serviceName) · \(draft.bucketShown)") with the values you typed, before it saves them."))
      VStack(spacing: 0) {
        let results = report.map { SetupTest.results(checks: checks, report: $0, place: draft.place) }
        ForEach(Array(checks.enumerated()), id: \.offset) { index, check in
          if index > 0 { Divider() }
          checkRow(check, index: index, result: results?[index])
        }
      }
      .background(.background, in: RoundedRectangle(cornerRadius: Radius.l))
      .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
      if testPassed && saved {
        Banner(.done, message: draft.place == .icloud
          ? String(localized: "iCloud Drive works from this Mac. The setting is saved.")
          : String(localized: "\(serviceTitle) works from this Mac. \(draft.needsKeys ? String(localized: "The settings are saved, and the keys are in the keychain.") : String(localized: "The settings are saved."))"))
        Button("Run the test again", systemImage: "arrow.clockwise") { Task { await runTest() } }
          .buttonStyle(.link).controlSize(.small)
      }
    }
    .task { if report == nil { await runTest() } }
  }

  @ViewBuilder private func checkRow(_ check: SetupCheck, index: Int, result: SetupCheckResult?) -> some View {
    let title = SetupTest.title(check, draft: draft)
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s + 2) {
      Group {
        switch result?.state {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.verified)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
        case .notRun: Image(systemName: "circle.dotted").foregroundStyle(Palette.inkMuted)
        case nil:
          if testing && index == 0 { ProgressView().controlSize(.small) } else {
            Image(systemName: "circle.dotted").foregroundStyle(Palette.inkMuted)
          }
        }
      }
      .frame(width: 20)
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(title).fontWeight(result?.state == .failed ? .bold : .regular)
          .foregroundStyle(result?.state == .notRun || (result == nil && !(testing && index == 0)) ? Palette.inkMuted : Palette.ink)
        if let result, result.state == .passed {
          Text(result.text).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        } else if let result, result.state == .notRun {
          Text("Not run").font(.callout).foregroundStyle(Palette.inkMuted)
        } else if let result, result.state == .failed, let report {
          failure(check, report: report)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Spacing.m)
    .padding(.vertical, Spacing.s + 2)
    .background(result?.state == .failed ? Palette.errorSoft : .clear)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("\(title), \(result.map { stateWord($0.state) } ?? (testing && index == 0 ? String(localized: "in progress") : String(localized: "not started")))")
  }

  private func stateWord(_ state: SetupCheckResult.State) -> String {
    switch state {
    case .passed: String(localized: "passed")
    case .failed: String(localized: "failed")
    case .notRun: String(localized: "not run")
    }
  }

  @ViewBuilder private func failure(_ check: SetupCheck, report: CheckReport) -> some View {
    Text(SetupTest.failureText(check, kind: report.kind, draft: draft))
      .fixedSize(horizontal: false, vertical: true)
    HStack(spacing: Spacing.s) {
      switch check {
      case .rclone:
        if drive.homebrew != nil {
          Button {
            Task { await installRclone() }
          } label: {
            if installing {
              HStack(spacing: Spacing.xs) { ProgressView().controlSize(.mini); Text("Installing rclone…") }
            } else {
              Text("Install rclone")
            }
          }
          .buttonStyle(.borderedProminent)
          .disabled(installing)
        } else {
          Button("Copy the Terminal commands", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(RcloneInstall.commands, forType: .string)
          }
        }
      case .keys, .write:
        Button("Edit the keys") { edit(.keys) }
      case .bucket, .folder:
        if let console = SetupHelp.console(draft.place) {
          Link(destination: console.url) { Label("Open \(console.name)", systemImage: "arrow.up.right") }
        }
        if check == .bucket { Button("Edit the bucket name") { edit(.bucket) } }
        retestButton
      case .icloudOn:
        Button("Open System Settings") {
          NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!)
        }
        retestButton
      case .online:
        retestButton
        if report.kind != "offline" && draft.place != .icloud { Button("Edit the address") { edit(.online) } }
      case .speed:
        EmptyView()
      }
    }
    .controlSize(.small)
    if check == .rclone && drive.homebrew == nil {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text("Without Homebrew, run these two commands in Terminal, then test again:")
          .font(.callout).foregroundStyle(Palette.inkMuted)
        Text(RcloneInstall.commands).font(.detailMono).foregroundStyle(Palette.ink).textSelection(.enabled)
      }
    }
    if let installError, check == .rclone {
      Banner(.failed, message: installError)
    }
    if !report.detail.isEmpty {
      DisclosureGroup("Details") {
        Text(report.detail).font(.detailMono).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(.callout)
    }
  }

  private var retestButton: some View {
    Button("Test again", systemImage: "arrow.clockwise") { Task { await runTest() } }
  }

  private var space: some View {
    let freeGB = Int((drive.summary?.freeKB ?? 0) * 1024 / 1_000_000_000)
    return VStack(alignment: .leading, spacing: Spacing.m) {
      heading(
        String(localized: "How much space may Apps in Drive use on this Mac?"),
        String(localized: "The parts an app reads stay on this Mac so it opens fast next time. Apps in Drive never keeps more than this. When it is full, the parts read longest ago leave first."))
      Text("**\(freeGB) GB** free on this Mac").monospacedDigit()
      VStack(spacing: Spacing.xs + 2) {
        ForEach(SetupSpace.choicesGB, id: \.self) { gb in
          spaceChoice(gb, freeGB: freeGB)
        }
      }
      Text("Change it any time in Storage or in Settings.").font(.caption).foregroundStyle(Palette.inkMuted)
    }
    .onAppear {
      if !SetupSpace.isAllowed(chosenSpace, freeGB: freeGB) || !spaceTouched {
        draft.cacheMax = "\(SetupSpace.recommendedGB(freeGB: freeGB))G"
      }
    }
  }

  @State private var spaceTouched = false
  private var chosenSpace: Int { Int(draft.cacheMax.dropLast()) ?? 20 }

  private func spaceChoice(_ gb: Int, freeGB: Int) -> some View {
    let allowed = SetupSpace.isAllowed(gb, freeGB: freeGB)
    let selected = chosenSpace == gb
    return Button {
      draft.cacheMax = "\(gb)G"
      spaceTouched = true
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.s + 2) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .foregroundStyle(selected ? Color.accentColor : Palette.inkMuted)
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: Spacing.xs + 2) {
            Text("\(gb) GB").fontWeight(.bold).monospacedDigit()
            if gb == SetupSpace.recommendedGB(freeGB: freeGB) {
              Text("Recommended").font(.caption2.weight(.semibold)).foregroundStyle(Palette.inkMuted)
                .padding(.horizontal, 7).padding(.vertical, 1)
                .background(Palette.surfaceAlt, in: Capsule())
            }
          }
          Text(allowed ? SetupSpace.text(gb) : String(localized: "Leaves less than \(SetupSpace.keepFreeGB) GB free on this Mac."))
            .font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s + 1)
      .background(.background, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : Palette.line))
      .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .disabled(!allowed)
    .opacity(allowed ? 1 : 0.6)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var suggestions: [AppSuggestion] {
    FirstApp.suggestions(macApps.sortedApps.filter { InstalledApps.driveCopy(of: $0, in: drive.apps) == nil }, sizes: macApps.sizes)
  }

  private var chosen: AppSuggestion? {
    suggestions.first { $0.app.url == chosenApp } ?? FirstApp.preselected(suggestions)
  }

  @ViewBuilder private var firstApp: some View {
    if !drive.apps.isEmpty && !movesAnother {
      VStack(alignment: .leading, spacing: Spacing.m) {
        heading(
          String(localized: "Your drive already holds apps"),
          draft.place == .icloud
            ? String(
              localized:
                "They were moved from another Mac. They open here from the library. The first launch on this Mac downloads what macOS checks."
            )
            : String(
              localized:
                "They were moved from another Mac. They open here from the library. The first launch on this Mac downloads what macOS checks, up to the \(chosenSpace) GB set on the last screen."
            ))
        VStack(spacing: 0) {
          ForEach(Array(drive.apps.enumerated()), id: \.element.id) { index, app in
            if index > 0 { Divider() }
            HStack(spacing: Spacing.s + 2) {
              Text(app.displayName).font(.headline)
              if !app.version.isEmpty { Text(app.version).foregroundStyle(Palette.inkMuted) }
              StatusBadge(.onDrive)
              Spacer()
              Text(Bytes.text(app.driveKB * 1024)).foregroundStyle(Palette.inkMuted).monospacedDigit()
            }
            .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s + 2)
          }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: Radius.l))
        .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
        Button("Move another app too…") { movesAnother = true }
      }
    } else {
      chooseApp
    }
  }

  private var chooseApp: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      heading(String(localized: "Choose the first app to move"), String(localized: "The largest apps on this Mac, with what is known about running them from a drive."))
      if suggestions.isEmpty {
        Text(macApps.isScanning || macApps.sizes.count < macApps.apps.count
          ? "Measuring the apps on this Mac…" : "No app of 1 GB or more on this Mac. This Mac in the library lists them all.")
          .foregroundStyle(Palette.inkMuted)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, item in
            if index > 0 { Divider() }
            suggestionRow(item)
          }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: Radius.l))
        .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
      }
      Text("\(FirstApp.hiddenCount(macApps.sortedApps, sizes: macApps.sizes)) apps under 1 GB are not listed; the library shows them all. Steam, Battle.net and Epic games are not listed: their launchers keep games outside Applications.")
        .font(.caption).foregroundStyle(Palette.inkMuted)
      if let chosen { whatHappens(chosen) }
    }
  }

  private func suggestionRow(_ item: AppSuggestion) -> some View {
    let selected = chosen?.id == item.id
    return Button {
      chosenApp = item.app.url
    } label: {
      HStack(alignment: .top, spacing: Spacing.s + 2) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .foregroundStyle(selected ? Color.accentColor : Palette.inkMuted)
        Image(nsImage: NSWorkspace.shared.icon(forFile: item.app.url.path))
          .resizable().frame(width: 32, height: 32).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: Spacing.s) {
            Text(item.app.name).font(.headline)
            if let version = item.app.version { Text(version).foregroundStyle(Palette.inkMuted) }
          }
          Label(item.compatibility.note, systemImage: item.compatibility.level == .works ? "checkmark.circle" : "circle.dotted")
            .font(.callout)
            .foregroundStyle(item.compatibility.level == .works ? Palette.ink : Palette.inkMuted)
        }
        Spacer(minLength: 0)
        Text(Bytes.text(item.bytes)).monospacedDigit()
      }
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s + 1)
      .background(selected ? Color.accentColor.opacity(0.12) : .clear)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func whatHappens(_ item: AppSuggestion) -> some View {
    let freeBytes = (drive.summary?.freeKB ?? 0) * 1024
    let upload = FirstApp.uploadText(bytes: item.bytes, bytesPerSecond: report?.uploadBytesPerSecond)
    let kb = item.bytes / 1024
    let cost = draft.place == .icloud
      ? String(localized: "Uses \(Bytes.text(item.bytes)) of your iCloud plan")
      : StorageCost.text(storage: drive.summary?.storage, kb: kb) ?? String(localized: "Depends on the service")
    let riot = item.compatibility.opensWithRiotClient && riotClient != nil
    return VStack(alignment: .leading, spacing: Spacing.s) {
      Text("What happens to \(item.app.name)").font(.headline)
      VStack(alignment: .leading, spacing: 3) {
        Text("1. Copied into an image on this Mac. It needs \(Bytes.text(item.bytes)) free for a while: \(Bytes.text(freeBytes)) is free.")
        Text("2. The copy is checked.")
        if let upload {
          Text("3. Uploaded to \(draft.serviceName): \(upload) at \(TransferSpeed.text(bytesPerSecond: report?.uploadBytesPerSecond ?? 0)), the speed of the test.")
        } else {
          Text("3. Uploaded to \(draft.serviceName).")
        }
        Text("4. The image on the drive is checked.")
      }
      .font(.callout)
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.xs) {
        GridRow {
          Text("Name on the drive").foregroundStyle(Palette.inkMuted)
          Text(Slug.make(item.app.url.lastPathComponent)).font(.detailMono)
        }
        GridRow {
          Text("Cost").foregroundStyle(Palette.inkMuted)
          Text(cost).monospacedDigit()
        }
        if riot {
          GridRow {
            Text("Opens with").foregroundStyle(Palette.inkMuted)
            Text("The Riot Client, set up by Apps in Drive.")
          }
        }
        GridRow {
          Text("On this Mac").foregroundStyle(Palette.inkMuted)
          Group {
            if riot {
              Text("\(item.app.name) stays installed. Quit it and the Riot Client before the move starts. Once the image is checked, you can uninstall it here to free \(Bytes.text(item.bytes)).")
            } else {
              Text("\(item.app.name) stays installed. Quit it before the move starts. Once the image is checked, you can uninstall it here to free \(Bytes.text(item.bytes)).")
            }
          }
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .font(.callout)
      if let problem = moveProblem(item) {
        Banner(.attention, message: problem)
      }
    }
    .padding(Spacing.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.background, in: RoundedRectangle(cornerRadius: Radius.l))
    .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
  }

  private var riotClient: URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: FirstApp.riotClientBundleID)
  }

  private func moveProblem(_ item: AppSuggestion) -> String? {
    if let problem = InstalledApps.nameProblem(Slug.make(item.app.url.lastPathComponent), driveApps: drive.apps) {
      return problem
    }
    let freeBytes = (drive.summary?.freeKB ?? 0) * 1024
    if freeBytes > 0 && item.bytes > freeBytes {
      return String(localized: "This Mac has \(Bytes.text(freeBytes)) free: the copy needs \(Bytes.text(item.bytes)). Free some space, or choose a smaller app.")
    }
    return nil
  }

  private var footer: some View {
    HStack(spacing: Spacing.s) {
      Button(addsDrive ? (addedID == nil ? "Cancel" : "Close") : "I'll do it later") { onLater() }.buttonStyle(.link)
      Spacer()
      if step == .test && failedCheck != nil {
        Text("Fix the failed check to continue.").font(.callout).foregroundStyle(Palette.inkMuted)
      }
      if let number = step.number {
        Text("Step \(number) of \(addsDrive ? 4 : 5)").font(.callout).foregroundStyle(Palette.inkMuted)
      }
      if let previous = step.previous(place: draft.place) {
        Button("Back") { step = previous }
      }
      primaryButton
    }
    .padding(.horizontal, Spacing.xl)
    .padding(.vertical, Spacing.s + 2)
  }

  @ViewBuilder private var primaryButton: some View {
    switch step {
    case .welcome:
      Button("Set up") { step = .place }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    case .keys:
      Button(draft.place == .icloud ? "Use iCloud Drive" : "Continue") { goToTest() }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        .disabled(!draft.isComplete || (addsDrive && driveName.trimmingCharacters(in: .whitespaces).isEmpty))
    case .test:
      Button("Continue") { advance() }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        .disabled(!(testPassed && saved))
    case .firstApp:
      if !drive.apps.isEmpty && !movesAnother {
        Button("Open the library") {
          onDone(String(localized: "\(serviceTitle) is set up on this Mac. The first launch of each app here downloads what macOS checks, so it takes longer than the next ones."))
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      } else {
        Button(chosen.map { "Move \($0.app.name)" } ?? "Move") { move() }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(chosen == nil || chosen.flatMap(moveProblem) != nil)
      }
    case .space where addsDrive:
      Button("Done") { finishAdding() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    default:
      Button("Continue") { advance() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    }
  }

  private func advance() {
    guard let next = step.next(place: draft.place) else { return }
    if step == .space && drive.settings.cacheMax != draft.cacheMax {
      var changed = drive.settings
      changed.cacheMax = draft.cacheMax
      Task {
        if await drive.save(changed, keys: nil) { step = next }
      }
      return
    }
    step = next
  }

  private func finishAdding() {
    let name = driveName.trimmingCharacters(in: .whitespaces)
    Task {
      if let id = addedID, var settings = drive.settings(of: id), settings.cacheMax != draft.cacheMax {
        settings.cacheMax = draft.cacheMax
        _ = await drive.saveDrive(id: id, name: name, settings: settings, keys: nil)
      }
      onDone(String(localized: "\(name) is added and tested. Its apps show in the library, and Move to Drive can use it."))
    }
  }

  private func goToTest() {
    flagged = nil
    report = nil
    saved = false
    step = .test
  }

  private func edit(_ check: SetupCheck) {
    flagged = check
    step = .keys
  }

  private func runTest() async {
    testing = true
    report = nil
    saved = false
    if addsDrive, let settings = draft.driveSettings,
      let twin = drive.drives.first(where: { $0.id != addedID && drive.settings(of: $0.id)?.sameStorage(as: settings) == true })
    {
      report = CheckReport(kind: "error", detail: String(localized: "This storage is already the drive \(twin.displayName)."))
      testing = false
      return
    }
    let result = await drive.testDrive(draft)
    if result.kind == "ok", let settings = draft.driveSettings {
      if addsDrive {
        addedID = await drive.saveDrive(
          id: addedID, name: driveName.trimmingCharacters(in: .whitespaces), settings: settings, keys: draft.keys)
        saved = addedID != nil
      } else {
        saved = await drive.save(settings, keys: draft.keys)
        drive.setupPostponed = false
      }
    }
    report = result
    testing = false
  }

  private func installRclone() async {
    installing = true
    installError = await drive.installRclone()
    installing = false
    if installError == nil { await runTest() }
  }

  private func move() {
    guard let item = chosen else { return }
    let launcher = item.compatibility.opensWithRiotClient ? riotClient : nil
    drive.move(item.app, sizeBytes: item.bytes, name: Slug.make(item.app.url.lastPathComponent), launcher: launcher)
    onDone(String(localized: "\(serviceTitle) is set up. \(item.app.name) is moving to it. You can close this window: the move goes on, and Activity shows it."))
  }
}

private extension View {
  func fieldError(_ error: String?, caption: String? = nil) -> some View {
    VStack(alignment: .trailing, spacing: 3) {
      self
      if let error {
        Label {
          Text(error).foregroundStyle(Palette.ink)
        } icon: {
          Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
        }
        .font(.callout)
        .labelStyle(.titleAndIcon)
      } else if let caption {
        Text(caption).font(.callout).foregroundStyle(Palette.inkMuted)
      }
    }
  }
}

enum RcloneInstall {
  static let commands = """
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    brew install rclone
    """
}

struct SetupHelp: View {
  let place: SetupPlace
  @State private var isOpen = true

  struct Console {
    let name: String
    let url: URL
  }

  static func console(_ place: SetupPlace) -> Console? {
    switch place {
    case .r2: Console(name: "R2", url: URL(string: "https://dash.cloudflare.com/?to=/:account/r2/overview")!)
    case .b2: Console(name: String(localized: "the Backblaze console"), url: URL(string: "https://secure.backblaze.com/b2_buckets.htm")!)
    case .wasabi: Console(name: String(localized: "the Wasabi console"), url: URL(string: "https://console.wasabisys.com")!)
    case .aws: Console(name: String(localized: "the S3 console"), url: URL(string: "https://console.aws.amazon.com/s3/")!)
    case .icloud, .other: nil
    }
  }

  private var title: String {
    switch place {
    case .r2: String(localized: "Where to find them on Cloudflare (about 10 min)")
    case .b2: String(localized: "Where to find them on Backblaze")
    case .wasabi: String(localized: "Where to find them on Wasabi")
    case .aws: String(localized: "Where to find them on AWS")
    case .icloud, .other: String(localized: "Other services")
    }
  }

  private var steps: [(String, String)] {
    switch place {
    case .r2:
      [
        (String(localized: "Create a Cloudflare account"), String(localized: "Skip adding a site or a domain.")),
        (String(localized: "Turn on R2"), String(localized: "Storage & databases, then R2 Object Storage. Cloudflare asks for a payment method. Up to 10 GB stored is free.")),
        (String(localized: "Create the bucket"), String(localized: "Create bucket, name \"apps-in-drive\", location Automatic, class Standard.")),
        (String(localized: "Create an API token"), String(localized: "Manage API tokens, then Create API token. Permission \"Object Read & Write\", only the apps-in-drive bucket, TTL Forever.")),
        (String(localized: "Paste the values here"), String(localized: "The S3 address, then the Access Key ID and the Secret Access Key. The secret is shown once: keep the Cloudflare page open until the test passes.")),
      ]
    case .b2:
      [
        (String(localized: "Create a private bucket"), String(localized: "Buckets, then Create a Bucket, name \"apps-in-drive\", files Private. Its page shows the endpoint, and the region is in it.")),
        (String(localized: "Create an application key"), String(localized: "Application Keys, then Add a New Application Key. Allow access to apps-in-drive only, Read and Write.")),
        (String(localized: "Paste the values here"), String(localized: "keyID is the Access Key ID, applicationKey the Secret Access Key. The applicationKey is shown once.")),
      ]
    case .wasabi:
      [
        (String(localized: "Create the bucket"), String(localized: "Create Bucket, name \"apps-in-drive\", in the region nearest to you.")),
        (String(localized: "Create an access key"), String(localized: "Access Keys, then Create New Access Key. Limit it to the bucket with a policy when the account is shared.")),
        (String(localized: "Paste the values here"), String(localized: "The region, then both keys. The secret is shown once.")),
      ]
    case .aws:
      [
        (String(localized: "Create the bucket"), String(localized: "In the region nearest to you, with Block all public access on.")),
        (String(localized: "Create a user and a key"), String(localized: "IAM, then a user with a policy that allows read and write on this bucket only. Security credentials, then Create access key.")),
        (String(localized: "Paste the values here"), String(localized: "The region, the bucket, then both keys.")),
      ]
    case .icloud, .other:
      [
        (String(localized: "S3 storage"), String(localized: "Scaleway, MinIO and others: the address (endpoint), the region, the bucket and a key with read and write on it.")),
        (String(localized: "rclone remote"), String(localized: "A NAS over SFTP or SMB, Google Drive, Dropbox: set it up with rclone config, then give it as remote:folder.")),
      ]
    }
  }

  var body: some View {
    DisclosureGroup(isExpanded: $isOpen) {
      VStack(alignment: .leading, spacing: Spacing.xs + 2) {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, item in
          Text("\(index + 1). **\(item.0).** \(item.1)").font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        if let console = Self.console(place) {
          Link(destination: console.url) { Label("Open \(console.name)", systemImage: "arrow.up.right") }.font(.callout)
        } else {
          Link(destination: URL(string: "https://github.com/grintzdel/apps-in-drive/blob/main/docs/providers.md")!) {
            Label("Storage providers guide", systemImage: "arrow.up.right")
          }
          .font(.callout)
        }
      }
      .padding(.top, Spacing.xs)
    } label: {
      Label(title, systemImage: "questionmark.circle").fontWeight(.semibold)
    }
    .padding(.horizontal, Spacing.m + 2)
    .padding(.vertical, Spacing.s + 2)
    .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.l))
  }
}
