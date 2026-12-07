import Foundation
import Testing

private struct Catalog: Decodable {
  struct Unit: Decodable {
    let state: String?
    let value: String
  }

  struct Localization: Decodable {
    let stringUnit: Unit?
    let variations: [String: [String: Variation]]?
    let substitutions: [String: Substitution]?
  }

  struct Variation: Decodable {
    let stringUnit: Unit
  }

  struct Substitution: Decodable {
    let argNum: Int
    let formatSpecifier: String
    let variations: [String: [String: Variation]]
  }

  struct Entry: Decodable {
    let localizations: [String: Localization]?
  }

  let sourceLanguage: String
  let strings: [String: Entry]

  static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/AppsInDrive/Resources/Localizable.xcstrings")

  static func load() throws -> Catalog {
    try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
  }
}

private func units(_ localization: Catalog.Localization?) -> [Catalog.Unit] {
  guard let localization else { return [] }
  let direct = localization.variations?.values.flatMap { $0.values.map(\.stringUnit) } ?? []
  let substituted = localization.substitutions?.values.flatMap { $0.variations.values.flatMap { $0.values.map(\.stringUnit) } } ?? []
  return [localization.stringUnit].compactMap { $0 } + direct + substituted
}

private func french(_ entry: Catalog.Entry) -> [Catalog.Unit] {
  units(entry.localizations?["fr"])
}

private func formats(_ localization: Catalog.Localization) -> [String] {
  let direct = localization.variations?.values.flatMap { $0.values.map(\.stringUnit.value) } ?? []
  guard let main = localization.stringUnit?.value else { return direct }
  let substitutions = localization.substitutions ?? [:]
  let resolved = main.replacing(#/%(?:\d+\$)?#@(\w+)@/#) { match in
    "%" + (substitutions[String(match.output.1)]?.formatSpecifier ?? "?")
  }
  return [resolved] + direct
}

private func placeholders(_ text: String) -> [String] {
  text.matches(of: #/%(?:\d+\$)?(lld|ld|d|@|f|%)/#).map { String($0.output.1) }.filter { $0 != "%" }.sorted()
}

private let countedNoun = #/%lld (?:apps|Apps|files|parts|sessions|days|tasks|folders|seconds|minutes|hours)\b/#

private func pluralCount(_ localization: Catalog.Localization?) -> Int {
  let forms = [localization?.variations?["plural"]].compactMap { $0 }
    + (localization?.substitutions?.values.compactMap { $0.variations["plural"] } ?? [])
  return forms.filter { $0["one"] != nil && $0["other"] != nil }.count
}

private func compiledCatalog() throws -> URL {
  let output = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString)")
  let compile = Process()
  compile.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
  compile.arguments = ["xcstringstool", "compile", Catalog.url.path, "--output-directory", output.path]
  try compile.run()
  compile.waitUntilExit()
  #expect(compile.terminationStatus == 0)
  return output
}

private func text(_ key: String, _ language: String, in output: URL, _ arguments: CVarArg...) -> String {
  let bundle = Bundle(url: output.appendingPathComponent("\(language).lproj"))
  let format = bundle?.localizedString(forKey: key, value: nil, table: nil) ?? key
  return String(format: format, locale: Locale(identifier: language), arguments: arguments)
}

@Suite struct StringCatalogTests {
  @Test func englishIsTheSourceLanguage() throws {
    #expect(try Catalog.load().sourceLanguage == "en")
  }

  @Test func everyStringHasItsFrench() throws {
    let missing = try Catalog.load().strings.filter { french($0.value).isEmpty }.keys.sorted()
    #expect(missing.isEmpty, "No French for \(missing)")
  }

  @Test func everyFrenchStringIsMarkedTranslated() throws {
    let unfinished = try Catalog.load().strings.filter { french($0.value).contains { $0.state != "translated" } }
    #expect(unfinished.isEmpty, "French not marked translated for \(unfinished.keys.sorted())")
  }

  @Test func everyTranslationKeepsThePlaceholdersOfTheKey() throws {
    let catalog = try Catalog.load()
    let wrong = catalog.strings.filter { key, entry in
      (entry.localizations?.values.flatMap(formats) ?? []).contains { placeholders($0) != placeholders(key) }
    }
    #expect(wrong.isEmpty, "Placeholders differ for \(wrong.keys.sorted())")
  }

  @Test func frenchPutsANoBreakSpaceBeforeHighPunctuationAndInsideGuillemets() throws {
    let catalog = try Catalog.load()
    let breaking = catalog.strings.filter { _, entry in
      french(entry).contains { $0.value.contains(#/ [:;?!»]|« /#) }
    }
    #expect(breaking.isEmpty, "Ordinary space where French needs a no-break space in \(breaking.keys.sorted())")
  }

  @Test func noKeyHedgesItsPluralWithParentheses() throws {
    let hedged = try Catalog.load().strings.keys.filter { $0.contains("(s)") }.sorted()
    #expect(hedged.isEmpty, "Use plural variations for \(hedged)")
  }

  @Test func everyCountedNounVariesByPluralInEnglishAndFrench() throws {
    let catalog = try Catalog.load()
    let flat = catalog.strings.filter { key, entry in
      let counts = key.matches(of: countedNoun).count
      return counts > 0 && ["en", "fr"].contains { pluralCount(entry.localizations?[$0]) < counts }
    }
    #expect(flat.isEmpty, "No plural variations for \(flat.keys.sorted())")
  }

  @Test func countsReadInTheSingularAndThePluralOnceCompiled() throws {
    let output = try compiledCatalog()
    defer { try? FileManager.default.removeItem(at: output) }
    let missing = "%lld files missing or different, %@"
    #expect(text(missing, "en", in: output, 1, "today") == "1 file missing or different, today")
    #expect(text(missing, "en", in: output, 3, "today") == "3 files missing or different, today")
    #expect(text(missing, "fr", in: output, 1, "aujourd’hui") == "1 fichier manquant ou différent, aujourd’hui")
    #expect(text(missing, "fr", in: output, 3, "aujourd’hui") == "3 fichiers manquants ou différents, aujourd’hui")
    #expect(text("%lld sessions on this Mac", "en", in: output, 1) == "1 session on this Mac")
    #expect(text("%lld sessions on this Mac", "fr", in: output, 2) == "2 sessions sur ce Mac")
    #expect(text("Free up %lld apps…", "en", in: output, 1) == "Free up 1 app…")
    #expect(text("Free up %lld apps…", "fr", in: output, 1) == "Libérer 1 app…")
    #expect(text("Quit while %lld tasks write to the drive?", "en", in: output, 1) == "Quit while 1 task writes to the drive?")
    #expect(text("Quit while %lld tasks write to the drive?", "fr", in: output, 1) == "Quitter pendant que 1 tâche écrit sur le disque\u{00A0}?")
    let saving = "Saving the new version to the drive · %lld parts left"
    #expect(text(saving, "en", in: output, 1) == "Saving the new version to the drive · 1 part left")
    #expect(text(saving, "fr", in: output, 1) == "Enregistrement de la nouvelle version sur le disque · 1 partie restante")
  }
}
