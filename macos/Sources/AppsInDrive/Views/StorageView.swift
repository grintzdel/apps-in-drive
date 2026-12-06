import AppKit
import AppsInDriveCore
import AppsInDriveUI
import SwiftUI

struct StorageView: View {
  let drive: DriveStore
  @AppStorage("storageSort") private var sort: StorageSort = .sizeHere
  @State private var freeing: DriveApp?
  @State private var freeingIdle = false

  private var isICloud: Bool { drive.summary?.kind == "icloud" }
  private var cacheLimitBytes: Int64 { CacheSize.bytes(drive.summary?.cacheMax ?? drive.settings.cacheMax) }
  private var usedBytes: Int64 { (drive.summary?.cacheKB ?? 0) * 1024 }
  private var nearlyFull: Bool { !isICloud && Storage.nearlyFull(usedBytes: usedBytes, limitBytes: cacheLimitBytes) }
  private var idle: [DriveApp] { Storage.idle(drive.apps, now: .now) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.l) {
        if nearlyFull { fullBanner }
        HStack(alignment: .top, spacing: Spacing.m) {
          macCard
          driveCard
        }
        appTable
        if Storage.worthFreeing(idle) { idleLine }
        if drive.hasSeveralDrives {
          Form { DriveHealthSection(drive: drive) }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(minHeight: 360)
        }
      }
      .padding(Spacing.xl)
    }
    .navigationTitle("Storage")
    .toolbar {
      Picker("Sort by", selection: $sort) {
        ForEach(StorageSort.allCases, id: \.self) { Text($0.title).tag($0) }
      }
      .pickerStyle(.menu)
      .fixedSize()
    }
    .confirmationDialog(
      freeing.map { "Free up \(Bytes.text(kb: $0.localKB)) from \($0.displayName)?" } ?? "",
      isPresented: Binding(get: { freeing != nil }, set: { if !$0 { freeing = nil } }),
      titleVisibility: .visible, presenting: freeing
    ) { app in
      Button("Free up \(Bytes.text(kb: app.localKB))") { drive.evict(app) }
    } message: { app in
      Text(freeUpMessage(app))
    }
    .sheet(isPresented: $freeingIdle) {
      IdleSheet(apps: idle, icon: drive.icon(for:), onCancel: { freeingIdle = false }) { chosen in
        freeingIdle = false
        drive.evict(chosen)
      }
    }
  }

  private func freeUpMessage(_ app: DriveApp) -> String {
    let base =
      isICloud
      ? String(localized: "\(app.displayName) stays on the drive and in the library. iCloud removes the download from this Mac.")
      : String(
        localized:
          "\(app.displayName) stays on the drive and in the library. Its next launch is slower: it downloads again the parts it reads at startup."
      )
    guard app.shadowKB > 0 else { return base }
    return base + " " + String(localized: "The \(Bytes.text(kb: app.shadowKB)) of changes it made on this Mac stay here.")
  }

  private var cacheBlocker: String? {
    if drive.apps.contains(where: \.isMounted) { return String(localized: "Quit the apps open from the drive to change it.") }
    if !drive.activities.isEmpty { return String(localized: "Wait for the task in progress to end.") }
    return nil
  }

  private var fullBanner: some View {
    Banner(
      .attention,
      message: String(localized: "The cache is nearly full: \(Bytes.text(usedBytes)) of \(Bytes.text(cacheLimitBytes)). When it is full, the parts read longest ago leave it, and the apps they belong to download them again at their next launch.")
    ) {
      if cacheLimitBytes < CacheSize.bytes("50G") {
        Button("Raise the limit to 50 GB") { Task { await drive.setCacheMax("50G") } }
          .disabled(cacheBlocker != nil)
          .help(cacheBlocker ?? "")
      }
      if !idle.isEmpty {
        Button("Free up apps not used for \(Storage.idleDays) days…") { freeingIdle = true }
      }
    }
  }

  private var macCard: some View {
    StorageCard(title: String(localized: "This Mac"), symbol: "laptopcomputer", tone: .mac) {
      if isICloud {
        Text("\(Bytes.text(kb: drive.apps.reduce(0) { $0 + $1.localKB })) downloaded from iCloud Drive").monospacedDigit()
        Text("iCloud decides what stays downloaded. Free up asks it to remove an app's download.")
          .font(.callout).foregroundStyle(Palette.inkMuted)
      } else {
        StorageGauge(
          title: String(localized: "Cache"),
          model: StorageGaugeModel(
            usedBytes: drive.summary.map { $0.cacheKB * 1024 }, limitBytes: cacheLimitBytes,
            keptBytes: drive.apps.filter(\.keepsWholeApp).reduce(0) { $0 + $1.driveKB } * 1024))
        HStack(spacing: Spacing.s) {
          Text("Cache limit").font(.callout).foregroundStyle(Palette.inkMuted)
          Picker("Cache limit", selection: Binding(get: { drive.settings.cacheMax }, set: { value in
            Task { await drive.setCacheMax(value) }
          })) {
            ForEach(cacheChoices, id: \.self) { Text(CacheSize.label($0)).tag($0) }
          }
          .labelsHidden()
          .fixedSize()
          .disabled(cacheBlocker != nil)
          .help(cacheBlocker ?? String(localized: "Most this Mac keeps of all the apps on the drive"))
        }
      }
      Text(macLine).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
    }
  }

  private var cacheChoices: [String] {
    CacheSize.choices.contains(drive.settings.cacheMax) ? CacheSize.choices : CacheSize.choices + [drive.settings.cacheMax]
  }

  private var macLine: String {
    var parts = [drive.summary.map { String(localized: "\(Bytes.text(kb: $0.freeKB)) free on this Mac") } ?? String(localized: "Free space not read yet")]
    let changes = drive.apps.reduce(0) { $0 + $1.shadowKB }
    if changes > 0 { parts.append(String(localized: "\(Bytes.text(kb: changes)) of changes made here")) }
    return parts.joined(separator: " · ")
  }

  private var driveCard: some View {
    let previous = drive.apps.reduce(0) { $0 + ($1.previousVersionKB ?? 0) }
    let count = drive.apps.count == 1 ? String(localized: "1 app") : String(localized: "\(drive.apps.count) apps")
    return StorageCard(title: drive.settings.provider.label, symbol: isICloud ? "icloud" : "externaldrive", tone: .drive) {
      Text("\(Bytes.text(kb: drive.driveKB)) on the drive · \(count)").monospacedDigit()
      if isICloud {
        Text("Counted in your iCloud storage").font(.callout).foregroundStyle(Palette.inkMuted)
      } else if let cost = StorageCost.text(storage: drive.summary?.storage, kb: drive.driveKB) {
        Text(cost.prefix(1).uppercased() + cost.dropFirst()).font(.callout).foregroundStyle(Palette.inkMuted)
      }
      if previous > 0 {
        Text("\(Bytes.text(kb: previous)) of it is kept for Roll back").font(.callout).foregroundStyle(Palette.inkMuted)
      }
    }
  }

  private var appTable: some View {
    VStack(spacing: 0) {
      HStack(spacing: Spacing.m) {
        Text("App").frame(maxWidth: .infinity, alignment: .leading)
        Text("On this Mac").frame(width: StorageColumn.here, alignment: .trailing)
        if !isICloud { Text("Limit").frame(width: StorageColumn.limit, alignment: .leading) }
        Text("Last used").frame(width: StorageColumn.lastUsed, alignment: .leading)
        Color.clear.frame(width: StorageColumn.action, height: 1)
      }
      .font(.captionStrong).foregroundStyle(Palette.inkMuted)
      .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
      Divider()
      if drive.apps.isEmpty {
        Text(drive.hasLoaded ? "No app on the drive yet." : "Reading the drive…")
          .foregroundStyle(Palette.inkMuted).padding(Spacing.l)
      }
      ForEach(Storage.sorted(drive.apps, by: sort)) { app in
        StorageRow(
          app: app, icon: drive.icon(for: app), activity: drive.activities[app.name], showsLimit: !isICloud,
          fitNote: fitNote(app),
          onLimit: { setLimit($0, for: app) },
          onFreeUp: { freeing = app })
        Divider()
      }
    }
    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.l))
    .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
  }

  private func fitNote(_ app: DriveApp) -> String? {
    guard app.keepsWholeApp, !isICloud, cacheLimitBytes > 0, app.driveKB * 1024 > cacheLimitBytes else { return nil }
    return String(localized: "Only \(Bytes.text(cacheLimitBytes)) of \(Bytes.text(kb: app.driveKB)) fit in the cache. The startup parts come first.")
  }

  private func setLimit(_ limit: StorageLimit, for app: DriveApp) {
    switch limit {
    case .wholeApp:
      drive.setKeepsWholeApp(true, for: app)
    case .none:
      if app.keepsWholeApp { drive.setKeepsWholeApp(false, for: app) }
      if app.cacheLimitKB != nil { drive.setCacheLimit(nil, for: app) }
    case .atMost(let kb):
      if app.keepsWholeApp { drive.setKeepsWholeApp(false, for: app) }
      drive.setCacheLimit(kb, for: app)
    }
  }

  private var idleLine: some View {
    let kb = idle.reduce(0) { $0 + $1.localKB }
    let names = ListFormatter.localizedString(byJoining: idle.map(\.displayName))
    return HStack(spacing: Spacing.m) {
      Image(systemName: "clock").foregroundStyle(Palette.inkMuted)
      Group {
        if idle.count == 1 {
          Text("\(names) has not been used for \(Storage.idleDays) days and keeps \(Bytes.text(kb: kb)) on this Mac.")
        } else {
          Text("\(names) have not been used for \(Storage.idleDays) days and keep \(Bytes.text(kb: kb)) on this Mac.")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button(idle.count == 1 ? "Free up 1 app…" : "Free up \(idle.count) apps…") { freeingIdle = true }
    }
    .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
    .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.l))
  }
}

enum StorageColumn {
  static let here: CGFloat = 130
  static let limit: CGFloat = 120
  static let lastUsed: CGFloat = 120
  static let action: CGFloat = 90
}

struct StorageCard<Content: View>: View {
  let title: String
  let symbol: String
  let tone: Tone
  let content: Content

  init(title: String, symbol: String, tone: Tone, @ViewBuilder content: () -> Content) {
    self.title = title
    self.symbol = symbol
    self.tone = tone
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      Label {
        Text(title).font(.headline)
      } icon: {
        Image(systemName: symbol).foregroundStyle(tone.foreground.color)
      }
      content
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
    .background(Palette.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.l))
  }
}

struct StorageRow: View {
  let app: DriveApp
  let icon: NSImage?
  let activity: Activity?
  let showsLimit: Bool
  let fitNote: String?
  let onLimit: (StorageLimit) -> Void
  let onFreeUp: () -> Void

  private var share: Double { min(Double(app.localKB) / Double(max(app.driveKB, 1)), 1) }

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      HStack(alignment: .top, spacing: Spacing.m) {
        AppIcon(image: icon)
        VStack(alignment: .leading, spacing: Spacing.xs) {
          HStack(spacing: Spacing.s) {
            Text(app.displayName).font(.headline)
            Text(app.version).foregroundStyle(Palette.inkMuted)
            if app.isMounted { StatusBadge(.inUse) }
            if app.keepsWholeApp && showsLimit { StatusBadge(.keptOnMac) }
          }
          Text(subline).font(.callout).foregroundStyle(Palette.inkMuted).monospacedDigit()
          if case .working(let label, let detail, let download)? = activity {
            ActivityLine(label: label, detail: detail, download: download).frame(maxWidth: 320)
          }
          if app.isMounted {
            Text("Quit \(app.displayName) to free it up.").font(.callout).foregroundStyle(Palette.inkMuted)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      VStack(alignment: .trailing, spacing: Spacing.xs) {
        Text(Bytes.text(kb: app.localKB)).monospacedDigit()
        ProgressView(value: share).frame(width: 90)
          .accessibilityLabel("\(Int((share * 100).rounded()))% of the app on this Mac")
        if let note {
          Label {
            Text(note.text)
          } icon: {
            Image(systemName: note.symbol).foregroundStyle(note.warns ? Palette.warning : Palette.inkMuted)
          }
          .font(.callout)
          .foregroundStyle(note.warns ? Palette.ink : Palette.inkMuted)
          .multilineTextAlignment(.trailing)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(width: StorageColumn.here, alignment: .trailing)
      if showsLimit {
        Picker("Limit for \(app.displayName)", selection: Binding(get: { StorageLimit(app) }, set: onLimit)) {
          Text("No limit").tag(StorageLimit.none)
          ForEach(CacheLimit.choicesKB(current: app.cacheLimitKB), id: \.self) { kb in
            Text(Bytes.text(kb: kb)).tag(StorageLimit.atMost(kb))
          }
          Divider()
          Text("Whole app").tag(StorageLimit.wholeApp)
        }
        .labelsHidden()
        .frame(width: StorageColumn.limit, alignment: .leading)
        .disabled(activity != nil)
      }
      Text(Storage.lastUsedText(app.lastUsed, now: .now)).font(.callout).foregroundStyle(Palette.inkMuted)
        .frame(width: StorageColumn.lastUsed, alignment: .leading)
      Button(action: onFreeUp) { Label("Free up", systemImage: "trash") }
        .controlSize(.small)
        .disabled(app.isMounted || app.localKB <= 0 || activity != nil)
        .help(app.isMounted ? "Quit \(app.displayName) to free it up" : "")
        .frame(width: StorageColumn.action, alignment: .trailing)
    }
    .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
  }

  private var subline: String {
    var parts = [String(localized: "\(Bytes.text(kb: app.driveKB)) on the drive")]
    if app.shadowKB > 0 { parts.append(String(localized: "\(Bytes.text(kb: app.shadowKB)) of changes made here")) }
    return parts.joined(separator: " · ")
  }

  private var note: (text: String, symbol: String, warns: Bool)? {
    if let fitNote { return (fitNote, "exclamationmark.triangle.fill", true) }
    if app.shrinkPending {
      return (app.isMounted ? String(localized: "Shrinks once \(app.displayName) is quit.") : String(localized: "Shrinks once the other apps are closed."), "clock", false)
    }
    return nil
  }
}

struct IdleSheet: View {
  let apps: [DriveApp]
  let icon: (DriveApp) -> NSImage?
  let onCancel: () -> Void
  let onConfirm: ([DriveApp]) -> Void
  @State private var left: Set<String> = []

  private var chosen: [DriveApp] { apps.filter { !left.contains($0.name) } }

  var body: some View {
    ConfirmationSheet(
      icon: NSImage(systemSymbolName: "clock", accessibilityDescription: nil),
      title: String(localized: "Free up apps not used for \(Storage.idleDays) days?"),
      subtitle: String(localized: "They stay on the drive and in the library. Each one downloads its startup parts again at its next launch.")
    ) {
      VStack(spacing: 0) {
        ForEach(apps) { app in
          Toggle(isOn: Binding(get: { !left.contains(app.name) }, set: { on in
            if on { left.remove(app.name) } else { left.insert(app.name) }
          })) {
            HStack(spacing: Spacing.m) {
              if let image = icon(app) { Image(nsImage: image).resizable().frame(width: 28, height: 28).accessibilityHidden(true) }
              VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(app.displayName).font(.headline)
                Text("Last used \(Storage.lastUsedText(app.lastUsed, now: .now))").font(.callout).foregroundStyle(Palette.inkMuted)
              }
              Spacer()
              Text(Bytes.text(kb: app.localKB)).monospacedDigit()
            }
          }
          .toggleStyle(.checkbox)
          .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
          if app.id != apps.last?.id { Divider() }
        }
      }
      .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.l))
      .overlay(RoundedRectangle(cornerRadius: Radius.l).strokeBorder(Palette.line))
    } footer: {
      Spacer()
      Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
      Button("Free up \(Bytes.text(kb: chosen.reduce(0) { $0 + $1.localKB }))") { onConfirm(chosen) }
        .keyboardShortcut(.defaultAction)
        .disabled(chosen.isEmpty)
    }
  }
}
