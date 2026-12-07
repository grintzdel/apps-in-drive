import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct LibraryView: View {
  let drive: DriveStore
  let macApps: MacAppsStore
  @Bindable var nav: Navigation
  let onOpenSettings: () -> Void
  @AppStorage("libraryFilter") private var filter: LibraryFilter = .all
  @AppStorage("librarySortBySize") private var sortBySize = false
  @State private var query = ""
  @State private var returnTo: LibraryRow?
  @FocusState private var listFocused: Bool
  @FocusState private var searchFocused: Bool
  @AccessibilityFocusState private var spokenRow: String?

  private var actions: AppActions { AppActions(drive: drive, macApps: macApps, nav: nav) }

  private var moving: [String: (MoveProgress, String?)] {
    var found: [String: (MoveProgress, String?)] = [:]
    for case .moving(let progress, let appName, let detail) in drive.activities.values { found[appName] = (progress, detail) }
    return found
  }

  private var busy: Set<String> { drive.busyNames }

  private func movePause(_ appName: String) -> TransferPause? {
    for case (let key, .moving(_, let name, _)) in drive.activities where name == appName {
      return drive.transferPauses[key]
    }
    return nil
  }

  private func waitingMove(_ appName: String) -> String? {
    for case .waiting(let title, let name) in drive.activities.values where name == appName { return title }
    return nil
  }

  private var items: [LibraryApp] { actions.items }

  private var itemsOnDrive: [LibraryApp] {
    guard let id = nav.driveFilter else { return items }
    return items.filter { $0.drive?.drive == id }
  }

  var body: some View {
    Group {
      if let name = nav.detail {
        AppDetailView(
          drive: drive, name: name, original: items.first { $0.drive?.name == name }?.installed,
          problemActions: ProblemActions(drive: drive, macApps: macApps, nav: nav),
          onBack: {
            returnTo = .drive(name)
            nav.detail = nil
          },
          onRemoveOriginal: { nav.uninstalling = Uninstall(app: $0, copy: $1) })
      } else {
        library
      }
    }
    .onDisappear { nav.detail = nil }
  }

  @ViewBuilder private var library: some View {
    let items = itemsOnDrive
    let counts = Library.counts(items, busy: busy)
    let shown = Library.visible(
      items, filter: filter, query: query, sort: sortBySize ? .sizeHere(macApps.sizes) : .name, busy: busy,
      drive: nav.driveFilter)
    VStack(spacing: 0) {
      chips(counts)
      Divider()
      unreachableBanner
      stalledMoveBanner
      ScrollViewReader { proxy in
        List(shown, selection: $nav.selection) { item in row(item) }
          .focused($listFocused)
          .contextMenu(forSelectionType: String.self) { ids in
            if let item = ids.first.flatMap({ id in shown.first { $0.id == id } }) {
              AppMenuItems(sections: actions.sections(for: item), showsShortcuts: true) { actions.perform($0, on: item) }
            }
          } primaryAction: { ids in
            guard let item = ids.first.flatMap({ id in shown.first { $0.id == id } }),
              let button = RowButton.for(item), button.isEnabled(in: actions.sections(for: item))
            else { return }
            actions.perform(button.action, on: item)
          }
          .accessibilityRotor(String(localized: "Needs attention")) {
            ForEach(shown.filter(\.needsAttention)) { item in
              AccessibilityRotorEntry(item.name, id: item.id)
            }
          }
          .overlay { emptyState(shown.isEmpty, total: items.count) }
          .onAppear {
            guard let row = returnTo, let id = Library.rowID(of: row, in: items) else { return }
            returnTo = nil
            proxy.scrollTo(id, anchor: .center)
            Task { focus(id) }
          }
          .onChange(of: nav.sheetSubject) { closed, open in
            guard open == nil, let closed, let id = Library.rowID(of: closed, in: items) else { return }
            proxy.scrollTo(id)
            Task { focus(id) }
          }
      }
    }
    .navigationTitle("Library")
    .searchable(text: $query, placement: .toolbar, prompt: "Search apps")
    .searchFocused($searchFocused)
    .onChange(of: nav.findsInLibrary, initial: true) { _, finds in
      guard finds else { return }
      nav.findsInLibrary = false
      Task { searchFocused = true }
    }
    .toolbar {
      ToolbarItem {
        Picker("Sort by", selection: $sortBySize) {
          Text("Name").tag(false)
          Text("Size on this Mac").tag(true)
        }
        .pickerStyle(.menu)
        .fixedSize()
      }
      ToolbarItem {
        Button {
          Task {
            async let driveRead: Void = drive.refresh()
            async let macScan: Void = macApps.reload()
            _ = await (driveRead, macScan)
          }
        } label: {
          Label("Refresh", systemImage: "arrow.clockwise")
        }
      }
    }
  }

  private func focus(_ id: String) {
    nav.selection = id
    listFocused = true
    spokenRow = id
  }

  private var driveChoice: Binding<String?> {
    Binding(get: { nav.driveFilter }, set: { nav.pane = $0.map(Pane.drive) ?? .library })
  }

  @ViewBuilder private var stalledMoveBanner: some View {
    if let (name, stalled) = drive.stalledMoves.sorted(by: { $0.key < $1.key }).first,
      let app = drive.apps.first(where: { $0.name == name })
    {
      Banner(.attention, message: "\(stalled.failure.title). \(stalled.failure.text)") {
        Button(stalled.failure.retryTitle) { drive.relocate(app, to: stalled.target) }
        Button("Show…") { nav.relocating = app }
      }
      .environment(\.bannerGrowsToFit, false)
      .padding(.horizontal, Spacing.xl)
      .padding(.top, Spacing.m)
    }
  }

  @ViewBuilder private var unreachableBanner: some View {
    let down = drive.drives.filter { drive.unreachable[$0.id] != nil && (nav.driveFilter ?? $0.id) == $0.id }
    if let first = down.first, let detail = drive.unreachable[first.id] {
      let names = drive.apps(on: first.id).map(\.displayName).joined(separator: ", ")
      Banner(
        .failed,
        message: names.isEmpty
          ? String(localized: "\(first.displayName) does not answer. Your other drives work.")
          : String(localized: "\(first.displayName) does not answer, so \(names) cannot open. Your other drives work."),
        details: detail
      ) {
        Button("Try again") { Task { await drive.refresh() } }
        Button("Drive settings") { nav.show(.settings) }
      }
      .environment(\.bannerGrowsToFit, false)
      .padding(.horizontal, Spacing.xl)
      .padding(.top, Spacing.m)
    }
  }

  private func chips(_ counts: [LibraryFilter: Int]) -> some View {
    HStack(spacing: Spacing.s) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: Spacing.s) {
          ForEach(LibraryFilter.allCases, id: \.self) { chip($0, count: $0.showsCount(driveColumn) ? counts[$0] ?? 0 : nil) }
        }
        .padding(.leading, Spacing.xl)
        .padding(.vertical, Spacing.s)
      }
      if drive.hasSeveralDrives {
        Picker("Drive", selection: driveChoice) {
          Text("All drives").tag(String?.none)
          ForEach(drive.drives) { Text($0.displayName).tag(String?.some($0.id)) }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .padding(.trailing, Spacing.xl)
      }
    }
  }

  private var driveColumn: DriveColumn {
    DriveColumn.state(hasNoDrive: drive.hasNoDrive, hasLoaded: drive.hasLoaded, listLoaded: drive.listLoaded)
  }

  @ViewBuilder private func chip(_ value: LibraryFilter, count: Int?) -> some View {
    let shown = count ?? 0
    let label = HStack(spacing: Spacing.xs) {
      Text(value.title)
      Text(verbatim: count.map { "\($0)" } ?? "—").monospacedDigit()
        .foregroundStyle(
          filter == value
            ? AnyShapeStyle(HierarchicalShapeStyle.primary)
            : AnyShapeStyle(value == .attention && shown > 0 ? Palette.warning : Palette.inkMuted))
        .fontWeight(value == .attention && shown > 0 ? .semibold : .regular)
    }
    let key = KeyEquivalent(Character("\((LibraryFilter.allCases.firstIndex(of: value) ?? 0) + 1)"))
    if filter == value {
      Button { filter = value } label: { label }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .keyboardShortcut(key, modifiers: [.command, .option])
        .accessibilityAddTraits(.isSelected)
    } else {
      Button { filter = value } label: { label }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .keyboardShortcut(key, modifiers: [.command, .option])
    }
  }

  private func row(_ item: LibraryApp) -> some View {
    rowContent(item, problem: problemBanner(item))
  }

  private func problemBanner(_ item: LibraryApp) -> AnyView? {
    let key = problemKey(item)
    guard let problem = drive.rowProblems[key] else { return nil }
    return AnyView(
      ProblemBanner(
        problem: problem, actions: ProblemActions(drive: drive, macApps: macApps, nav: nav),
        onClose: { drive.dismissProblem(key) }))
  }

  private func problemKey(_ item: LibraryApp) -> String {
    guard drive.rowProblems[item.id] == nil, let installed = item.installed else { return item.id }
    return DriveStore.rowID(installed: installed.url)
  }

  @ViewBuilder private func rowContent(_ item: LibraryApp, problem: AnyView?) -> some View {
    if let (progress, detail) = moving[item.name], item.place == .moving {
      HStack(alignment: .top, spacing: Spacing.m) {
        AppIcon(image: item.installed.map { NSWorkspace.shared.icon(forFile: $0.url.path) })
        VStack(alignment: .leading, spacing: Spacing.s) {
          StepProgress(StepProgressModel(progress: progress, appName: item.name, pause: movePause(item.name)), detail: detail)
          if let pause = movePause(item.name) { PauseLine(pause: pause) }
        }
        Spacer()
        RowControlsSpace()
      }
      .padding(.vertical, Spacing.s)
    } else if item.place == .moving, let waiting = waitingMove(item.name) {
      HStack(alignment: .top, spacing: Spacing.m) {
        AppIcon(image: item.installed.map { NSWorkspace.shared.icon(forFile: $0.url.path) })
        WaitingLine(title: waiting)
        Spacer()
        RowControlsSpace()
      }
      .padding(.vertical, Spacing.s)
    } else if let copy = item.drive {
      driveRow(item, copy, problem: problem)
    } else if let app = item.installed {
      MacAppRow(
        app: app, size: macApps.sizes[app.url], why: actions.moveBlocker(app),
        menu: actions.sections(for: item), spoken: $spokenRow, rowID: item.id, problem: problem,
        onAction: { actions.perform($0, on: item) })
    }
  }

  private func driveRow(_ item: LibraryApp, _ app: DriveApp, problem: AnyView?) -> some View {
    DriveAppRow(
      app: app, original: item.installed,
      activity: drive.activities[app.name], icon: drive.icon(for: app),
      menu: actions.sections(for: item),
      cacheLimit: (drive.drive(of: app)?.provider ?? drive.summary?.kind).map { $0 != "icloud" } ?? false
        ? CacheLimitChoice(
          current: app.cacheLimitKB, isDisabled: app.keepsWholeApp || drive.activities[app.name] != nil,
          set: { drive.setCacheLimit($0, for: app) })
        : nil,
      drive: drive.hasSeveralDrives ? drive.drive(of: app) : nil,
      isUnreachable: drive.isUnreachable(app),
      pause: drive.transferPauses[app.name],
      spoken: $spokenRow, rowID: item.id, problem: problem,
      onAction: { actions.perform($0, on: item) })
  }

  @ViewBuilder private func emptyState(_ isEmpty: Bool, total: Int) -> some View {
    if isEmpty {
      if filter.waitsForTheDrive(hasLoaded: drive.hasLoaded, total: total) {
        ProgressView("Reading the drive…")
      } else if (filter == .drive || filter == .all || nav.driveFilter != nil) && drive.doesNotAnswer(nav.driveFilter) {
        ContentUnavailableView {
          Label("The drive does not answer", systemImage: "externaldrive.trianglebadge.exclamationmark")
        } description: {
          Text("Apps in Drive could not read the list of apps on the drive. Check that this Mac is online.")
        } actions: {
          Button("Try again") { Task { await drive.refresh() } }
          Button("Drive settings") { nav.show(.settings) }
        }
      } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
        ContentUnavailableView {
          Label("No app matches \"\(query)\"", systemImage: "magnifyingglass")
        } description: {
          Text(filter == .all ? "Check the spelling." : "It may be in another filter.")
        } actions: {
          Button("Clear the search") { query = "" }
          if filter != .all { Button("Search all apps") { filter = .all } }
        }
      } else {
        switch filter {
        case .all:
          ContentUnavailableView {
            Label("No apps found", systemImage: "tray")
          } description: {
            Text("Apps in Drive lists the apps in Applications and in your own Applications folder, and the apps on the drive.")
          } actions: {
            if !drive.isConfigured { Button("Set up the drive…", action: onOpenSettings).buttonStyle(.borderedProminent) }
          }
        case .drive:
          ContentUnavailableView {
            Label("Nothing on the drive yet", systemImage: "externaldrive")
          } description: {
            Text("Move an app to free up its space on this Mac. It stays installed until its copy on the drive is checked.")
          } actions: {
            Button("Show the apps on this Mac") { filter = .mac }
          }
        case .mac:
          ContentUnavailableView(
            "Every app is on the drive", systemImage: "checkmark.circle",
            description: Text("Nothing installed here is left to move. Apps you install in Applications show here."))
        case .progress:
          ContentUnavailableView(
            "Nothing in progress", systemImage: "clock",
            description: Text("Moves, checks and downloads show here while they run."))
        case .attention:
          ContentUnavailableView(
            "Nothing needs attention", systemImage: "checkmark.circle",
            description: Text("Failed checks, locks left by another Mac and changes not on the drive show here."))
        }
      }
    }
  }
}

struct MacAppRow: View {
  let app: InstalledApp
  let size: Int64?
  let why: String?
  let menu: [[AppMenuItem]]
  let spoken: AccessibilityFocusState<String?>.Binding
  let rowID: String
  var problem: AnyView?
  let onAction: (AppAction) -> Void

  private var sizeLine: String {
    size.map { String(localized: "\(Bytes.text($0)) in Applications") } ?? String(localized: "Calculating size…")
  }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      AppIcon(image: NSWorkspace.shared.icon(forFile: app.url.path))
      VStack(alignment: .leading, spacing: Spacing.s) {
        VStack(alignment: .leading, spacing: Spacing.xs) {
          AppTitleLine(name: app.name, version: app.version) { StatusBadge(.onMac) }
          Text(sizeLine)
            .font(.callout).foregroundStyle(RowInk(.inkMuted)).monospacedDigit()
          if let why {
            Label {
              Text(why)
            } icon: {
              Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(RowInk(.inkMuted))
            }
            .font(.callout).foregroundStyle(RowInk(.inkMuted))
          }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppRowModel.label(name: app.name, version: app.version ?? ""))
        .accessibilityValue(AppRowModel.value(attention: nil, words: [AppStatus.onMac.word], lines: [sizeLine, why ?? ""]))
        .accessibilityFocused(spoken, equals: rowID)
        .accessibilityActions {
          ForEach(menu.joined().filter(\.isEnabled), id: \.action) { item in
            Button(item.title) { onAction(item.action) }
          }
        }
        if let problem { problem }
      }
      Spacer()
      Button { onAction(.moveToDrive) } label: { Label("Move to the drive…", systemImage: "arrow.up.to.line") }
        .buttonStyle(.borderedProminent)
        .disabled(why != nil)
        .help(why ?? "")
        .accessibilityLabel(String(localized: "Move \(app.name) to the drive"))
        .accessibilityHint(why ?? "")
      Menu {
        AppMenuItems(sections: menu, showsShortcuts: true, perform: onAction)
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .accessibilityLabel("More actions for \(app.name)")
    }
    .padding(.vertical, Spacing.s)
  }
}
