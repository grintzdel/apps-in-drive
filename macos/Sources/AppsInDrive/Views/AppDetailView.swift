import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct AppDetailView: View {
  let drive: DriveStore
  let name: String
  let original: InstalledApp?
  let problemActions: ProblemActions
  let onBack: () -> Void
  let onRemoveOriginal: (InstalledApp, DriveApp) -> Void
  @State private var sessions: [AppSession] = []
  @State private var showsAllSessions = false
  @State private var asking: Question?

  enum Question: String, Identifiable {
    case freeUp, keepChanges, update, rollback, remove, fullCheck, unlock
    var id: String { rawValue }
  }

  var body: some View {
    Group {
      if let app = drive.apps.first(where: { $0.name == name }) {
        pane(app)
      } else {
        ContentUnavailableView {
          Label("This app is no longer on the drive", systemImage: "externaldrive")
        } actions: {
          Button("Back to the library", action: onBack)
        }
      }
    }
    .navigationTitle(original?.name ?? drive.apps.first { $0.name == name }?.displayName ?? String(localized: "Library"))
    .toolbar {
      ToolbarItem(placement: .navigation) {
        Button(action: onBack) { Label("Library", systemImage: "chevron.left") }
          .keyboardShortcut("[", modifiers: .command)
          .help("Back to the library")
      }
    }
    .task(id: drive.apps.first { $0.name == name }?.lastLaunchSeconds) {
      guard let app = drive.apps.first(where: { $0.name == name }) else { return }
      sessions = await drive.sessions(for: app)
    }
  }

  private var current: DriveApp? { drive.apps.first { $0.name == name } }
  private var isICloud: Bool { (current.flatMap(drive.drive(of:))?.provider ?? drive.summary?.kind) == "icloud" }
  private var driveLabel: String { current.flatMap(drive.driveName(of:)) ?? drive.settings.provider.label }

  private func pane(_ app: DriveApp) -> some View {
    let activity = drive.activities[app.name]
    return ScrollView {
      VStack(alignment: .leading, spacing: Spacing.l) {
        header(app, activity: activity)
        banners(app, busy: activity != nil)
        Grid(alignment: .topLeading, horizontalSpacing: Spacing.l, verticalSpacing: Spacing.xl) {
          GridRow {
            space(app)
            kept(app, busy: activity != nil)
          }
          GridRow {
            launch(app, busy: activity != nil).gridCellColumns(2)
          }
          GridRow {
            health(app, busy: activity != nil)
            actions(app, busy: activity != nil)
          }
        }
      }
      .padding(Spacing.xl)
    }
    .background(Color(nsColor: .windowBackgroundColor))
    .confirmationDialog(
      asking.map { title($0, app) } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
      titleVisibility: .visible, presenting: asking
    ) { question in
      confirmButton(question, app)
    } message: { question in
      Text(message(question, app))
    }
  }

  private func header(_ app: DriveApp, activity: Activity?) -> some View {
    HStack(alignment: .top, spacing: Spacing.l) {
      Group {
        if let image = drive.icon(for: app) {
          Image(nsImage: image).resizable()
        } else {
          Image(systemName: "app.dashed").resizable().foregroundStyle(.tertiary)
        }
      }
      .frame(width: Size.iconAppDetail, height: Size.iconAppDetail)
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.xs) {
        HStack(spacing: Spacing.s) {
          Text(original?.name ?? app.displayName).font(.paneTitle).accessibilityAddTraits(.isHeader)
          Text(app.version).foregroundStyle(Palette.inkMuted)
          if let failed = app.failedCheck {
            StatusBadge(.checkFailed, detail: String(localized: "Checked on \(CheckDate.text(failed))"))
          } else if let checked = app.lastCheck {
            StatusBadge(.checked, detail: String(localized: "Checked on \(CheckDate.text(checked))"))
          } else {
            StatusBadge(.notChecked)
          }
          if app.keepsWholeApp && !isICloud { StatusBadge(.keptOnMac) }
          if app.isMounted { StatusBadge(.inUse) }
          if let lock = app.writeLock, lock.state != .thisMac {
            StatusBadge(word: String(localized: "Written by \(lock.holder)"), symbol: "lock.fill", tone: .neutral)
          }
        }
        Label {
          if let launcher = app.launcher {
            Text("On \(driveLabel) · Opens with \(appName(launcher))")
          } else {
            Text("On \(driveLabel)")
          }
        } icon: {
          Image(systemName: isICloud ? "icloud" : "externaldrive").foregroundStyle(Palette.drive)
        }
        .font(.callout).foregroundStyle(Palette.inkMuted)
        switch activity {
        case .working(let label, let detail)?: ActivityLine(label: label, detail: detail).frame(maxWidth: 420)
        case .relocating(let progress)?: StepProgress(StepProgressModel(move: progress)).frame(maxWidth: 420)
        case .waiting(let title, _)?: WaitingLine(title: title).frame(maxWidth: 420)
        case .opening(false, let download?, let label)?: DownloadLine(download: download, label: label).frame(maxWidth: 420)
        case .opening(true, let download?, _)? where BackgroundDownload.isRunning(download):
          DownloadLine(download: download, label: BackgroundDownload.title(app: app.displayName)).frame(maxWidth: 420)
        default: EmptyView()
        }
        if let pause = drive.transferPauses[app.name] { PauseLine(pause: pause).frame(maxWidth: 420) }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: Spacing.xs) {
        Button { drive.launch(app) } label: { Label("Launch", systemImage: "play.fill") }
          .buttonStyle(.borderedProminent)
          .disabled(app.isMounted || activity != nil)
        Text(launchCaption(app, activity: activity)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
      }
    }
  }

  private func launchCaption(_ app: DriveApp, activity: Activity?) -> String {
    if case .opening(let isOpen, _, _)? = activity { return isOpen ? String(localized: "Open") : String(localized: "Opening…") }
    if app.isMounted { return String(localized: "Open on this Mac") }
    if sessions.isEmpty && app.localKB <= 0 { return String(localized: "First launch: downloads the app for the macOS check") }
    if app.localKB <= 0 { return String(localized: "Downloads what it reads at startup first") }
    guard let seconds = app.lastLaunchSeconds else { return "" }
    return String(localized: "Last launch: ready in \(LastLaunch.text(seconds: seconds))")
  }

  @ViewBuilder private func banners(_ app: DriveApp, busy: Bool) -> some View {
    if let problem = drive.rowProblems[DriveStore.rowID(drive: app.name)] {
      ProblemBanner(
        problem: problem, actions: problemActions, onClose: { drive.dismissProblem(DriveStore.rowID(drive: app.name)) })
    }
    if app.isMounted {
      Banner(.inUse, message: inUseMessage(app))
    }
    if let failed = app.failedCheck {
      Banner(
        .failed,
        message: String(localized: "The check on \(CheckDate.text(failed)) found \(app.failedCheckFiles ?? 1) file(s) of the image missing or different on \(driveLabel). \(app.displayName) may not open, or may open damaged.")
      ) {
        Button("Check again") { check(app) }.disabled(busy || DetailAction.check.blocker(app) != nil)
        if app.hasPreviousVersion {
          Button("Roll back…") { asking = .rollback }.disabled(busy || DetailAction.rollback.blocker(app) != nil)
        }
      }
    }
    if let lock = app.writeLock {
      switch lock.state {
      case .otherMac:
        Banner(
          .locked,
          message: String(localized: "\(lock.holder) is updating \(app.displayName), since \(lock.since). You can still launch it here. Update, Roll back, Check now and Put changes on the drive wait until \(lock.holder) is done.")
        )
      case .abandoned:
        Banner(
          .attention,
          message: String(localized: "\(lock.holder) started writing \(app.displayName) at \(lock.since) and has given no sign of life for 15 minutes or more. If that Mac is off or crashed, remove its lock. If it is still updating, removing the lock can damage the app on the drive.")
        ) {
          Button("Remove the lock…") { asking = .unlock }.disabled(busy)
        }
      case .thisMac:
        EmptyView()
      }
    }
  }

  private func space(_ app: DriveApp) -> some View {
    DetailSection(String(localized: "Space")) {
      DetailRow(
        String(localized: "On the drive"),
        caption: app.previousVersionKB.map { String(localized: "and \(Bytes.text(kb: $0)) for the previous version") }
      ) {
        Text(Bytes.text(kb: app.driveKB)).monospacedDigit()
      }
      DetailRow(String(localized: "On this Mac")) {
        if app.localKB > 0 {
          let fraction = min(Double(app.localKB) / Double(max(app.driveKB, 1)), 1)
          VStack(alignment: .trailing, spacing: Spacing.xs) {
            Text("\(Bytes.text(kb: app.localKB)) · \(max(Int((fraction * 100).rounded()), 1))% of the app").monospacedDigit()
            ProgressView(value: fraction).frame(width: 90)
              .accessibilityLabel("\(Int((fraction * 100).rounded()))% of the app on this Mac")
          }
        } else {
          Text(sessions.isEmpty ? "Not on this Mac yet" : "Nothing, freed up").foregroundStyle(Palette.inkMuted)
        }
      }
      DetailRow(String(localized: "Changes made here"), caption: app.shadowKB > 0 ? String(localized: "Only on this Mac, not on the drive") : nil) {
        if app.shadowKB > 0 {
          Text(Bytes.text(kb: app.shadowKB)).monospacedDigit()
        } else {
          Text("None").foregroundStyle(Palette.inkMuted)
        }
      }
      if isICloud {
        DetailRow(String(localized: "Storage cost"), last: true) { Text("Counted in your iCloud storage") }
      } else if let cost = StorageCost.appText(storage: drive.summary?.storage, kb: app.driveKB + (app.previousVersionKB ?? 0)) {
        DetailRow(String(localized: "Storage cost"), caption: String(localized: "This app and its previous version, at list price"), last: true) {
          Text(cost).monospacedDigit()
        }
      }
    }
  }

  @ViewBuilder private func kept(_ app: DriveApp, busy: Bool) -> some View {
    if isICloud {
      DetailSection(String(localized: "Kept on this Mac")) {
        VStack(alignment: .leading, spacing: Spacing.xs) {
          Text("iCloud decides what stays downloaded")
          Text("iCloud Drive has no cache rule or limit. Free up asks iCloud to remove the download.")
            .font(.callout).foregroundStyle(Palette.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.m)
      }
    } else {
      DetailSection(String(localized: "Kept on this Mac")) {
        Picker("Keep on this Mac", selection: Binding(get: { app.keepsWholeApp }, set: { drive.setKeepsWholeApp($0, for: app) })) {
          VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("What it reads")
            Text("After each session, the parts it did not read leave this Mac.")
              .font(.callout).foregroundStyle(Palette.inkMuted)
          }
          .tag(false)
          VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("The whole app")
            Text("Nothing leaves after a session. The next launch downloads the rest, \(Bytes.text(kb: max(app.driveKB - app.localKB, 0))).")
              .font(.callout).foregroundStyle(Palette.inkMuted)
          }
          .tag(true)
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
        .disabled(busy)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.m)
        Divider()
        DetailRow(
          String(localized: "At most"),
          caption: app.keepsWholeApp ? String(localized: "Applies again once it keeps only what it reads.") : String(localized: "Parts not read lately leave first, startup parts last."),
          last: true
        ) {
          Picker("At most", selection: Binding(get: { app.cacheLimitKB }, set: { drive.setCacheLimit($0, for: app) })) {
            Text("No limit").tag(Int64?.none)
            ForEach(CacheLimit.choicesKB(current: app.cacheLimitKB), id: \.self) { kb in
              Text(Bytes.text(kb: kb)).tag(Int64?.some(kb))
            }
          }
          .labelsHidden()
          .fixedSize()
          .disabled(app.keepsWholeApp || busy)
          .accessibilityLabel("Most of \(app.displayName) kept on this Mac")
        }
      }
    }
  }

  private func launch(_ app: DriveApp, busy: Bool) -> some View {
    let blocker = DetailAction.chooseLauncher.blocker(app)
    let shown = showsAllSessions ? sessions : Array(sessions.prefix(5))
    return DetailSection(String(localized: "Launch")) {
      DetailRow(
        String(localized: "Opens with"),
        caption: blocker ?? app.launcher.map { String(localized: "\(appName($0)) starts \(app.displayName) from the drive. The session lasts while either one runs.") }
      ) {
        HStack(spacing: Spacing.s) {
          Text(app.launcher.map(appName) ?? String(localized: "\(app.displayName) itself"))
          Button("Choose…") {
            if let url = chooseApp(message: String(localized: "Choose the app to open instead of \(app.displayName) (e.g. Riot Client)")) {
              drive.setLauncher(url, for: app)
            }
          }
          .controlSize(.small)
          if app.launcher != nil {
            Button("Open it directly") { drive.setLauncher(nil, for: app) }.controlSize(.small)
          }
        }
        .disabled(busy || blocker != nil)
      }
      DetailRow(String(localized: "Link"), caption: app.link == nil ? nil : String(localized: "Where other software looks for the app")) {
        if let link = app.link {
          Text(link).font(.detailMono).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        } else {
          Text("None").foregroundStyle(Palette.inkMuted)
        }
      }
      VStack(alignment: .leading, spacing: Spacing.s) {
        HStack {
          Text("Last sessions on this Mac").font(.headline)
          Spacer()
          if sessions.count > 5 {
            Button(showsAllSessions ? "Show the last five" : "Show all \(sessions.count)") { showsAllSessions.toggle() }
              .buttonStyle(.link).controlSize(.small)
          }
        }
        if sessions.isEmpty {
          Text("No session on this Mac yet. The first launch downloads the whole app so macOS can check its signature. Later launches fetch only what it reads at startup.")
            .font(.callout).foregroundStyle(Palette.inkMuted).fixedSize(horizontal: false, vertical: true)
        } else {
          SessionsTable(sessions: shown)
          let summary = SessionHistory.summary(sessions)
          Text(summaryLine(summary)).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
        }
      }
      .padding(Spacing.m)
    }
  }

  private func summaryLine(_ summary: SessionSummary) -> String {
    var parts = [String(localized: "\(summary.sessions) session(s) on this Mac")]
    if let average = summary.averageLaunchSeconds { parts.append(String(localized: "average launch \(LastLaunch.text(seconds: average))")) }
    parts.append(String(localized: "\(Bytes.text(kb: summary.downloadedKB)) downloaded in all"))
    return parts.joined(separator: " · ")
  }

  private func health(_ app: DriveApp, busy: Bool) -> some View {
    let checkBlocker = DetailAction.check.blocker(app)
    let rollbackBlocker = DetailAction.rollback.blocker(app)
    return DetailSection(String(localized: "Image and versions")) {
      DetailRow(
        String(localized: "Image on the drive"),
        caption: checkBlocker ?? (app.hasFingerprint
          ? String(localized: "Compares each file of the image with its checksum.")
          : String(localized: "No checksums yet: the first check reads the whole app."))
      ) {
        HStack(spacing: Spacing.s) {
          checkResult(app)
          Button {
            check(app)
          } label: {
            Label(app.hasFingerprint ? "Check now" : "Full check…", systemImage: "checkmark.seal")
          }
          .controlSize(.small)
          .disabled(busy || checkBlocker != nil)
        }
      }
      DetailRow(String(localized: "Version")) { Text(app.version).monospacedDigit() }
      DetailRow(
        String(localized: "Previous version"),
        caption: app.hasPreviousVersion
          ? (rollbackBlocker ?? String(localized: "What the last update changed, kept on the drive."))
          : String(localized: "The next update that changes the app keeps one.")
      ) {
        if let kb = app.previousVersionKB {
          HStack(spacing: Spacing.s) {
            Text("Kept · \(Bytes.text(kb: kb))").monospacedDigit()
            Button { asking = .rollback } label: { Label("Roll back…", systemImage: "arrow.uturn.backward") }
              .controlSize(.small)
              .disabled(busy || rollbackBlocker != nil)
          }
        } else {
          Text("None").foregroundStyle(Palette.inkMuted)
        }
      }
      DetailRow(String(localized: "Writing"), caption: lockCaption(app.writeLock), last: true) {
        if let lock = app.writeLock {
          Text(lock.state == .thisMac ? "This Mac, since \(lock.since)" : "\(lock.holder), since \(lock.since)")
        } else {
          Text("No Mac is writing it")
        }
      }
    }
  }

  @ViewBuilder private func checkResult(_ app: DriveApp) -> some View {
    if let failed = app.failedCheck {
      Label {
        Text("\(app.failedCheckFiles ?? 1) file(s) missing or different, \(CheckDate.text(failed))")
      } icon: {
        Image(systemName: "xmark.octagon.fill").foregroundStyle(Palette.error)
      }
    } else if let checked = app.lastCheck {
      Label {
        Text("Checked \(CheckDate.text(checked))")
      } icon: {
        Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.verified)
      }
    } else {
      Label {
        Text("Not checked yet")
      } icon: {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
      }
    }
  }

  private func lockCaption(_ lock: WriteLock?) -> String? {
    switch lock?.state {
    case .otherMac?: String(localized: "Still giving signs of life")
    case .abandoned?: String(localized: "No sign of life for 15 minutes or more")
    default: nil
    }
  }

  private func actions(_ app: DriveApp, busy: Bool) -> some View {
    DetailSection(String(localized: "Actions")) {
      ActionRow(
        title: String(localized: "Free up space on this Mac"),
        text: app.localKB > 0
          ? (app.shadowKB > 0
            ? String(
              localized:
                "Removes the \(Bytes.text(kb: app.localKB)) kept here. It stays on the drive, and the changes made here stay too.")
            : String(localized: "Removes the \(Bytes.text(kb: app.localKB)) kept here. It stays on the drive."))
          : nil,
        blocker: DetailAction.freeUp.blocker(app)
      ) {
        Button { asking = .freeUp } label: { Label("Free up…", systemImage: "trash") }.disabled(busy)
      }
      ActionRow(
        title: String(localized: "Put changes on the drive"),
        text: app.shadowKB > 0
          ? String(localized: "\(Bytes.text(kb: app.shadowKB)) changed here, such as an update its launcher installed. Every Mac gets them.")
          : nil,
        blocker: DetailAction.keepChanges.blocker(app)
      ) {
        Button { asking = .keepChanges } label: { Label("Put on the drive…", systemImage: "arrow.up.to.line") }
          .disabled(busy)
      }
      ActionRow(
        title: String(localized: "Update"),
        text: app.launcher.map {
          String(
            localized:
              "Opens \(app.displayName) with \(appName($0)) so it can update itself, and writes the update into its image on the drive."
          )
        } ?? String(
          localized: "Opens \(app.displayName) so it can update itself, and writes the update into its image on the drive."),
        blocker: DetailAction.update.blocker(app)
      ) {
        Button { asking = .update } label: { Label("Update…", systemImage: "arrow.triangle.2.circlepath") }
          .disabled(busy)
      }
      ActionRow(
        title: String(localized: "Remove from the drive"),
        text: String(localized: "Deletes it from \(driveLabel) for every Mac, \(Bytes.text(kb: app.driveKB + (app.previousVersionKB ?? 0)))."),
        blocker: DetailAction.remove.blocker(app),
        last: original == nil
      ) {
        Button(role: .destructive) { asking = .remove } label: { Label("Remove…", systemImage: "trash") }
          .disabled(busy)
      }
      if let original {
        ActionRow(
          title: String(localized: "Remove the original"),
          text: String(localized: "Moves \(original.name) in Applications to the Trash once its copy on the drive is checked."),
          blocker: app.lastCheck == nil || app.failedCheck != nil ? String(localized: "Check the copy on the drive first.") : nil,
          last: true
        ) {
          Button("Remove the original…") { onRemoveOriginal(original, app) }.disabled(busy)
        }
      }
    }
  }

  private func check(_ app: DriveApp) {
    if app.hasFingerprint || original != nil {
      drive.verify(app, installedCopy: original?.url)
    } else {
      asking = .fullCheck
    }
  }

  private func title(_ question: Question, _ app: DriveApp) -> String {
    switch question {
    case .freeUp: String(localized: "Free up \(Bytes.text(kb: app.localKB)) from \(app.displayName)?")
    case .keepChanges: String(localized: "Put the changes made on this Mac on the drive?")
    case .update: String(localized: "Update \(app.displayName) on the drive?")
    case .rollback: String(localized: "Roll \(app.displayName) back to its previous version?")
    case .remove: String(localized: "Remove \(app.displayName) from the drive?")
    case .fullCheck: String(localized: "Check the whole image of \(app.displayName)?")
    case .unlock: String(localized: "Remove the write lock of \(app.writeLock?.holder ?? String(localized: "the other Mac"))?")
    }
  }

  private func message(_ question: Question, _ app: DriveApp) -> String {
    let changes = app.shadowKB > 0 ? Bytes.text(kb: app.shadowKB) : nil
    switch question {
    case .freeUp:
      return isICloud
        ? String(localized: "\(app.displayName) stays on the drive and in the library. iCloud removes the download from this Mac.")
        : sentences(
          String(
            localized:
              "\(app.displayName) stays on the drive and in the library. Its next launch is slower: it downloads again what it reads at startup."
          ),
          changes.map { String(localized: "The \($0) of changes made on this Mac stay here.") })
    case .keepChanges:
      return String(localized: "Every Mac gets the \(changes ?? "") of files \(app.displayName) added, changed or removed here, such as an update its launcher installed. The version on the drive now is kept, so Roll back returns to it. Other Macs download the app again at their next launch.")
    case .update:
      return sentences(
        app.launcher.map { String(localized: "\(app.displayName) opens with \(appName($0)) so it can update itself.") }
          ?? String(localized: "\(app.displayName) opens so it can update itself."),
        String(
          localized:
            "What it writes goes into its image on \(driveLabel). Quit it once the update is done. The version on the drive now is kept, so Roll back returns to it."
        ),
        changes.map {
          String(
            localized:
              "The \($0) of changes made on this Mac are dropped first: if they are an update, put them on the drive instead.")
        })
    case .rollback:
      return String(localized: "The image on the drive goes back, on every Mac, to the version it had before the last update or rollback. The version it replaces stays on the drive, so rolling back again returns to it. Changes \(app.displayName) made on this Mac since are dropped, and the parts kept here leave the cache.")
    case .remove:
      return sentences(
        String(localized: "For every Mac that uses \(driveLabel). This cannot be undone."),
        removedText(app),
        original.map { String(localized: "\($0.name) stays installed on this Mac, in Applications.") }
          ?? String(
            localized: "\(app.displayName) is not installed on this Mac: to use it again, install it and move it to the drive."))
    case .fullCheck:
      return String(localized: "There are no checksums for \(app.displayName) yet, so the check reads the whole image from \(driveLabel), \(Bytes.text(kb: app.driveKB)). It records checksums, so later checks are quick.")
    case .unlock:
      guard let holder = app.writeLock?.holder else {
        return String(
          localized:
            "Do this only if that Mac is off or crashed. If it is still updating \(app.displayName), the image on the drive can be damaged, on every Mac."
        )
      }
      return String(
        localized:
          "Do this only if \(holder) is off or crashed. If it is still updating \(app.displayName), the image on the drive can be damaged, on every Mac."
      )
    }
  }

  private func removedText(_ app: DriveApp) -> String {
    let stored = Bytes.text(kb: app.driveKB)
    let changed = app.shadowKB > 0
    guard let previous = app.previousVersionKB.map({ Bytes.text(kb: $0) }) else {
      return changed
        ? String(localized: "\(stored) on the drive are deleted, with what this Mac keeps of it and the changes made here.")
        : String(localized: "\(stored) on the drive are deleted, with what this Mac keeps of it.")
    }
    return changed
      ? String(
        localized:
          "\(stored) on the drive and \(previous) for the previous version are deleted, with what this Mac keeps of it and the changes made here."
      )
      : String(
        localized:
          "\(stored) on the drive and \(previous) for the previous version are deleted, with what this Mac keeps of it.")
  }

  private func sentences(_ parts: String?...) -> String {
    parts.compactMap { $0 }.joined(separator: " ")
  }

  @ViewBuilder private func confirmButton(_ question: Question, _ app: DriveApp) -> some View {
    switch question {
    case .freeUp: Button("Free up \(Bytes.text(kb: app.localKB))") { drive.evict(app) }
    case .keepChanges: Button("Put them on the drive") { drive.keepChanges(app) }
    case .update: Button("Start the update") { drive.update(app) }
    case .rollback: Button("Roll back", role: .destructive) { drive.rollback(app) }
    case .remove:
      Button("Remove \(Bytes.text(kb: app.driveKB + (app.previousVersionKB ?? 0)))", role: .destructive) { drive.remove(app) }
    case .fullCheck: Button("Check the whole image") { drive.verify(app, installedCopy: nil) }
    case .unlock: Button("Remove the lock", role: .destructive) { drive.unlock(app) }
    }
  }

  private func inUseMessage(_ app: DriveApp) -> String {
    guard let launcher = app.launcher.map(appName) else {
      return String(
        localized:
          "\(app.displayName) is open on this Mac. Free up, Put changes on the drive, Update and Roll back wait until \(app.displayName) quits."
      )
    }
    return String(
      localized:
        "\(app.displayName) is open on this Mac. Free up, Put changes on the drive, Update and Roll back wait until \(app.displayName) and \(launcher) quit."
    )
  }
}

func appName(_ path: String) -> String {
  URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
}

struct DetailSection<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs + Spacing.xxs) {
      Text(title).font(.captionStrong).foregroundStyle(Palette.inkMuted).padding(.horizontal, Spacing.xs)
        .accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 0) { content }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.l))
        .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct DetailRow<Value: View>: View {
  let label: String
  let caption: String?
  let last: Bool
  let value: Value

  init(_ label: String, caption: String? = nil, last: Bool = false, @ViewBuilder value: () -> Value) {
    self.label = label
    self.caption = caption
    self.last = last
    self.value = value()
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.l) {
        Text(label)
        Spacer(minLength: Spacing.l)
        VStack(alignment: .trailing, spacing: Spacing.xxs) {
          value
          if let caption {
            Text(caption).font(.callout).foregroundStyle(Palette.inkMuted).multilineTextAlignment(.trailing)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s)
      .frame(minHeight: 36)
      .accessibilityElement(children: .combine)
      if !last { Divider() }
    }
  }
}

struct ActionRow<Action: View>: View {
  let title: String
  let text: String?
  let blocker: String?
  var last = false
  let action: Action

  init(title: String, text: String?, blocker: String?, last: Bool = false, @ViewBuilder action: () -> Action) {
    self.title = title
    self.text = text
    self.blocker = blocker
    self.last = last
    self.action = action()
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: Spacing.l) {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text(title).font(.headline)
          if let text { Text(text).font(.callout).foregroundStyle(Palette.inkMuted) }
          if let blocker { Text(blocker).font(.callout).foregroundStyle(text == nil ? Palette.inkMuted : Palette.ink) }
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: Spacing.s)
        action.controlSize(.small).disabled(blocker != nil)
      }
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s + Spacing.xxs)
      if !last { Divider() }
    }
  }
}

struct SessionsTable: View {
  let sessions: [AppSession]

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: Spacing.l, verticalSpacing: Spacing.xs) {
      GridRow {
        Text("Started")
        Text("Kind")
        Text("Ready in").gridColumnAlignment(.trailing)
        Text("Open for").gridColumnAlignment(.trailing)
        Text("Downloaded").gridColumnAlignment(.trailing)
      }
      .font(.captionStrong).foregroundStyle(Palette.inkMuted)
      Divider()
      ForEach(Array(sessions.enumerated()), id: \.offset) { _, session in
        GridRow {
          Text(session.start, format: .dateTime.day().month().hour().minute())
          Text(session.kind.title)
          Text(session.launchSeconds.map { SessionTime.text(seconds: $0) } ?? "—")
          Text(SessionTime.text(seconds: session.durationSeconds))
          Text(session.downloadedKB > 0 ? Bytes.text(kb: session.downloadedKB) : String(localized: "Nothing"))
        }
        .monospacedDigit()
      }
    }
    .font(.callout)
  }
}
